import Foundation
import CryptoKit

struct CarPaperRef: Codable, Hashable {
    let server: String
    let document: Int64
}

struct CarHTTPSAddress {
    let id: String
    let url: URL

    init?(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.utf8.count <= 2048, var url = URLComponents(string: value), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              !value.contains("\\"), !value.contains("%"),
              value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              url.query == nil, url.fragment == nil, (1...65535).contains(url.port ?? 443),
              url.percentEncodedPath.range(of: #"^[a-zA-Z0-9._~/-]*$"#, options: .regularExpression) != nil,
              !url.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { return nil }
        url.scheme = "https"
        url.host = host.lowercased()
        if url.port == 443 { url.port = nil }
        while url.path.hasSuffix("/") { url.path.removeLast() }
        guard let normalized = url.url else { return nil }
        self.url = normalized
        id = Data(SHA256.hash(data: Data(normalized.absoluteString.utf8))).base64EncodedString()
    }
}

struct CarPaperServer {
    private let base: URLComponents
    let id: String
    var host: String { base.host ?? "" }

    init?(_ raw: String) {
        guard let address = CarHTTPSAddress(raw),
              let components = URLComponents(url: address.url, resolvingAgainstBaseURL: false) else { return nil }
        self.base = components
        id = address.id
    }

    private func endpoint(_ path: String, _ items: [URLQueryItem] = []) -> URL? {
        var url = base
        url.path += "/api/" + path + "/"
        if !items.isEmpty {
            url.queryItems = items
            url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        return url.url
    }

    func tags(page: Int) -> URL? {
        guard (1...20).contains(page) else { return nil }
        return endpoint("tags", [.init(name: "fields", value: "id,name"), .init(name: "page_size", value: "100"),
                                 .init(name: "page", value: String(page))])
    }

    func receipts(tag: Int, filter: String, page: Int) -> URL? {
        let text = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard tag > 0, (1...10).contains(page), !text.isEmpty, text.utf8.count <= 512 else { return nil }
        return endpoint("documents", [.init(name: "query", value: text),
            .init(name: "tags__id__all", value: String(tag)), .init(name: "fields", value: "id,title,tags,created"),
            .init(name: "ordering", value: "-added"), .init(name: "page_size", value: "20"),
            .init(name: "page", value: String(page))])
    }

    func document(_ id: Int64) -> URL? { id > 0 ? endpoint("documents/\(id)") : nil }

    func check(filter: String) -> URL? {
        let text = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= 512 else { return nil }
        return endpoint("documents", [.init(name: "query", value: text), .init(name: "fields", value: "id"),
                                      .init(name: "page_size", value: "1"), .init(name: "page", value: "1")])
    }

    func service(_ id: Int64) -> URL? {
        id > 0 ? endpoint("documents/\(id)", [.init(name: "fields", value: "id,title,tags,created")]) : nil
    }

    func metadata(_ id: Int64) -> URL? {
        id > 0 ? endpoint("documents/\(id)", [.init(name: "fields", value: "id,tags")]) : nil
    }

    func preview(_ id: Int64) -> URL? { id > 0 ? endpoint("documents/\(id)/preview") : nil }

    func history(query: String, page: Int) -> URL? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= 512, (1...500).contains(page) else { return nil }
        return endpoint("documents", [.init(name: "query", value: text),
            .init(name: "fields", value: "id,created,title,tags,content"),
            .init(name: "ordering", value: "-created,-id"), .init(name: "page_size", value: "20"),
            .init(name: "page", value: String(page))])
    }
}

struct CarPaperTag: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    var usable: Bool {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return id > 0 && !label.isEmpty && !["tankbeleg", "fahrzeuge", "wartung"].contains(label)
    }
}

struct CarPaperTags: Codable, Equatable {
    private var assignments = [String: [String: Int]]()

    init() {}

    func selected(server: String, profile: String) -> Int? { assignments[server]?[profile] }

    func otherTags(server: String, profile: String) -> Set<Int> {
        Set((assignments[server] ?? [:]).compactMap { $0.key == profile ? nil : $0.value })
    }

    mutating func assign(_ tag: CarPaperTag, server: String, profile: String) -> Bool {
        guard tag.usable, !otherTags(server: server, profile: profile).contains(tag.id) else { return false }
        assignments[server, default: [:]][profile] = tag.id
        return true
    }

    mutating func remove(server: String, profile: String) {
        assignments[server]?[profile] = nil
        if assignments[server]?.isEmpty == true { assignments[server] = nil }
    }

    func accepts(_ tags: [Int]?, server: String, profile: String) -> Bool {
        guard let tags, let own = selected(server: server, profile: profile) else { return false }
        return tags.contains(own) && otherTags(server: server, profile: profile).isDisjoint(with: tags)
    }
}

struct CarPaperDocument: Decodable, Identifiable {
    let id: Int64
    let title: String?
    let created: String?
    let tags: [Int]?
    let content: String?

    func date(now: Date, zone: TimeZone = .current) -> Date? {
        guard let created else { return nil }
        let day = String(created.prefix(10))
        guard day.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else { return nil }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let noon = c.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
              c.component(.year, from: noon) == parts[0], c.component(.month, from: noon) == parts[1],
              c.component(.day, from: noon) == parts[2], noon.timeIntervalSince1970 > 0 else { return nil }
        if c.isDate(noon, inSameDayAs: now) { return now }
        return noon < now ? noon : nil
    }

    func draft(server: String, now: Date, zone: TimeZone = .current) -> CarReceiptDraft? {
        guard id > 0, let date = date(now: now, zone: zone), let content else { return nil }
        let scan = CarReceiptScan(title: title ?? "", content: content)
        var draft = CarReceiptDraft(kind: scan.product.kind, date: date, full: false)
        draft.source = CarPaperRef(server: server, document: id)
        if let values = scan.figures {
            func format(_ n: Double) -> String {
                n.formatted(.number.locale(Locale(identifier: "de_AT")).grouping(.never).precision(.fractionLength(2...3)))
            }
            draft.litres = format(values.litres)
            draft.unit = format(values.unit)
            draft.total = format(values.total)
        }
        return draft
    }
}

struct CarPaperPage<Row: Decodable>: Decodable {
    let results: [Row]
    let next: String?
    var more: Bool { next?.isEmpty == false }
}

extension Journal {
    var serviceIDs: Set<CarPaperRef> { Set((expenses ?? []).compactMap(\.source)) }

    var paperIDs: Set<CarPaperRef> {
        Set(fills.compactMap(\.source)).union((heating ?? []).compactMap(\.source)).union(serviceIDs)
    }
}

/// Read only document references when checking other locally registered vehicles.
struct CarPaperIndex: Decodable {
    private struct Entry: Decodable { let source: CarPaperRef? }
    private let fills: [Entry]
    private let heating: [Entry]?
    private let expenses: [Entry]?

    static func otherIDs(directory: URL, profile: String, registered: String) throws -> Set<CarPaperRef> {
        var known = Set<CarPaperRef>()
        for id in [""] + registered.split(separator: ",").map(String.init) where id != profile {
            try Task.checkCancellation()
            let name: String
            if id.isEmpty { name = "Fahrtenbuch.json" }
            else if let uuid = UUID(uuidString: id) { name = "CAR-" + uuid.uuidString + ".json" }
            else { throw CarPaperError.profiles }
            do {
                let data = try Data(contentsOf: directory.appendingPathComponent(name), options: .mappedIfSafe)
                let index = try JSONDecoder().decode(Self.self, from: data)
                known.formUnion(index.fills.compactMap(\.source))
                known.formUnion((index.heating ?? []).compactMap(\.source))
                known.formUnion((index.expenses ?? []).compactMap(\.source))
            } catch CocoaError.fileReadNoSuchFile { continue }
            catch { throw CarPaperError.profiles }
        }
        return known
    }
}

enum CarPaperError: String, Error {
    case image = "Keine lesbare Vorschau. Bitte den Originalbeleg in Paperless prüfen."
    case write = "Das Preisarchiv konnte nicht gesichert werden. Die bisherige Datei bleibt erhalten."
    case stale = "Das Preisarchiv wurde inzwischen geändert. Bitte erneut öffnen."
    case temporary = "Der Server ist vorübergehend nicht erreichbar."
    case input = "Bitte Serveradresse, Filter und Fahrzeug-Tag prüfen."
    case profiles = "Die gespeicherten Zuordnungen oder Belege sind nicht lesbar. Bitte das Fahrtenbuch prüfen."
    case changed = "Dieser Beleg ist schon gebucht oder gehört nicht mehr eindeutig zum Fahrzeug. Bitte neu laden."
    case date = "Belegdatum fehlt, liegt in der Zukunft oder ist ungültig. Bitte in Paperless prüfen."
    case limit = "Die Antwort ist zu groß. Bitte die Suche in Paperless eingrenzen."
    case authentication = "Zugriff verweigert. Bitte API-Token und Leserechte prüfen."
    case response = "Unerwartete Antwort. Bitte die Paperless-Adresse und den Zugriff prüfen."
}

/// The service's next URL is only a continuation flag. All requests are built
/// from the original HTTPS base, including requests for individual documents.
struct CarPaperReader {
    let server: CarPaperServer
    let assignments: CarPaperTags
    let profile: String
    let fetch: (URL) async throws -> Data

    func history(query: String, page: Int) async throws -> CarPaperPage<CarPaperDocument> {
        try await read(server.history(query: query, page: page))
    }

    func check(filter: String) async throws -> Int {
        struct Count: Decodable { let count: Int }
        let response: Count = try await read(server.check(filter: filter))
        guard response.count >= 0 else { throw CarPaperError.response }
        return response.count
    }

    func service(_ id: Int64, booked: Set<CarPaperRef>, now: Date, zone: TimeZone = .current) async throws -> CarServiceDraft {
        let ref = CarPaperRef(server: server.id, document: id)
        guard id > 0, !booked.contains(ref),
              let tag = assignments.selected(server: server.id, profile: profile) else { throw CarPaperError.changed }
        let doc: CarPaperDocument = try await read(server.service(id))
        guard doc.id == id, let tags = doc.tags,
              assignments.accepts(tags, server: server.id, profile: profile) else { throw CarPaperError.changed }
        return CarServiceDraft(source: ref, profile: profile, tag: tag, tags: tags, title: doc.title ?? "",
                               day: doc.date(now: now, zone: zone))
    }

    /// Validate membership again before requesting an image, even for an old
    /// price record. Untagged receipts are never offered for a tank booking.
    func picture(_ ref: CarPaperRef, archive: Bool, foreign: Set<CarPaperRef>) async throws -> Data {
        guard ref.server == server.id, !foreign.contains(ref), let url = server.preview(ref.document) else {
            throw CarPaperError.changed
        }
        let doc: CarPaperDocument = try await read(server.metadata(ref.document))
        guard doc.id == ref.document, let tags = doc.tags,
              assignments.otherTags(server: server.id, profile: profile).isDisjoint(with: tags),
              archive || assignments.accepts(tags, server: server.id, profile: profile) else { throw CarPaperError.changed }
        try Task.checkCancellation()
        let data = try await fetch(url)
        try Task.checkCancellation()
        guard data.count <= CarReceiptPreview.limit else { throw CarPaperError.limit }
        return data
    }

    private func read<T: Decodable>(_ url: URL?) async throws -> T {
        guard let url else { throw CarPaperError.input }
        try Task.checkCancellation()
        let data = try await fetch(url)
        try Task.checkCancellation()
        guard let result = try? JSONDecoder().decode(T.self, from: data) else { throw CarPaperError.response }
        return result
    }

    func tags() async throws -> [CarPaperTag] {
        var tags = [Int: CarPaperTag]()
        let excluded = assignments.otherTags(server: server.id, profile: profile)
        for page in 1...20 {
            let response: CarPaperPage<CarPaperTag> = try await read(server.tags(page: page))
            guard response.results.count <= 100 else { throw CarPaperError.limit }
            for tag in response.results where tag.usable && !excluded.contains(tag.id) {
                if let previous = tags[tag.id], previous != tag { throw CarPaperError.response }
                tags[tag.id] = tag
            }
            if !response.more { break }
        }
        return tags.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func receipts(filter: String, booked: Set<CarPaperRef>) async throws -> [CarPaperDocument] {
        guard let tag = assignments.selected(server: server.id, profile: profile) else { throw CarPaperError.input }
        var rows = [CarPaperDocument]()
        var seen = booked
        for page in 1...10 {
            let response: CarPaperPage<CarPaperDocument> = try await read(server.receipts(tag: tag, filter: filter, page: page))
            guard response.results.count <= 20 else { throw CarPaperError.limit }
            for doc in response.results where doc.id > 0 && assignments.accepts(doc.tags, server: server.id, profile: profile) {
                guard seen.insert(CarPaperRef(server: server.id, document: doc.id)).inserted else { continue }
                rows.append(CarPaperDocument(id: doc.id, title: doc.title, created: doc.created, tags: doc.tags, content: nil))
            }
            if !response.more { break }
        }
        return rows
    }

    func review(id: Int64, booked: Set<CarPaperRef>, now: Date) async throws -> CarReceiptDraft {
        guard assignments.selected(server: server.id, profile: profile) != nil,
              !booked.contains(CarPaperRef(server: server.id, document: id)) else { throw CarPaperError.changed }
        let doc: CarPaperDocument = try await read(server.document(id))
        guard doc.id == id, assignments.accepts(doc.tags, server: server.id, profile: profile) else { throw CarPaperError.changed }
        guard doc.content != nil else { throw CarPaperError.response }
        guard let result = doc.draft(server: server.id, now: now) else { throw CarPaperError.date }
        return result
    }
}
