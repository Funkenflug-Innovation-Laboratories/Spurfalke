import XCTest
@testable import SpurfalkeKit

final class CarPriceArchiveTests: XCTestCase {
    private let server = CarPaperServer("https://example.invalid/archive")!
    private let filter = "tag:Tankbeleg"
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return c
    }
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 4, day: 3, hour: 17))!
    }

    private func ago(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: now)! }
    private func source(_ number: Int64) -> CarPaperRef { .init(server: server.id, document: number) }

    private func row(_ number: Int64, _ kind: CarPriceKind, _ volume: Double?, _ total: Double?,
                     days: Int = 0, tags: [Int] = []) -> CarPriceItem {
        let value = CarPriceValue(kind: kind, date: ago(days), litres: volume, amount: total)
        return CarPriceItem(id: number, tags: tags, scan: value)
    }

    private func archive(_ items: [CarPriceItem]) -> CarPriceArchive {
        .init(server: server.id, searchID: CarPriceArchive.key(filter), stamp: now, items: items)
    }

    private func ledger(_ selection: FuelSelection, _ snapshot: CarPriceArchive?, _ journal: Journal = Journal()) -> CarPriceLedger {
        CarPriceLedger(journal, archive: snapshot, selection: selection, now: now, calendar: calendar)
    }

    private func reader(_ fetch: @escaping (URL) async throws -> Data) -> CarPaperReader {
        var tags = CarPaperTags()
        XCTAssertTrue(tags.assign(.init(id: 8, name: "Rot"), server: server.id, profile: "B"))
        return CarPaperReader(server: server, assignments: tags, profile: "", fetch: fetch)
    }

    func testAndroidGradeExampleWithHeatingAndManualRefinement() throws {
        var snapshot = archive([
            row(1, .regular, 10, 10), row(2, .premium, 20, 40), row(3, .petrol95, 50, 65),
            row(4, .heating, 50, 55), row(5, .check, nil, nil)
        ])
        var journal = Journal()
        XCTAssertTrue(journal.recordReceipt(CarReceiptDraft(kind: .heating, date: now, litres: "2000", unit: "1,20"),
                                            selection: .premium, now: now))
        let initial = ledger(.premium, snapshot, journal)
        XCTAssertEqual(initial.stats.all.perLitre, 2)
        XCTAssertEqual(initial.heating.all.count, 2)
        XCTAssertEqual(initial.heating.all.amount, 2455)
        XCTAssertTrue(snapshot.review(5, value: row(5, .diesel, 10, 19).scan, now: now))
        XCTAssertEqual(snapshot.refine(.premium), 1)
        XCTAssertEqual(try XCTUnwrap(ledger(.premium, snapshot).stats.all.perLitre), 59.0 / 30, accuracy: 1e-10)
        XCTAssertEqual(try XCTUnwrap(ledger(.diesel, snapshot).stats.all.perLitre), 69.0 / 40, accuracy: 1e-10)
        XCTAssertEqual(ledger(.petrol95, snapshot).stats.all.perLitre, 1.3)
        XCTAssertTrue(snapshot.review(3, value: row(3, .excluded, nil, nil).scan, now: now))
        XCTAssertNil(ledger(.petrol95, snapshot).stats.all.perLitre)
        XCTAssertTrue(snapshot.review(3, value: nil, now: now))
        XCTAssertEqual(ledger(.petrol95, snapshot).stats.all.perLitre, 1.3)
        XCTAssertTrue(journal.fills.isEmpty)
    }

    func testTaggedAndUntaggedPricesDoNotBookOrChangeRange() throws {
        var journal = Journal()
        var fill = try XCTUnwrap(Fill(date: ago(40), odometer: 12000, litres: 10, cost: 20, full: true))
        fill.source = source(10)
        fill.grade = .diesel
        XCTAssertTrue(journal.append(fill))
        let before = journal
        let snapshot = archive([row(10, .premium, 1, 3, days: 40), row(11, .regular, 30, 48, days: 40),
                                row(12, .petrol95, 5, 10), row(22, .regular, 30, 48, days: 40)])
        let prices = ledger(.diesel, snapshot, journal)
        let costs = CarCosts(CostInputs(values: [.rate: "5"]), journal: journal, odometer: 12000,
                             selection: .diesel, now: now, prices: prices)
        XCTAssertEqual(costs.price, 1.7)
        XCTAssertEqual(try XCTUnwrap(costs.fuel), 0.085, accuracy: 0.00001)
        XCTAssertEqual(prices.stats.all.count, 2)
        XCTAssertEqual(prices.stats.month.count, 0)
        XCTAssertEqual(prices.added, 1)
        XCTAssertEqual(prices.records.filter { $0.status == .duplicate }.count, 1)
        XCTAssertEqual(prices.records.first(where: { $0.id == 10 })?.value.amount, 20)
        XCTAssertEqual(ledger(.petrol, snapshot, journal).stats.all.perLitre, 2)
        XCTAssertEqual(ledger(.all, snapshot, journal).stats.all.count, 1)
        XCTAssertEqual(journal, before)
        XCTAssertEqual(journal.paperIDs, [source(10)])
        let tank = CarTank(book: journal, live: nil, capacity: 50, rate: costs.rate, odometer: 12100,
                           manualPercent: nil, distance: nil, manualDate: nil, sensor: nil)
        XCTAssertEqual(tank.range, 900)
    }

    func testOnlyBookedLitresDetermineConsumption() throws {
        var journal = Journal()
        for (day, km) in [(45, 10000.0), (12, 10800.0)] {
            var fill = try XCTUnwrap(Fill(date: ago(day), odometer: km, litres: 40, cost: 74, full: true))
            fill.grade = .petrol95
            XCTAssertTrue(journal.append(fill))
        }
        let history = archive([row(10, .petrol95, 55, 99, days: 20), row(11, .petrol98, 40, 88, days: 18)])
        let stats = ledger(.petrol95, history, journal).stats
        XCTAssertEqual(stats.rate, 5)
        XCTAssertEqual(stats.litres, 40)
        XCTAssertEqual(stats.kilometres, 800)
        XCTAssertEqual(stats.all.litres, 135)
        XCTAssertEqual(stats.all.amount, 247)
        XCTAssertEqual(stats.month.count, 2)
        XCTAssertEqual(ledger(.petrol, history, journal).stats.all.count, 4)
    }

    func testRollingWindowsAndFutureRowsAcrossClockChange() {
        let history = archive([row(1, .regular, 10, 16, days: 29), row(2, .regular, 10, 16, days: 30),
                               row(3, .regular, 10, 16, days: 364), row(4, .regular, 10, 16, days: 365),
                               row(5, .regular, 10, 16, days: -1)])
        let prices = ledger(.diesel, history)
        XCTAssertEqual(prices.stats.all.count, 4)
        XCTAssertEqual(prices.stats.month.count, 1)
        XCTAssertEqual(prices.stats.year.count, 3)
        XCTAssertEqual(prices.records.first?.status, .check)
    }

    func testFingerprintsRespectDaysAndManualBookings() throws {
        var journal = Journal()
        for _ in 1...2 {
            var fill = try XCTUnwrap(Fill(date: ago(1), odometer: 0, litres: 10, cost: 15, full: false))
            fill.grade = .diesel
            XCTAssertTrue(journal.append(fill))
        }
        let snapshot = archive([row(1, .regular, 10.001, 15.001, days: 1), row(2, .regular, 10, 15),
                                row(2, .regular, 20, 31), row(3, .regular, 10, 15.001)])
        let prices = ledger(.regular, snapshot, journal)
        XCTAssertEqual(prices.stats.all.count, 3)
        XCTAssertEqual(prices.stats.all.litres, 30)
        XCTAssertEqual(prices.records.count, 3)
        XCTAssertEqual(prices.records.filter { $0.status == .duplicate }.count, 2)
    }

    func testHeatingDeduplicationAndSourceTakePriority() throws {
        var journal = Journal()
        var oil = CarReceiptDraft(kind: .heating, date: now, litres: "2000", unit: "1,20")
        oil.source = source(4)
        XCTAssertTrue(journal.recordReceipt(oil, selection: .diesel, now: now, calendar: calendar))
        let snapshot = archive([row(4, .regular, 40, 75), row(5, .heating, 2000, 2400),
                                row(6, .heating, 50, 55), row(7, .heating, 50, 55)])
        let prices = ledger(.diesel, snapshot, journal)
        XCTAssertNil(prices.stats.all.perLitre)
        XCTAssertEqual(prices.heating.all.amount, 2455)
        XCTAssertEqual(prices.heating.archiveIDs, [6])
        XCTAssertEqual(prices.records.first { $0.id == 4 }?.status, .heatingBooked)
        XCTAssertEqual(journal.heating?.count, 1)
        XCTAssertTrue(journal.fills.isEmpty)
    }

    func testPriceEditsRequireValidKindDateRangeAndQuantity() {
        var snapshot = archive([row(1, .check, nil, nil)])
        for candidate in [row(1, .check, 10, 15), row(1, .regular, 0, 15), row(1, .regular, 10, 4.99),
                          row(1, .regular, 301, 320), row(1, .heating, 50001, 60000),
                          row(1, .petrol, 10, 40.01), row(1, .regular, 10, 10, days: -1)] {
            XCTAssertFalse(snapshot.review(1, value: candidate.scan, now: now))
        }
        XCTAssertFalse(snapshot.review(2, value: nil, now: now))
        XCTAssertTrue(snapshot.review(1, value: row(1, .heating, 50000, 25000).scan, now: now))
        XCTAssertTrue(snapshot.review(1, value: row(1, .premium, 300, 1200).scan, now: now))
        XCTAssertEqual(snapshot.items.first?.value.kind, .premium)
        XCTAssertTrue(snapshot.review(1, value: nil, now: now))
        XCTAssertEqual(snapshot.items.first?.value.kind, .check)
    }

    func testFamilyRefinementProtectsDetectedAndBookedGrades() {
        var snapshot = archive([row(1, .regular, 10, 15), row(2, .check, nil, nil), row(3, .check, nil, nil)])
        for id: Int64 in [1, 2, 3] {
            XCTAssertTrue(snapshot.review(id, value: row(id, .diesel, 10, 16).scan, now: now))
        }
        XCTAssertEqual(snapshot.refine(.heating), 0)
        XCTAssertEqual(snapshot.refine(.premium, excluding: [source(3)]), 1)
        XCTAssertEqual(snapshot.items.map { $0.value.kind }, [.regular, .premium, .diesel])
    }

    func testThreeSearchesReuseOnlySameScopeEditsAndNeverStoreText() async throws {
        let payload = Data(#"""
        {"results":[{"id":11,"title":"Testvermerk","tags":[],"created":"2026-03-20","content":"Diesel 10,00 l x 1,500"},
        {"id":12,"tags":[8],"created":"2026-03-18","content":"Diesel 10,00 l x 2,000"},
        {"id":13,"created":"2026-03-18","content":"Diesel 10,00 l x 2,000"},
        {"id":14,"tags":[],"created":"2026-03-18","content":"Diesel 10,00 l x 2,000"}],"next":null}
        """#.utf8)
        var calls = [URL]()
        let client = reader { url in calls.append(url); return payload }
        var previous = archive([row(11, .check, nil, nil)])
        XCTAssertTrue(previous.review(11, value: row(11, .premium, 10, 18).scan, now: now))
        let result = try await client.prices(filter: filter, previous: previous, foreign: [source(14)], now: now)
        let expected = CarPriceStep.Stage.allCases.compactMap { server.history(query: $0.query(filter), page: 1) }
        XCTAssertEqual(calls, expected)
        XCTAssertEqual(result.items.map(\.id), [11])
        XCTAssertEqual(result.items.first?.value.amount, 18)
        let text = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
        for word in ["Testvermerk", "content", "title", "example.invalid", filter, "1,500"] {
            XCTAssertFalse(text.contains(word))
        }
        let other = try await client.prices(filter: "tag:Anderer", previous: previous, foreign: [source(14)], now: now)
        XCTAssertNil(other.items.first?.correction)
        XCTAssertEqual(other.items.first?.value.amount, 15)
        XCTAssertFalse(result.matches(server: "B", filter: filter))
    }

    func testStationHeaderKeptButUnrelatedProductHitSkipped() async throws {
        let client = reader { url in
            if url == self.server.history(query: self.filter, page: 1) { return Data(#"{"results":[]}"#.utf8) }
            return Data(#"""
            {"results":[{"id":1,"tags":[],"content":"Diesel Motoröl"},{"id":2,"tags":[],"content":"Tankstelle\nKundenbeleg"},
            {"id":3,"tags":[],"content":"Heizöl extra leicht"}]}
            """#.utf8)
        }
        let snapshot = try await client.prices(filter: filter, previous: nil, foreign: [], now: now)
        XCTAssertEqual(Set(snapshot.items.map(\.id)), [2, 3])
        XCTAssertTrue(snapshot.items.allSatisfy { $0.value.group == .check })
    }

    func testChangingProfileAssignmentsHidesForeignEntries() {
        let snapshot = archive([row(1, .regular, 10, 15, tags: [8, 7]), row(2, .regular, 11, 16),
                                row(3, .regular, 12, 17, tags: [7])])
        var map = CarPaperTags()
        XCTAssertTrue(map.assign(.init(id: 8, name: "Rot"), server: server.id, profile: "B"))
        let result = snapshot.visible(to: "", using: map, excluding: [source(2)])
        XCTAssertEqual(result.items.map(\.id), [3])
        XCTAssertEqual(snapshot.items.count, 3)
    }

    func testPageOrderBoundAndRepeatedPagesAreRejected() async {
        XCTAssertNil(server.history(query: filter, page: 501))
        XCTAssertNil(server.history(query: "", page: 1))
        XCTAssertNotNil(server.history(query: filter, page: 500))
        var count = 0
        let client = reader { url in
            count += 1
            XCTAssertEqual(url, self.server.history(query: self.filter, page: count))
            return Data(#"{"results":[{"id":4,"tags":[]}],"next":"https://other.invalid/documents/"}"#.utf8)
        }
        do { _ = try await client.prices(filter: filter, previous: nil, foreign: [], now: now); XCTFail() }
        catch { XCTAssertEqual((error as? CarPriceStep.Failure)?.step, CarPriceStep(stage: .receipts, page: 2)) }
        XCTAssertEqual(count, 2)
    }

    func testErrorReportIsScopedAndDoesNotEchoQuery() async {
        let client = reader { _ in throw CarPaperError.authentication }
        do { _ = try await client.prices(filter: "private", previous: nil, foreign: [], now: now); XCTFail() }
        catch {
            let failure = error as? CarPriceStep.Failure
            XCTAssertEqual(failure?.cause, .authentication)
            XCTAssertTrue(failure?.hint.contains("Tankbelegfilter · Seite 1") == true)
            XCTAssertFalse(failure?.hint.contains("private") == true)
        }
        XCTAssertTrue(CarPriceStep.retry(URLError(.timedOut)))
        XCTAssertTrue(CarPriceStep.retry(CarPaperError.temporary))
        XCTAssertFalse(CarPriceStep.retry(URLError(.serverCertificateUntrusted)))
        XCTAssertFalse(CarPriceStep.retry(CarPaperError.authentication))
        XCTAssertFalse(CarPriceStep.retry(CarPaperError.response))
    }

    func testInterruptedRefreshAndInvalidWritePreserveSnapshot() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CarPriceStore(journal: dir.appendingPathComponent("CAR-A.json"))
        let other = CarPriceStore(journal: dir.appendingPathComponent("CAR-B.json"))
        let previous = archive([row(3, .regular, 10, 15)])
        XCTAssertNil(try store.load())
        try store.save(previous)
        XCTAssertNil(try other.load())
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("CAR-A.json").path))
        let client = reader { url in
            if url == self.server.history(query: self.filter, page: 2) { throw CarPaperError.authentication }
            return Data(#"{"results":[{"id":2,"tags":[]}],"next":"more"}"#.utf8)
        }
        do {
            let updated = try await client.prices(filter: filter, previous: previous, foreign: [], now: now)
            try store.save(updated)
            XCTFail()
        } catch { XCTAssertEqual((error as? CarPriceStep.Failure)?.step.page, 2) }
        XCTAssertThrowsError(try store.save(archive(previous.items + previous.items)))
        XCTAssertEqual(try store.load(), previous)
        try store.clear()
        XCTAssertNil(try store.load())
    }

    func testCancellationNeverAdvancesToNextPage() async {
        let client = reader { _ in throw CancellationError() }
        do { _ = try await client.prices(filter: filter, previous: nil, foreign: [], now: now); XCTFail() }
        catch { XCTAssertTrue(error is CancellationError) }
    }
}
