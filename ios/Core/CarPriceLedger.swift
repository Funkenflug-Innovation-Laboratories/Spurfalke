import Foundation

struct CarPurchaseKey: Hashable {
    let day: Date
    let hundredths, cents: Double

    init(date: Date, litres: Double, amount: Double, calendar: Calendar) {
        day = calendar.startOfDay(for: date)
        hundredths = (litres * 100).rounded()
        cents = (amount * 100).rounded()
    }
}

struct CarPriceRecord: Identifiable {
    enum Status: String {
        case booked = "Im Tankbuch", included = "Im Preis enthalten", duplicate = "Mögliches Duplikat"
        case check = "Beleg prüfen", excluded = "Ausgeschlossen", other = "Andere Sorte"
        case heating = "Nur Heizölpreis", heatingBooked = "Als Heizöl gespeichert", off = "Nur Tankbuch aktiv"
    }
    let item: CarPriceItem
    let value: CarPriceValue
    let status: Status
    var id: Int64 { item.id }
    var booked: Bool { status == .booked || status == .heatingBooked }
    var group: CarPriceKind { booked ? value.kind : value.group }
}

/// Prices may include unbooked receipts. Consumption, mileage and fuel level
/// always come exclusively from the original journal.
struct CarPriceLedger {
    let stats: FuelStats
    let heating: CarHeatingStats
    let records: [CarPriceRecord]
    let breakdown: [CarPriceKind: FuelStats.Price]
    let added: Int

    init(_ journal: Journal, archive: CarPriceArchive?, selection: FuelSelection,
         now: Date = Date(), calendar: Calendar = .current) {
        let oil = CarHeatingStats(journal, archive: archive, now: now, calendar: calendar)
        heating = oil
        var result = FuelStats(journal.fills, selection: selection, now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let month = calendar.date(byAdding: .day, value: -29, to: today) ?? today
        let year = calendar.date(byAdding: .day, value: -364, to: today) ?? today
        var all = FuelStats.Price(), recent = FuelStats.Price(), annual = FuelStats.Price()
        var groups = [CarPriceKind: FuelStats.Price]()
        var purchases = Set<CarPurchaseKey>()
        var perKind = [CarPriceKind: Set<CarPurchaseKey>]()
        var linked = [CarPaperRef: CarPriceValue]()
        var counted = Set<CarPaperRef>()
        var rows = [CarPriceRecord]()
        var extra = 0

        func add(_ date: Date, _ litres: Double, _ amount: Double) {
            all.add(litres: litres, amount: amount)
            if date >= month { recent.add(litres: litres, amount: amount) }
            if date >= year { annual.add(litres: litres, amount: amount) }
        }

        for fill in journal.fills where fill.date <= now {
            let grade = fill.grade ?? .unknown
            let kind = CarPriceKind(grade)
            if let ref = fill.source {
                guard counted.insert(ref).inserted else { continue }
                linked[ref] = CarPriceValue(kind: kind, date: fill.date, litres: fill.litres, amount: fill.cost)
            }
            guard let amount = fill.cost, amount > 0 else { continue }
            let key = CarPurchaseKey(date: fill.date, litres: fill.litres, amount: amount, calendar: calendar)
            // Two deliberate entries in the tank book remain two purchases.
            groups[kind, default: FuelStats.Price()].add(fill)
            perKind[kind, default: []].insert(key)
            if selection.matches(grade, exact: true) {
                add(fill.date, fill.litres, amount)
                purchases.insert(key)
            }
        }
        for item in oil.entries {
            if let ref = item.source {
                linked[ref] = CarPriceValue(kind: .heating, date: item.date, litres: item.litres, amount: item.amount)
            }
        }
        if let archive {
            var seen = Set<Int64>()
            let maintenance = journal.serviceIDs
            for item in archive.items where item.id > 0 && seen.insert(item.id).inserted {
                let key = CarPaperRef(server: archive.server, document: item.id)
                guard !maintenance.contains(key) else { continue }
                if let actual = linked[key] {
                    rows.append(CarPriceRecord(item: item, value: actual,
                                               status: actual.kind == .heating ? .heatingBooked : .booked))
                    continue
                }
                let value = item.value
                let status: CarPriceRecord.Status
                if value.kind == .excluded { status = .excluded }
                else if value.valid, let date = value.date, date <= now, let litres = value.litres, let amount = value.amount {
                    if value.kind == .heating {
                        status = oil.archiveIDs.contains(item.id) ? .heating : .duplicate
                    } else {
                        let stamp = CarPurchaseKey(date: date, litres: litres, amount: amount, calendar: calendar)
                        if perKind[value.kind, default: []].insert(stamp).inserted {
                            groups[value.kind, default: FuelStats.Price()].add(litres: litres, amount: amount)
                        }
                        if selection == .all { status = .off }
                        else if !value.kind.matches(selection) { status = .other }
                        else if purchases.insert(stamp).inserted {
                            add(date, litres, amount)
                            extra += 1
                            status = .included
                        } else { status = .duplicate }
                    }
                } else { status = .check }
                rows.append(CarPriceRecord(item: item, value: value, status: status))
            }
        }
        result.all = all
        result.month = recent
        result.year = annual
        stats = result
        added = extra
        records = rows.sorted {
            ($0.value.date ?? .distantPast, $0.id) > ($1.value.date ?? .distantPast, $1.id)
        }
        breakdown = groups
    }
}
