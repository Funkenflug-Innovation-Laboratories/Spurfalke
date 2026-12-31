import Foundation

struct CarReminder: Identifiable, Codable, Equatable {
    var id = UUID()
    let kind: String
    let day: Date?
    let km: Double?
    static let kinds = ["Ölwechsel", "Pickerl", "Reifen", "Service"]

    init?(kind: String, day: Date?, km: Double?) {
        guard Self.kinds.contains(kind), day != nil || km != nil else { return nil }
        if let km, !(km > 0 && km <= 10_000_000) { return nil }
        self.kind = kind
        self.day = day
        self.km = km
    }

    func due(at now: Date, odometer: Double?, calendar: Calendar = .current) -> Bool {
        if let day, calendar.startOfDay(for: day) <= now { return true }
        if let km, let odometer { return odometer >= km }
        return false
    }
}

struct CarExpense: Identifiable, Codable, Equatable {
    var id = UUID()
    let kind: String
    let day: Date
    let cents: Int
    let note: String
    var source: CarPaperRef?
    static let kinds = ["Versicherung", "Reparatur", "Service", "Reifen", "Maut", "Sonstiges", "Wartung"]

    init?(kind: String, day: Date, euros: String, note: String) {
        let amount = euros.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard Self.kinds.contains(kind), Tank.number(amount) != nil,
              var value = Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX")),
              value > 0 && value <= 10_000_000 else { return nil }
        value *= 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        guard rounded > 0 else { return nil }
        self.kind = kind
        self.day = day
        self.cents = NSDecimalNumber(decimal: rounded).intValue
        self.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct CarYear {
    struct Month {
        var km = 0.0
        var fuel = 0.0
        var otherCents = 0
        var total: Double { fuel + Double(otherCents) / 100 }
    }
    private(set) var months = Array(repeating: Month(), count: 12)
    var km: Double { months.reduce(0) { $0 + $1.km } }
    var fuel: Double { months.reduce(0) { $0 + $1.fuel } }
    var other: Double { Double(months.reduce(0) { $0 + $1.otherCents }) / 100 }

    init(_ year: Int, journal: Journal, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func index(_ date: Date) -> Int? {
            let parts = calendar.dateComponents([.year, .month], from: date)
            guard parts.year == year, let month = parts.month else { return nil }
            return month - 1
        }
        for trip in journal.trips {
            if let i = index(trip.start) { months[i].km += trip.metres / 1000 }
        }
        for fill in journal.fills {
            if let i = index(fill.date) { months[i].fuel += fill.cost ?? 0 }
        }
        for row in journal.expenses ?? [] {
            if let i = index(row.day) { months[i].otherCents += row.cents }
        }
    }
}

enum CarPurpose: String, CaseIterable {
    case open = "Offen", personal = "Privat", business = "Dienstlich", commute = "Arbeitsweg"
}

struct CarPeriodComparison {
    var month = 0.0, previousMonth = 0.0, year = 0.0, previousYear = 0.0
    var byPurpose: [CarPurpose:Double] = [:]

    init(_ trips: [Trip], at date: Date, calendar: Calendar = .current) {
        guard let m = calendar.dateInterval(of: .month, for: date),
              let y = calendar.dateInterval(of: .year, for: date),
              let pm = calendar.date(byAdding: .month, value: -1, to: m.start),
              let py = calendar.date(byAdding: .year, value: -1, to: y.start) else { return }
        for trip in trips {
            let km = trip.metres / 1000
            if trip.start >= m.start && trip.start < m.end {
                month += km
                byPurpose[trip.purpose, default: 0] += km
            } else if trip.start >= pm && trip.start < m.start { previousMonth += km }
            if trip.start >= y.start && trip.start < y.end { year += km }
            else if trip.start >= py && trip.start < y.start { previousYear += km }
        }
    }
}

struct FrequentDestinations {
    struct Arrival: Identifiable {
        let id: UUID
        let point: Fix
        var visits = 1
    }

    private(set) var unreadable = 0
    private(set) var matches: [Arrival] = []

    init(trips: [Trip], store: CarJournalStore) throws {
        // Newest qualifying arrival stays the centre, as in Android Journey99.
        // Read a single archive at a time and never persist a location index.
        var groups: [Arrival] = []
        for trip in trips.prefix(300) {
            try Task.checkCancellation()
            guard trip.interrupted != true else { continue }
            let destination: Fix?
            do { destination = try store.samples(for: trip).last?.fix }
            catch { unreadable += 1; continue }
            guard let destination else { continue }
            if let i = groups.firstIndex(where: { destination.metres(from: $0.point) <= 120 }) {
                groups[i].visits += 1
            } else { groups.append(Arrival(id: trip.id, point: destination)) }
        }
        matches = groups.filter { $0.visits >= 3 }.sorted { $0.visits > $1.visits }
    }
}

/// A pair from the complete vehicle journal, even across a month boundary.
/// Store the confirmed pair so a later save cannot select a different row.
struct CarTripJoin: Equatable {
    let first: Trip
    let next: Trip
    var gap: TimeInterval { next.start.timeIntervalSince(first.end) }

    init?(journal: Journal, startingAt id: UUID) {
        guard let index = journal.trips.firstIndex(where: { $0.id == id }), index > 0 else { return nil }
        let a = journal.trips[index], b = journal.trips[index - 1]
        guard a.id != b.id, a.start <= a.end, a.end <= b.start, b.start <= b.end,
              journal.pendingTrip?.id != a.id, journal.pendingTrip?.id != b.id else { return nil }
        first = a
        next = b
    }

    func prepare(using store: CarJournalStore, purpose: CarPurpose, note: String) throws -> Prepared {
        var merged = first
        merged.purpose = purpose
        merged.note = [note, next.note].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        merged.end = next.end
        merged.metres += next.metres
        merged.joinedPause = (first.joinedPause ?? 0) + gap + (next.joinedPause ?? 0)
        if next.interrupted == true { merged.interrupted = true }
        if let more = next.measurement {
            var total = first.measurement ?? FuelMeasurement()
            try total.addLeg(more)
            merged.measurement = total
        }
        var samples = try store.samples(for: first)
        var following = try store.samples(for: next)
        if !samples.isEmpty && !following.isEmpty { following[0].newLeg = true }
        samples.append(contentsOf: following)
        merged.sampleArchive = nil
        merged.samples = samples.isEmpty ? nil : samples
        // Encode the potentially large result before replacing either source.
        return Prepared(pair: self, result: try store.archived(merged), store: store)
    }

    struct Prepared {
        fileprivate let pair: CarTripJoin
        fileprivate let result: Trip
        fileprivate let store: CarJournalStore

        func commit(in current: Journal, receipts: Set<UUID>? = nil) throws -> Journal {
            guard CarTripJoin(journal: current, startingAt: pair.first.id) == pair,
                  let i = current.trips.firstIndex(where: { $0.id == pair.first.id })
            else { throw CocoaError(.fileWriteFileExists) }
            var updated = current
            if let receipts { updated.setReceipts(receipts, for: pair.first.id) }
            updated.reassignReceipts(from: pair.next.id, to: pair.first.id)
            updated.trips.replaceSubrange((i-1)...i, with: [result])
            let retired = Set([pair.first.sampleArchive, pair.next.sampleArchive].compactMap { $0 })
            return try store.write(updated, removing: retired)
        }
    }
}

extension Trip {
    var purpose: CarPurpose {
        get {
            if business { return .business }
            if commute == true { return .commute }
            return unassigned == true ? .open : .personal
        }
        set {
            business = newValue == .business
            commute = newValue == .commute ? true : nil
            unassigned = newValue == .open ? true : nil
        }
    }
}

extension Journal {
    @discardableResult
    mutating func addFavorite(named name: String, at point: Fix) -> Bool {
        storePlace(CarDestination.place(point.latitude, point.longitude), name: name) == .saved
    }

    // Match only the endpoints the user chose to record. A recovered partial
    // trip has no reliable destination and must not be classified automatically.
    func isCommute(_ trip: Trip) -> Bool {
        guard recognizeCommute == true, trip.interrupted != true, !trip.business,
              let home = places?.first(where: { $0.title == "Zuhause" }),
              let work = places?.first(where: { $0.title == "Arbeit" }),
              let start = trip.samples?.first, let end = trip.samples?.last,
              let a = start.latitude, let b = start.longitude,
              let c = end.latitude, let d = end.longitude else { return false }
        func point(_ lat: Double, _ lon: Double) -> Fix {
            Fix(time: trip.start, latitude: lat, longitude: lon, kmh: 0, accuracy: 1)
        }
        let h = point(home.latitude, home.longitude), w = point(work.latitude, work.longitude)
        guard h.metres(from: w) >= 400 else { return false }
        let first = point(a,b), last = point(c,d)
        return (first.metres(from: h) <= 200 && last.metres(from: w) <= 200)
            || (first.metres(from: w) <= 200 && last.metres(from: h) <= 200)
    }
}
