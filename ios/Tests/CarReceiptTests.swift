import XCTest
@testable import SpurfalkeKit

final class CarReceiptTests: XCTestCase {
    private var vienna: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return c
    }
    private var now: Date {
        vienna.date(from: DateComponents(year: 2026, month: 4, day: 4, hour: 18))!
    }
    private func ago(_ days: Int) -> Date { vienna.date(byAdding: .day, value: -days, to: now)! }
    private func oil(_ litres: String = "1500", _ price: String = "1,237", _ total: String = "",
                     ago days: Int = 0) -> CarReceiptDraft {
        CarReceiptDraft(kind: .heating, date: ago(days), litres: litres, unit: price, total: total)
    }
    private func save(_ entry: CarReceiptDraft, in journal: inout Journal, confirm: Bool = false) -> Bool {
        journal.recordReceipt(entry, selection: .diesel, confirmed: confirm, now: now, calendar: vienna)
    }

    func testHeatingAffectsOnlyItsOwnPriceList() throws {
        var journal = Journal()
        XCTAssertTrue(save(oil(), in: &journal))
        XCTAssertTrue(journal.fills.isEmpty)
        XCTAssertTrue(journal.trips.isEmpty)
        XCTAssertNil(journal.lastFuelPeriod)
        XCTAssertEqual(CarYear(2026, journal: journal, timeZone: vienna.timeZone).fuel, 0)
        XCTAssertNil(CarCosts(CostInputs(), journal: journal, odometer: nil, selection: .all, now: now).price)
        XCTAssertFalse(FuelSelection.allCases.contains { $0.rawValue == "Heizöl" })
        let stats = CarHeatingStats(journal, now: now, calendar: vienna)
        XCTAssertEqual(stats.all.count, 1)
        XCTAssertEqual(stats.all.amount, 1855.5)
        XCTAssertEqual(try XCTUnwrap(stats.all.perLitre), 1.237, accuracy: 1e-10)
    }

    func testHeatingExamplesFromFuelArchive() throws {
        var journal = Journal()
        XCTAssertTrue(save(oil("50,00", "1,100"), in: &journal))
        XCTAssertTrue(save(oil("2000", "1.20", "2400"), in: &journal))
        let summary = CarHeatingStats(journal, now: now, calendar: vienna).all
        XCTAssertEqual(summary.count, 2)
        XCTAssertEqual(summary.amount, 2455)
        XCTAssertEqual(summary.litres, 2050)
        XCTAssertEqual(try XCTUnwrap(summary.perLitre), 2455.0 / 2050, accuracy: 1e-9)
        XCTAssertTrue(journal.fills.isEmpty)
    }

    func testThreeCentBoundaryAndExplicitAmountConfirmation() throws {
        var j = Journal()
        XCTAssertTrue(save(oil("50", "1.02", "51,03"), in: &j))
        let different = oil("50", "1.02", "51,04")
        let old = j
        XCTAssertFalse(save(different, in: &j))
        XCTAssertEqual(old, j)
        XCTAssertTrue(save(different, in: &j, confirm: true))
        let item = try XCTUnwrap(j.heating?.first)
        XCTAssertEqual(item.amount, 51.04)
        XCTAssertEqual(item.price, 51.04 / 50, accuracy: 1e-9)
    }

    func testHeatingLimitsAndBadInput() {
        var j = Journal()
        for row in [oil("0"), oil("-10"), oil("NaN"), oil("1.234,56"), oil("50000,001"), oil("10", ""),
                    oil("10", "0"), oil("10", "10.1"), oil("10", "1", "0"), oil("10", "1", "inf"),
                    oil("50000", "10", "500000,01"), oil(ago: -1)] {
            XCTAssertFalse(save(row, in: &j, confirm: true))
        }
        XCTAssertNil(j.heating)
        XCTAssertTrue(save(oil("50000", "10"), in: &j))
        XCTAssertEqual(j.heating?.first?.amount, 500000)
    }

    func testReceiptDayAndWeightedPeriodsAcrossSummerTime() throws {
        var j = Journal()
        for days in [365, 30, 0, 29, 364] {
            XCTAssertTrue(save(oil(days == 0 ? "3000" : "1000", days == 0 ? "1" : "2", ago: days), in: &j))
        }
        let stats = CarHeatingStats(j, now: now, calendar: vienna)
        XCTAssertEqual(stats.entries.map { vienna.component(.hour, from: $0.date) }, [18, 12, 12, 12, 12])
        XCTAssertEqual(stats.month.count, 2)
        XCTAssertEqual(stats.year.count, 4)
        XCTAssertEqual(stats.all.count, 5)
        XCTAssertEqual(try XCTUnwrap(stats.month.perLitre), 1.25, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(stats.year.perLitre), 1.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(stats.all.perLitre), 11000.0 / 7000, accuracy: 1e-9)
    }

    func testIdenticalDayVolumeAndAmountCountOnce() throws {
        var j = Journal()
        XCTAssertTrue(save(oil("1500.001", "1"), in: &j))
        let earlier = try XCTUnwrap(j.heating?.first)
        XCTAssertTrue(save(oil("1500.004", "1"), in: &j))
        let latest = try XCTUnwrap(j.heating?.first)
        XCTAssertTrue(save(oil("1500.004", "1", ago: 1), in: &j))
        let yesterday = try XCTUnwrap(j.heating?.first)
        let stats = CarHeatingStats(j, now: now, calendar: vienna)
        // The journal keeps insertion order. The screen orders by receipt date.
        XCTAssertEqual(stats.entries, [latest, earlier, yesterday])
        XCTAssertEqual(stats.all.count, 2)
        XCTAssertEqual(stats.duplicates, [earlier.id])
        j.heating?.removeAll { $0 == latest }
        let after = CarHeatingStats(j, now: now, calendar: vienna)
        XCTAssertEqual(after.entries, [earlier, yesterday])
        XCTAssertEqual(after.all.count, 2)
        XCTAssertTrue(after.duplicates.isEmpty)
    }

    func testLaterFuelReceiptsDoNotExcludeEarlierHeating() {
        var j = Journal()
        let fill = CarReceiptDraft(kind: .fuel(.premium), date: now, litres: "40", unit: "1,799", odometer: "24000")
        XCTAssertTrue(save(fill, in: &j))
        XCTAssertEqual(j.fills.first?.cost, 71.96)
        let csv = JournalCSV.fills(j.fills).encoded()
        XCTAssertTrue(save(oil(ago: 300), in: &j))
        XCTAssertEqual(csv, JournalCSV.fills(j.fills).encoded())
        XCTAssertEqual(CarYear(2026, journal: j).fuel, 71.96)
        XCTAssertEqual(FuelStats(j.fills, selection: .premium, now: now).all.count, 1)
        j.undoLastFill()
        XCTAssertEqual(j.heating?.count, 1)
    }

    func testVehicleGradeCompatibilityAndExistingAmountOnlyEntry() {
        var j = Journal()
        var row = CarReceiptDraft(kind: .fuel(.petrol98), date: now, litres: "30", total: "51", odometer: "10")
        XCTAssertFalse(save(row, in: &j))
        row.kind = .fuel(.diesel)
        XCTAssertTrue(save(row, in: &j))
        XCTAssertEqual(j.fills.first?.cost, 51)
        row.litres = "301"
        XCTAssertFalse(save(row, in: &j))
        row.litres = "30"
        row.odometer = "9"
        XCTAssertFalse(save(row, in: &j))
        row.odometer = ""
        row.total = ""
        XCTAssertTrue(save(row, in: &j))
        XCTAssertNil(j.fills.first?.measuredKM)
        XCTAssertNil(j.fills.first?.cost)
    }

    func testLoadingOlderJournalAndRestoringSeparateProfiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let a = directory.appendingPathComponent("a.json")
        let b = directory.appendingPathComponent("b.json")
        var journal = try JSONDecoder().decode(Journal.self, from: Data(#"{"trips":[],"fills":[]}"#.utf8))
        XCTAssertNil(journal.heating)
        try journal.write(to: b)
        XCTAssertTrue(save(oil("600", "1"), in: &journal))
        try journal.write(to: a)
        XCTAssertEqual(try Journal.read(from: a), journal)
        XCTAssertNil(try Journal.read(from: b).heating)
    }
}
