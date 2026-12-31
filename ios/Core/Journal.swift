import Foundation

struct Fill: Identifiable, Codable, Equatable {
    let id: UUID
    let date: Date
    let odometer: Double
    let litres: Double
    let cost: Double?
    let full: Bool
    #if CAR
    var grade: FuelGrade?
    var source: CarPaperRef?
    var withoutOdometer: Bool?
    var assignedTrip: UUID?
    var measuredKM: Double? { withoutOdometer == true ? nil : odometer }
    #endif

    init?(date: Date, odometer: Double, litres: Double, cost: Double?, full: Bool) {
        guard (0...99_999_999).contains(odometer), litres > 0, litres <= 2000,
              cost.map({ (0...1_000_000).contains($0) }) ?? true else { return nil }
        self.id = UUID()
        self.date = date
        self.odometer = odometer
        self.litres = litres
        self.cost = cost
        self.full = full
    }
}

/// The opening full tank supplies the baseline only. Partial fills after
/// the closing full tank belong to the next period.
struct FuelPeriod {
    let start: Fill
    let end: Fill
    let litres: Double
    let cost: Double?

    var kilometres: Double { end.odometer - start.odometer }
    var consumption: Double { litres * 100 / kilometres }
    var costPer100: Double? {
        guard let cost else { return nil }
        let value = cost * 100 / kilometres
        return value.isFinite ? value : nil
    }

    init?(fills: [Fill]) {
        #if CAR
        let isAnchor: (Fill) -> Bool = { $0.full && $0.measuredKM != nil }
        #else
        let isAnchor: (Fill) -> Bool = { $0.full }
        #endif
        guard let last = fills.firstIndex(where: isAnchor),
              let first = fills[(last + 1)...].firstIndex(where: isAnchor),
              fills[last].odometer > fills[first].odometer else { return nil }
        start = fills[first]
        end = fills[last]
        let receipts = fills[last..<first]
        litres = receipts.reduce(0) { $0 + $1.litres }
        let prices = receipts.compactMap(\.cost)
        cost = prices.count == receipts.count ? prices.reduce(0, +) : nil
        guard consumption.isFinite && consumption > 0 else { return nil }
    }
}

/// Only propose changes that fit the manual fields. A receipt must not
/// roll the car's odometer back or reset the trip counter after a partial fill.
struct FuelProfileProposal {
    let odometer: String?
    let rate: String?
    let canReset: Bool

    init(latest: Fill, period: FuelPeriod?, odometer: String, rate: String, distance: String) {
        let decimal = FloatingPointFormatStyle<Double>.number
            .locale(Locale(identifier: "de_AT")).grouping(.never)
        let km = latest.odometer.formatted(decimal.precision(.fractionLength(0...6)))
        let oldKM = Tank.number(odometer)
        let behind = oldKM.map { $0 > latest.odometer } ?? false
        #if CAR
        let known = latest.measuredKM != nil
        #else
        let known = true
        #endif
        self.odometer = known && !behind && oldKM != latest.odometer && Tank.number(km) == latest.odometer ? km : nil
        canReset = latest.full && (known ? !behind : true) && Tank.number(distance) != 0
        if let value = period?.consumption, value <= 200 {
            let text = value.formatted(decimal.precision(.fractionLength(1...2)))
            if let rounded = Tank.number(text), rounded > 0, rounded != Tank.number(rate) {
                self.rate = text
                return
            }
        }
        self.rate = nil
    }
}

/// One local profile per installation. Newest entries come first.
struct Journal: Codable, Equatable {
    #if CAR
    var places: [CarPlace]?
    var reminders: [CarReminder]?
    var expenses: [CarExpense]?
    var heating: [CarHeatingReceipt]?
    var recognizeCommute: Bool?

    func availableReceipts(for trip: UUID) -> [Fill] {
        guard trips.contains(where: { $0.id == trip }) else { return [] }
        return fills.filter { $0.assignedTrip == nil || $0.assignedTrip == trip }
    }

    mutating func setReceipts(_ ids: Set<UUID>, for trip: UUID) {
        guard trips.contains(where: { $0.id == trip }) else { return }
        for i in fills.indices where fills[i].assignedTrip == nil || fills[i].assignedTrip == trip {
            fills[i].assignedTrip = ids.contains(fills[i].id) ? trip : nil
        }
    }

    mutating func reassignReceipts(from source: UUID, to target: UUID?) {
        if let target, !trips.contains(where: { $0.id == target }) { return }
        for i in fills.indices where fills[i].assignedTrip == source { fills[i].assignedTrip = target }
    }
    #endif
    var trips: [Trip] = []
    private(set) var fills: [Fill] = []
    private(set) var pendingTrip: Trip?

    // Keep the checkpoint in the same atomic transaction as the journal. A crash
    // cannot leave a separate draft that resurrects a completed or deleted trip.
    func needsCheckpoint(for trip: Trip) -> Bool {
        guard let pendingTrip, pendingTrip.id == trip.id else { return true }
        return trip.end.timeIntervalSince(pendingTrip.end) >= 30
    }

    mutating func checkpoint(_ trip: Trip) {
        guard needsCheckpoint(for: trip) else { return }
        if pendingTrip?.id != trip.id { recoverInterruptedTrip() }
        pendingTrip = trip
    }

    mutating func finish(_ trip: Trip) {
        if pendingTrip?.id == trip.id { pendingTrip = nil }
        guard !trips.contains(where: { $0.id == trip.id }) else { return }
        #if CAR
        var saved = trip
        if isCommute(trip) { saved.purpose = .commute }
        trips.insert(saved, at: 0)
        #else
        trips.insert(trip, at: 0)
        #endif
    }

    @discardableResult
    mutating func recoverInterruptedTrip() -> Bool {
        guard var partial = pendingTrip else { return false }
        partial.interrupted = true
        finish(partial)
        return true
    }

    mutating func append(_ fill: Fill) -> Bool {
        if let previous = fills.first {
            guard fill.odometer >= previous.odometer, fill.date >= previous.date else { return false }
        }
        fills.insert(fill, at: 0)
        return true
    }

    mutating func undoLastFill() {
        if !fills.isEmpty { fills.removeFirst() }
    }

    var lastFuelPeriod: FuelPeriod? { FuelPeriod(fills: fills) }
    var lastConsumption: Double? { lastFuelPeriod?.consumption }

    static func read(from file: URL) throws -> Journal {
        do { return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file)) }
        catch CocoaError.fileReadNoSuchFile { return Journal() }
    }

    func write(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(self)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }
}

/// A point-in-time selection. No app storage or temporary files are involved.
enum JournalCSV {
    case trips([Trip], notes: Bool)
    case fills([Fill])

    var count: Int {
        switch self {
        case let .trips(rows, _): return rows.count
        case let .fills(rows): return rows.count
        }
    }

    func encoded() -> Data {
        let iso = ISO8601DateFormatter()
        var result = Data([0xEF, 0xBB, 0xBF]) // Let desktop spreadsheet apps detect UTF-8.
        func row(_ fields: [String]) {
            result.append(contentsOf: (fields.joined(separator: ";") + "\r\n").utf8)
        }
        func number(_ value: Double, digits: Int) -> String {
            String(format: "%.*f", locale: Locale(identifier: "en_US_POSIX"), digits, value)
                .replacingOccurrences(of: ".", with: ",")
        }
        switch self {
        case let .trips(trips, notes):
            row(["Beginn (UTC)", "Ende (UTC)", "Dauer (s)", "Strecke (km)", "Fahrzeug", "Zweck", "Status"]
                + (notes ? ["Notiz"] : []))
            for trip in trips.reversed() {
                row([iso.string(from: trip.start), iso.string(from: trip.end),
                     number(trip.seconds, digits: 0), number(trip.metres / 1000, digits: 3),
                     Self.text(trip.vehicle), trip.purposeTitle,
                     trip.interrupted == true ? "Unterbrochen" : "Abgeschlossen"]
                    + (notes ? [Self.text(trip.note)] : []))
            }
        case let .fills(fills):
            var header = ["Zeitpunkt (UTC)", "Kilometerstand (km)", "Menge (l)", "Gesamtpreis (EUR)", "Tankung"]
            #if CAR
            let grades = fills.contains { $0.grade != nil }
            if grades { header.append("Sorte") }
            #endif
            row(header)
            for fill in fills.reversed() {
                var fields = [iso.string(from: fill.date), number(fill.odometer, digits: 3),
                              number(fill.litres, digits: 3), fill.cost.map { number($0, digits: 2) } ?? "",
                              fill.full ? "Voll" : "Teil"]
                #if CAR
                if fill.measuredKM == nil { fields[1] = "" }
                if grades { fields.append(fill.grade?.rawValue ?? "") }
                #endif
                row(fields)
            }
        }
        return result
    }

    private static func text(_ input: String) -> String {
        // CSV quotes alone do not prevent spreadsheets from evaluating formula-like text.
        let ignored = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
            .union(CharacterSet(charactersIn: "\u{FEFF}"))
        let first = input.trimmingCharacters(in: ignored).unicodeScalars.first
        let prefix = first.map { "=+-@＝＋－＠".unicodeScalars.contains($0) } == true ? "'" : ""
        return "\"" + prefix + input.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

extension Journal {
    func exportTrips(businessOnly: Bool = false, notes: Bool = false) -> JournalCSV {
        .trips(businessOnly ? trips.filter(\.business) : trips, notes: notes)
    }
}
