import Foundation
import CryptoKit

/// Archive classifications also cover receipts on which only a family can be read.
enum CarPriceKind: String, Codable, CaseIterable {
    case check = "Prüfen"
    case petrol95 = "Super 95", petrol98 = "Super Plus 98", petrol100 = "Super 100"
    case regular = "Diesel", premium = "Diesel Plus", heating = "Heizöl"
    case diesel = "Diesel ohne Sorte", petrol = "Benzin ohne Sorte", excluded = "Ausgeschlossen"

    init(_ grade: FuelGrade) {
        self = Self(rawValue: grade.rawValue) ?? .check
    }

    var family: Self {
        switch self {
        case .petrol95, .petrol98, .petrol100: return .petrol
        case .regular, .premium: return .diesel
        default: return self
        }
    }

    func matches(_ selection: FuelSelection) -> Bool {
        switch selection {
        case .all: return false
        case .diesel: return family == .diesel
        case .petrol: return family == .petrol
        default: return rawValue == selection.rawValue
        }
    }
}

struct CarPriceValue: Codable, Equatable {
    var kind: CarPriceKind
    var date: Date?
    var litres, amount: Double?

    var valid: Bool {
        if kind == .excluded { return true }
        guard kind != .check, let date, date.timeIntervalSince1970 > 0, let litres, let amount,
              litres > 0, litres <= (kind == .heating ? 50_000 : 300) else { return false }
        return (0.5...4).contains(amount / litres)
    }

    var group: CarPriceKind { valid ? kind : .check }
}

struct CarPriceItem: Codable, Identifiable, Equatable {
    let id: Int64
    let tags: [Int]
    let scan: CarPriceValue
    var correction: CarPriceValue?

    var value: CarPriceValue {
        guard var result = correction else { return scan }
        if result.kind == scan.kind.family { result.kind = scan.kind }
        return result
    }
}

struct CarPriceArchive: Codable, Equatable {
    let server, searchID: String
    let stamp: Date
    var items: [CarPriceItem]

    static func key(_ filter: String) -> String {
        let term = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        return Data(SHA256.hash(data: Data(term.utf8))).base64EncodedString()
    }

    func matches(server: String, filter: String) -> Bool {
        self.server == server && searchID == Self.key(filter)
    }

    func visible(to profile: String, using map: CarPaperTags, excluding foreign: Set<CarPaperRef>) -> Self {
        let tags = map.otherTags(server: server, profile: profile)
        var copy = self
        copy.items.removeAll {
            !tags.isDisjoint(with: $0.tags) || foreign.contains(CarPaperRef(server: server, document: $0.id))
        }
        return copy
    }

    @discardableResult
    mutating func review(_ id: Int64, value: CarPriceValue?, now: Date) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        if let value {
            guard value.valid, value.kind == .excluded || (value.date ?? .distantFuture) <= now else { return false }
        }
        items[index].correction = value
        return true
    }

    @discardableResult
    mutating func refine(_ kind: CarPriceKind, excluding booked: Set<CarPaperRef> = []) -> Int {
        guard kind.family != kind else { return 0 }
        var changed = 0
        for index in items.indices where items[index].correction?.kind == kind.family && items[index].value.kind == kind.family {
            if booked.contains(CarPaperRef(server: server, document: items[index].id)) { continue }
            items[index].correction?.kind = kind
            changed += 1
        }
        return changed
    }
}

/// A failed search or write must leave the previous complete snapshot in place.
/// Keep the archive separate from the frequently updated driving checkpoint.
struct CarPriceStore {
    let file: URL

    init(journal: URL) {
        file = journal.deletingPathExtension().appendingPathExtension("prices.json")
    }

    func load() throws -> CarPriceArchive? {
        do {
            let result = try JSONDecoder().decode(CarPriceArchive.self, from: Data(contentsOf: file))
            guard Self.valid(result) else { throw CocoaError(.fileReadCorruptFile) }
            return result
        } catch CocoaError.fileReadNoSuchFile { return nil }
    }

    private static func valid(_ snapshot: CarPriceArchive) -> Bool {
        var ids = Set<Int64>()
        guard !snapshot.server.isEmpty, !snapshot.searchID.isEmpty, snapshot.items.count <= 30_000 else { return false }
        return snapshot.items.allSatisfy {
            $0.id > 0 && ids.insert($0.id).inserted && $0.tags.count <= 100 && $0.correction?.valid != false
        }
    }

    func save(_ snapshot: CarPriceArchive) throws {
        guard Self.valid(snapshot) else { throw CarPaperError.write }
        let bytes = try JSONEncoder().encode(snapshot)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try bytes.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: file, options: .atomic)
        #endif
    }

    func clear() throws {
        do { try FileManager.default.removeItem(at: file) }
        catch CocoaError.fileNoSuchFile { return }
    }
}

struct CarPriceStep: Equatable {
    enum Stage: String, CaseIterable {
        case receipts = "Tankbelegfilter", product = "Kraftstoffsuche", station = "Tankstellensuche"

        func query(_ filter: String) -> String {
            switch self {
            case .receipts: return filter
            case .product: return "diesel OR dieselplus OR benzin OR eurosuper OR super95 OR super98 OR super100 OR e10 OR bleifrei OR heizöl OR heizoel"
            case .station: return "tankstelle OR tankstellen OR tankbeleg OR tankrechnung OR tankbon OR tanken OR zapfsäule OR tankautomat OR tankquittung"
            }
        }
    }

    let stage: Stage
    let page: Int
    var title: String { "\(stage.rawValue) · Seite \(page)" }

    struct Failure: Error {
        let step: CarPriceStep
        let cause: CarPaperError
        var hint: String { step.title + " · " + cause.rawValue }
    }

    static func retry(_ error: Error) -> Bool {
        if (error as? CarPaperError) == .temporary { return true }
        guard let url = error as? URLError else { return false }
        return [.timedOut, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed].contains(url.code)
    }

    func load(_ reader: CarPaperReader, filter: String) async throws -> CarPaperPage<CarPaperDocument> {
        for attempt in 0...2 {
            try Task.checkCancellation()
            do {
                let response = try await reader.history(query: stage.query(filter), page: page)
                guard response.results.count <= 20 else { throw CarPaperError.limit }
                return response
            } catch {
                if error is CancellationError { throw error }
                guard attempt < 2, Self.retry(error) else {
                    throw Failure(step: self, cause: (error as? CarPaperError) ?? .response)
                }
                try await Task.sleep(nanoseconds: UInt64(attempt + 1) * 800_000_000)
            }
        }
        throw Failure(step: self, cause: .temporary)
    }
}

extension CarPaperReader {
    private static func price(_ doc: CarPaperDocument, primary: Bool, now: Date, zone: TimeZone) -> CarPriceValue? {
        let title = doc.title ?? "", text = doc.content ?? ""
        let scan = CarReceiptScan(title: title, content: text)
        if !primary && scan.figures == nil && scan.product != .heating {
            let station = #"\b(?:tankstelle[n]?|tankbeleg|tankrechnung|tankbon|tanken|zapfsäule|zapfpunkt|tankautomat|tankquittung|dieselkraftstoff)\b"#
            guard (title + "\n" + text).range(of: station, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        }
        let kind: CarPriceKind
        switch scan.product {
        case .unknown: kind = .check
        case .heating: kind = .heating
        case .petrol: kind = .petrol
        case .grade(let grade): kind = CarPriceKind(grade)
        }
        return CarPriceValue(kind: kind, date: doc.date(now: now, zone: zone),
                             litres: scan.figures?.litres, amount: scan.figures?.total)
    }

    /// Build in memory, never save a partial page or a document's text or title.
    func prices(filter: String, previous: CarPriceArchive?, foreign: Set<CarPaperRef>,
                now: Date, zone: TimeZone = .current,
                progress: (CarPriceStep) async -> Void = { _ in }) async throws -> CarPriceArchive {
        var corrections = [Int64: CarPriceValue]()
        if let previous, previous.matches(server: server.id, filter: filter) {
            for item in previous.items { corrections[item.id] = item.correction }
        }
        var items = [CarPriceItem]()
        var seen = Set<Int64>()
        let otherTags = assignments.otherTags(server: server.id, profile: profile)
        for stage in CarPriceStep.Stage.allCases {
            var withinSearch = Set<Int64>()
            for page in 1...500 {
                try Task.checkCancellation()
                let step = CarPriceStep(stage: stage, page: page)
                await progress(step)
                let response = try await step.load(self, filter: filter)
                let before = withinSearch.count
                for doc in response.results {
                    try Task.checkCancellation()
                    guard doc.id > 0, withinSearch.insert(doc.id).inserted, seen.insert(doc.id).inserted,
                          let tags = doc.tags, otherTags.isDisjoint(with: tags),
                          !foreign.contains(CarPaperRef(server: server.id, document: doc.id)) else { continue }
                    guard tags.count <= 100 else { throw CarPriceStep.Failure(step: step, cause: .limit) }
                    guard let value = Self.price(doc, primary: stage == .receipts, now: now, zone: zone) else { continue }
                    items.append(CarPriceItem(id: doc.id, tags: tags, scan: value, correction: corrections[doc.id]))
                }
                if !response.more { break }
                guard withinSearch.count > before, page < 500 else {
                    throw CarPriceStep.Failure(step: step, cause: page == 500 ? .limit : .response)
                }
            }
        }
        try Task.checkCancellation()
        items.sort { ($0.value.date ?? .distantPast, $0.id) > ($1.value.date ?? .distantPast, $1.id) }
        return CarPriceArchive(server: server.id, searchID: CarPriceArchive.key(filter), stamp: now, items: items)
    }
}
