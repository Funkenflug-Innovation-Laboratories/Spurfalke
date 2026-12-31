import Foundation

enum FuelGrade: String, CaseIterable, Codable {
    case unknown = "Ohne Sorte"
    case petrol95 = "Super 95", petrol98 = "Super Plus 98", petrol100 = "Super 100"
    case diesel = "Diesel", premium = "Diesel Plus"

    var dieselFuel: Bool { self == .diesel || self == .premium }
}

enum FuelSelection: String, CaseIterable, Codable {
    case all = "Alle Sorten", petrol = "Alle Benzinsorten", diesel = "Alle Dieselsorten"
    case petrol95 = "Super 95", petrol98 = "Super Plus 98", petrol100 = "Super 100"
    case regular = "Diesel", premium = "Diesel Plus"

    var dieselFuel: Bool? {
        switch self {
        case .all: return nil
        case .diesel, .regular, .premium: return true
        default: return false
        }
    }

    func matches(_ grade: FuelGrade, exact: Bool) -> Bool {
        if self == .all || grade == .unknown { return true }
        if !exact || self == .diesel || self == .petrol { return grade.dieselFuel == dieselFuel }
        return grade.rawValue == rawValue
    }
}

struct FuelStats {
    struct Price {
        var count = 0
        var litres = 0.0, amount = 0.0
        var perLitre: Double? { litres > 0 ? amount / litres : nil }
        mutating func add(_ fill: Fill) {
            guard let price = fill.cost, price > 0 else { return }
            add(litres: fill.litres, amount: price)
        }
        mutating func add(litres: Double, amount: Double) {
            count += 1
            self.litres += litres
            self.amount += amount
        }
    }

    var all = Price(), month = Price(), year = Price()
    var kilometres = 0.0, litres = 0.0
    var rate: Double? { kilometres > 0 && litres > 0 ? litres * 100 / kilometres : nil }

    init(_ fills: [Fill], selection: FuelSelection, now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let monthStart = calendar.date(byAdding: .day, value: -29, to: today)!
        let yearStart = calendar.date(byAdding: .day, value: -364, to: today)!
        var anchor: Double?
        var used = 0.0
        for fill in fills.reversed() where fill.date <= now {
            let grade = fill.grade ?? .unknown
            guard selection.matches(grade, exact: false) else { continue }
            if selection.matches(grade, exact: true) {
                all.add(fill)
                if fill.date >= monthStart { month.add(fill) }
                if fill.date >= yearStart { year.add(fill) }
            }
            used += fill.litres
            if fill.full && fill.measuredKM != nil {
                if let anchor, fill.odometer > anchor {
                    kilometres += fill.odometer - anchor
                    litres += used
                }
                anchor = fill.odometer
                used = 0
            }
        }
    }
}

struct CarTank {
    let percent: Double?
    let litres: Double?
    let range: Double?
    let source: String

    init(book: Journal, live: Trip?, capacity: Double?, rate: Double?, odometer: Double?,
         manualPercent: Double?, distance: Double?, manualDate: Date?, sensor: Double?) {
        let size = capacity.flatMap { $0 > 0 && $0 <= 2000 ? $0 : nil }
        let use = rate.flatMap { $0 > 0 && $0 <= 200 ? $0 : nil }
        let full = book.fills.first(where: { $0.full })
        let useReceipt = full.map { $0.date > (manualDate ?? .distantPast) } ?? false
        let anchor = useReceipt ? full?.date : manualDate
        var start = useReceipt ? 100.0 : manualPercent ?? (distance != nil ? 100 : nil)
        if let n = start, !(0...100).contains(n) { start = nil }
        let added = book.fills.prefix { !$0.full && $0.date > (anchor ?? .distantPast) }.reduce(0) { $0 + $1.litres }
        var km = distance
        if let anchor {
            let completed = book.trips.filter { $0.start >= anchor }.reduce(0) { $0 + $1.metres } / 1000
            let underway = live.flatMap { $0.start >= anchor ? $0.metres / 1000 : nil } ?? 0
            if useReceipt {
                if let a = full?.measuredKM, let odometer, odometer >= a {
                    km = max(odometer - a, completed) + underway
                } else if book.trips.contains(where: { $0.start < anchor && $0.end > anchor }) ||
                            (live.map { $0.start < anchor } ?? false) {
                    km = nil
                } else { km = completed + underway }
            } else { km = (distance ?? 0) + completed + underway }
        }
        if let sensor, (0...100).contains(sensor) {
            source = "OBD"
            percent = sensor
        } else if let start, let size, let use, let km, km >= 0 {
            source = "Schätzung"
            percent = max(0, min(100, start + (added * 100 - km * use) / size))
        } else {
            source = start == nil ? "Startwert fehlt" : "Startwert"
            percent = start
        }
        if let percent, let size { litres = size * percent / 100 } else { litres = nil }
        if let litres, let use, source != "Startwert" { range = 100 * litres / use } else { range = nil }
    }
}

enum CostField: String, CaseIterable, Codable {
    case price = "Kaufpreis in €", start = "Kilometerstand beim Kauf", value = "Heutiger Fahrzeugwert in €"
    case oil = "Ölwechsel in €", oilKm = "Ölwechsel alle … km", service = "Service in €", serviceKm = "Service alle … km"
    case repairs = "Weitere Wartung seit Kauf in €", fixed = "Fixkosten pro Jahr in €", annualKm = "Jahreskilometer"
    case rate = "Ersatzverbrauch in l/100 km", litrePrice = "Ersatzpreis in €/l"

    func number(_ input: String) -> Double? {
        var text = input.replacingOccurrences(of: " ", with: "")
        if self != .rate && self != .litrePrice,
           text.range(of: #"^[1-9][0-9]{0,2}(\.[0-9]{3})+(,[0-9]+)?$"#, options: .regularExpression) != nil {
            text = text.replacingOccurrences(of: ".", with: "")
        }
        guard let n = Tank.number(text), n <= (self == .rate ? 200 : 100_000_000) else { return nil }
        if [.rate, .litrePrice, .oilKm, .serviceKm, .annualKm].contains(self) && n == 0 { return nil }
        return n
    }
}

struct CostInputs: Codable, Equatable {
    var values: [CostField: String] = [:]
    subscript(_ field: CostField) -> Double? { field.number(values[field] ?? "") }

    func issue(odometer: Double?) -> String? {
        for field in CostField.allCases where !(values[field] ?? "").isEmpty && self[field] == nil {
            return "Eingabe prüfen · " + field.rawValue
        }
        for (price, interval) in [(CostField.oil, CostField.oilKm), (.service, .serviceKm), (.fixed, .annualKm)] {
            if self[price] == nil && self[interval] != nil { return "Betrag fehlt · " + price.rawValue }
            if price != .fixed && self[price] != nil && self[interval] == nil { return "Intervall fehlt · " + interval.rawValue }
        }
        if let odometer, let start = self[.start], start > odometer { return "Der Kilometerstand beim Kauf liegt über dem aktuellen Stand." }
        return nil
    }
}

struct CarCosts {
    let stats: FuelStats
    let annualKm, rate, price, fuel, oil, service, repairs, fixed, loss, running, total: Double?
    let estimatedKm: Bool
    let source: String
    let obd: FuelAnalysis
    var partial: Bool { [fuel, oil, service, repairs, fixed, loss].contains(nil) }

    static func projection(_ trips: [Trip], now: Date) -> Double? {
        let year: TimeInterval = 365 * 86400
        let valid = trips.filter { $0.metres > 0 && $0.end <= now && $0.interrupted != true }
        guard let first = valid.map(\.start).min() else { return nil }
        let time = min(year, now.timeIntervalSince(first))
        let km = valid.filter { now.timeIntervalSince($0.start) <= year }.reduce(0) { $0 + $1.metres } / 1000
        return time >= 30 * 86400 && km > 0 ? km * year / time : nil
    }

    init(_ input: CostInputs, journal: Journal, odometer: Double?, selection: FuelSelection,
         now: Date = Date(), lambda: CarLambdaIndex = CarLambdaIndex(), prices: CarPriceLedger? = nil) {
        stats = prices?.stats ?? FuelStats(journal.fills, selection: selection, now: now)
        obd = FuelAnalysis(trips: journal.trips, lambda: selection.dieselFuel == true ? lambda : CarLambdaIndex())
        annualKm = input[.annualKm] ?? Self.projection(journal.trips, now: now)
        estimatedKm = input[.annualKm] == nil && annualKm != nil
        rate = obd.rate ?? stats.rate ?? input[.rate]
        source = obd.rate != nil ? "OBD" : stats.rate != nil ? "Tankbuch" : rate != nil ? "Eingabe" : "offen"
        price = stats.all.perLitre ?? input[.litrePrice]
        func divide(_ amount: Double?, _ km: Double?) -> Double? {
            guard let amount, let km, km > 0 else { return nil }
            return amount / km
        }
        let sincePurchase = input[.start].flatMap { start in odometer.map { $0 - start } }
        if let value = input[.value], let cost = input[.price] { loss = divide(max(0, cost - value), sincePurchase) }
        else { loss = nil }
        repairs = divide(input[.repairs], sincePurchase)
        oil = divide(input[.oil], input[.oilKm])
        service = divide(input[.service], input[.serviceKm])
        fixed = divide(input[.fixed], annualKm)
        if let price, let rate { fuel = rate * price / 100 } else { fuel = nil }
        running = Self.sum([fuel, oil, service, repairs, fixed])
        total = Self.sum([running, loss])
    }

    private static func sum(_ items: [Double?]) -> Double? {
        let known = items.compactMap { $0 }
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    func amount(_ trip: Trip) -> Double? {
        if let own = obd.measurement(for: trip)?.rate(metres: trip.metres), let price {
            return (own * price / 100 + (total ?? 0) - (fuel ?? 0)) * trip.metres / 1000
        }
        return total.map { $0 * trip.metres / 1000 }
    }
}
