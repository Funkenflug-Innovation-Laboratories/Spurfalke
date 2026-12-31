import Foundation

/// Heating purchases are price observations only. They are never Fill records.
struct CarHeatingReceipt: Identifiable, Codable, Equatable {
    let id: UUID
    let date: Date
    let litres, amount: Double
    var source: CarPaperRef?
    var price: Double { amount / litres }
    var valid: Bool {
        litres > 0 && litres <= 50_000 && amount > 0 && amount <= 500_000 && price.isFinite
    }
}

struct CarReceiptDraft {
    enum Kind: Hashable {
        case fuel(FuelGrade)
        case heating
        var title: String {
            switch self {
            case .fuel(let grade): return grade.rawValue
            case .heating: return "Heizöl"
            }
        }
    }

    enum Problem: String, Error {
        case date = "Das Datum darf nicht in der Zukunft liegen."
        case quantity = "Für eine Tankung mehr als 0 und höchstens 300 Liter eingeben."
        case heatingQuantity = "Für Heizöl mehr als 0 und höchstens 50.000 Liter eingeben."
        case unit = "Der Literpreis muss größer als 0 und höchstens 10 € sein."
        case total = "Für eine Tankung einen positiven Belegbetrag bis 3.000 € eingeben."
        case heatingTotal = "Für Heizöl einen positiven Belegbetrag bis 500.000 € eingeben."
        case odometer = "Der Kilometerstand darf nicht zurückgehen und höchstens 3.000.000 km betragen."
        case order = "Das Datum liegt vor der letzten Tankung."
        case incompatible = "Andere Kraftstoffsorte. Bitte das Fahrzeug und die Sorte unter „Spritpreise“ prüfen."
        case duplicate = "Dieser Beleg ist bereits im aktuellen Fahrzeugprofil gebucht."
        case grade = "Die Kraftstoffsorte konnte nicht eindeutig erkannt werden. Bitte eine Sorte wählen."
    }

    var kind = Kind.fuel(.unknown)
    var date = Date()
    var litres = "", unit = "", total = "", odometer = ""
    var full = true
    var source: CarPaperRef?

    struct Review {
        let litres: Double
        let expected, amount: Double?
        var mismatch: Bool {
            guard let expected, let amount else { return false }
            // Three cents exactly are allowed. Ignore binary rounding noise at that boundary.
            return abs(expected - amount) > 0.03 + 4 * max(expected.ulp, amount.ulp)
        }
    }

    func review(in journal: Journal, selection: FuelSelection, now: Date = Date(),
                calendar: Calendar = .current) -> Result<Review, Problem> {
        let oil = kind == .heating
        if let source {
            guard !journal.paperIDs.contains(source) else { return .failure(.duplicate) }
            if kind == .fuel(.unknown) { return .failure(.grade) }
        }
        guard date <= now || (oil && calendar.isDate(date, inSameDayAs: now)) else { return .failure(.date) }
        guard let volume = Tank.number(litres), volume > 0, volume <= (oil ? 50_000 : 300) else {
            return .failure(oil ? .heatingQuantity : .quantity)
        }
        let price = Tank.number(unit)
        if oil || source != nil || !unit.isEmpty {
            guard let price, price > 0, price <= 10 else { return .failure(.unit) }
        }
        let expected = price.map { volume * $0 }
        let paid = total.isEmpty ? expected.map { ($0 * 100).rounded() / 100 } : Tank.number(total)
        if oil || !total.isEmpty || price != nil {
            guard let paid, paid > 0, paid <= (oil ? 500_000 : 3_000), (paid / volume).isFinite else {
                return .failure(oil ? .heatingTotal : .total)
            }
            if price == nil && paid / volume > 10 { return .failure(.unit) }
        }
        if case .fuel(let grade) = kind {
            guard selection.matches(grade, exact: false) else { return .failure(.incompatible) }
            let previous = journal.fills.first
            if !odometer.isEmpty {
                guard let km = Tank.number(odometer), km >= (previous?.odometer ?? 0), km <= 3_000_000 else {
                    return .failure(.odometer)
                }
            }
            if let previous, date < previous.date { return .failure(.order) }
        }
        return .success(Review(litres: volume, expected: expected, amount: paid))
    }
}

extension Journal {
    @discardableResult
    mutating func recordReceipt(_ draft: CarReceiptDraft, selection: FuelSelection,
                                confirmed: Bool = false, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard case .success(let result) = draft.review(in: self, selection: selection, now: now, calendar: calendar),
              confirmed || !result.mismatch else { return false }
        switch draft.kind {
        case .fuel(let grade):
            let km = Tank.number(draft.odometer) ?? fills.first?.odometer ?? 0
            guard var entry = Fill(date: draft.date, odometer: km, litres: result.litres,
                                   cost: result.amount, full: draft.full) else { return false }
            entry.grade = grade
            entry.source = draft.source
            entry.withoutOdometer = draft.odometer.isEmpty
            return append(entry)
        case .heating:
            guard let amount = result.amount else { return false }
            let date: Date
            if calendar.isDate(draft.date, inSameDayAs: now) { date = now }
            else {
                guard let midday = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: draft.date) else { return false }
                date = midday
            }
            let item = CarHeatingReceipt(id: UUID(), date: date, litres: result.litres, amount: amount, source: draft.source)
            guard item.valid else { return false }
            if heating == nil { heating = [] }
            heating?.insert(item, at: 0)
            return true
        }
    }
}

struct CarHeatingStats {
    let entries: [CarHeatingReceipt]
    private(set) var duplicates = Set<UUID>()
    private(set) var archiveIDs = Set<Int64>()
    private(set) var all = FuelStats.Price(), month = FuelStats.Price(), year = FuelStats.Price()

    init(_ journal: Journal, archive: CarPriceArchive? = nil, now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let monthStart = calendar.date(byAdding: .day, value: -29, to: today) ?? today
        let yearStart = calendar.date(byAdding: .day, value: -364, to: today) ?? today
        entries = (journal.heating ?? []).filter { $0.valid && $0.date <= now }.sorted { $0.date > $1.date }
        var seen = Set<CarPurchaseKey>()
        for item in entries {
            let key = CarPurchaseKey(date: item.date, litres: item.litres, amount: item.amount, calendar: calendar)
            guard seen.insert(key).inserted else { duplicates.insert(item.id); continue }
            all.add(litres: item.litres, amount: item.amount)
            if item.date >= monthStart { month.add(litres: item.litres, amount: item.amount) }
            if item.date >= yearStart { year.add(litres: item.litres, amount: item.amount) }
        }
        if let archive {
            var linked = journal.paperIDs
            for item in archive.items {
                let value = item.value
                guard value.kind == .heating, value.valid, let date = value.date, date <= now,
                      let litres = value.litres, let amount = value.amount,
                      linked.insert(CarPaperRef(server: archive.server, document: item.id)).inserted,
                      seen.insert(CarPurchaseKey(date: date, litres: litres, amount: amount, calendar: calendar)).inserted
                else { continue }
                archiveIDs.insert(item.id)
                all.add(litres: litres, amount: amount)
                if date >= monthStart { month.add(litres: litres, amount: amount) }
                if date >= yearStart { year.add(litres: litres, amount: amount) }
            }
        }
    }
}
