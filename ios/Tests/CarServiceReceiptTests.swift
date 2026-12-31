import XCTest
@testable import SpurfalkeKit

final class CarServiceReceiptTests: XCTestCase {
    private let server = CarPaperServer("https://example.invalid/archiv/")!
    private var ref: CarPaperRef { .init(server: server.id, document: 123) }
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return c
    }
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 10))! }
    private var map: CarPaperTags {
        var tags = CarPaperTags()
        XCTAssertTrue(tags.assign(.init(id: 42, name: "Testauto"), server: server.id, profile: "1"))
        XCTAssertTrue(tags.assign(.init(id: 55, name: "Rot"), server: server.id, profile: "2"))
        return tags
    }
    private func draft(_ amount: String = "12,50", tags: [Int] = [42]) -> CarServiceDraft {
        CarServiceDraft(source: ref, profile: "1", tag: 42, tags: tags, title: "Testvermerk",
                        day: now, euros: amount)
    }
    private func reader(_ fetch: @escaping (URL) async throws -> Data) -> CarPaperReader {
        CarPaperReader(server: server, assignments: map, profile: "1", fetch: fetch)
    }

    func testDrive99ServiceReceiptUniquenessAndVehicleScope() throws {
        var journal = Journal()
        XCTAssertFalse(journal.recordService(draft(), profile: "2", assignments: map, foreign: [], now: now))
        XCTAssertTrue(journal.recordService(draft(), profile: "1", assignments: map, foreign: [], now: now))
        XCTAssertFalse(journal.recordService(draft(), profile: "1", assignments: map, foreign: [], now: now))
        var fuel = CarReceiptDraft(kind: .fuel(.diesel), date: now, litres: "20", unit: "2")
        fuel.source = ref
        XCTAssertFalse(journal.recordReceipt(fuel, selection: .all, now: now))
        fuel.kind = .heating
        XCTAssertFalse(journal.recordReceipt(fuel, selection: .all, now: now))
        XCTAssertEqual(journal.expenses?.first?.cents, 1250)
        XCTAssertEqual(journal.expenses?.first?.kind, "Wartung")
        XCTAssertEqual(journal.paperIDs, [ref])
        XCTAssertTrue(journal.fills.isEmpty)
        journal.expenses?.removeAll()
        XCTAssertTrue(journal.paperIDs.isEmpty)
        XCTAssertTrue(journal.recordReceipt(fuel, selection: .all, now: now))
        XCTAssertFalse(journal.recordService(draft(), profile: "1", assignments: map, foreign: [], now: now))
    }

    func testChangedAssignmentForeignBookingsAndMixedTagsBlockSave() {
        var journal = Journal(), changed = map
        XCTAssertTrue(changed.assign(.init(id: 77, name: "Neu"), server: server.id, profile: "1"))
        XCTAssertFalse(changed.assign(.init(id: 88, name: " Wartung "), server: server.id, profile: "1"))
        XCTAssertFalse(journal.recordService(draft(), profile: "1", assignments: map, foreign: [ref], now: now))
        XCTAssertFalse(journal.recordService(draft(tags: [42, 77]), profile: "1", assignments: changed, foreign: [], now: now))
        for tags in [[], [55], [42, 55], [41]] {
            XCTAssertFalse(journal.recordService(draft(tags: tags), profile: "1", assignments: map, foreign: [], now: now))
        }
        XCTAssertNil(journal.expenses)
    }

    func testCentConversionNeverRoundsAndUsesGarageLimits() {
        for (text, cents) in [("0,01", 1), ("1", 100), ("12.5", 1250), ("12,5000", 1250),
                              (" 0.1 ", 10), ("10000000", 1_000_000_000)] {
            XCTAssertEqual(draft(text).expense(now: now, calendar: calendar)?.cents, cents, text)
        }
        for text in ["", "0", "0,00", "-3", "12,501", "1.235", "1.200,50", "1e2", "10 €", "10000000.01"] {
            XCTAssertNil(draft(text).expense(now: now, calendar: calendar), text)
        }
    }

    func testInvoiceDateAtStartOfLocalDayAndAnnualTotals() throws {
        var journal = Journal(), invoice = draft("145,25")
        invoice.day = nil
        XCTAssertNil(invoice.expense(now: now, calendar: calendar))
        invoice.day = now.addingTimeInterval(86400)
        XCTAssertNil(invoice.expense(now: now, calendar: calendar))
        let january = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 16)))
        invoice.day = january
        invoice.note = "  Filterwechsel  "
        XCTAssertTrue(journal.recordService(invoice, profile: "1", assignments: map, foreign: [], now: now, calendar: calendar))
        let expense = try XCTUnwrap(journal.expenses?.first)
        XCTAssertEqual(expense.day, calendar.startOfDay(for: january))
        XCTAssertEqual(expense.note, "Filterwechsel")
        let year = CarYear(2026, journal: journal, timeZone: calendar.timeZone)
        XCTAssertEqual(year.months[0].otherCents, 14525)
        XCTAssertEqual(year.fuel, 0)
        XCTAssertEqual(CarYear(2025, journal: journal, timeZone: calendar.timeZone).other, 0)
    }

    func testMaintenanceIsRemovedFromCachedFuelAndHeatingPrices() {
        let value = CarPriceValue(kind: .regular, date: now, litres: 40, amount: 80)
        let item = CarPriceItem(id: 123, tags: [42], scan: value)
        var archive = CarPriceArchive(server: server.id, searchID: "test", stamp: now, items: [item])
        var journal = Journal()
        XCTAssertEqual(CarPriceLedger(journal, archive: archive, selection: .diesel, now: now).stats.all.count, 1)
        XCTAssertTrue(journal.recordService(draft(), profile: "1", assignments: map, foreign: [], now: now))
        let prices = CarPriceLedger(journal, archive: archive, selection: .diesel, now: now)
        XCTAssertTrue(prices.records.isEmpty)
        XCTAssertNil(prices.stats.all.perLitre)
        archive.items[0].correction = CarPriceValue(kind: .heating, date: now, litres: 500, amount: 600)
        XCTAssertTrue(CarHeatingStats(journal, archive: archive, now: now).archiveIDs.isEmpty)
        journal.expenses?.removeAll()
        XCTAssertEqual(CarHeatingStats(journal, archive: archive, now: now).all.amount, 600)
    }

    func testNoTitleOrServerAddressPersistedAndOtherVehiclesSeeReference() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let profile = UUID().uuidString
        let file = dir.appendingPathComponent("CAR-" + profile + ".json")
        var journal = Journal()
        XCTAssertTrue(journal.recordService(draft(), profile: "1", assignments: map, foreign: [], now: now))
        try journal.write(to: file)
        let data = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        XCTAssertFalse(data.contains("Testvermerk"))
        XCTAssertFalse(data.contains("example.invalid"))
        XCTAssertEqual(try Journal.read(from: file).serviceIDs, [ref])
        XCTAssertEqual(try CarPaperIndex.otherIDs(directory: dir, profile: "", registered: profile), [ref])
        XCTAssertTrue(try CarPaperIndex.otherIDs(directory: dir, profile: profile, registered: profile).isEmpty)
    }

    func testLegacyExpenseDecodesWithoutSource() throws {
        let input = Data(#"{"id":"D6297BD6-005E-4AB1-B0A2-0C08BEF1B448","kind":"Service","day":500,"cents":5500,"note":"Filter"}"#.utf8)
        let old = try JSONDecoder().decode(CarExpense.self, from: input)
        XCTAssertNil(old.source)
        XCTAssertEqual(old.cents, 5500)
    }

    func testReadOnlyCheckRequestsOnlyOneIdentifier() async throws {
        let client = reader { url in
            let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(query, ["query": "tag:Tankbeleg", "page_size": "1", "fields": "id", "page": "1"])
            return Data(#"{"count":31,"results":[{"id":123}]}"#.utf8)
        }
        let count = try await client.check(filter: "tag:Tankbeleg")
        XCTAssertEqual(count, 31)
        XCTAssertNil(server.check(filter: "  "))
        for input in ["{}", #"{"count":-1}"#, #"{"count":"bad"}"#] {
            do {
                _ = try await reader { _ in Data(input.utf8) }.check(filter: "tag:Tankbeleg")
                XCTFail(input)
            } catch { XCTAssertEqual(error as? CarPaperError, .response) }
        }
    }

    func testCombinedInboxUsesTwoTaggedFiltersAndHidesNewBookings() async throws {
        var calls = [URL]()
        let client = reader { url in
            calls.append(url)
            return Data(#"{"results":[{"id":123,"tags":[42]},{"id":124,"tags":[55]},{"id":125,"tags":[42,55]},{"id":126,"tags":[42]}]}"#.utf8)
        }
        let prior = CarPaperRef(server: server.id, document: 126)
        let inbox = try await client.inbox(filter: "tag:Tanken", maintenance: true, booked: [prior])
        XCTAssertEqual(calls, ["tag:Tanken", "tag:Wartung"].compactMap { server.receipts(tag: 42, filter: $0, page: 1) })
        for mode in [true, false] {
            XCTAssertEqual(inbox.open(mode, server: server.id, booked: []).map(\.id), [123])
            XCTAssertTrue(inbox.open(mode, server: server.id, booked: [ref]).isEmpty)
        }
        calls.removeAll()
        let single = try await client.inbox(filter: "tag:Tanken", maintenance: false, booked: [])
        XCTAssertNil(single.maintenance)
        XCTAssertEqual(calls.count, 1)
    }

    func testSecondListFailureDoesNotReturnPartialSync() async {
        let client = reader { url in
            if url == self.server.receipts(tag: 42, filter: "tag:Wartung", page: 1) { throw CarPaperError.authentication }
            return Data(#"{"results":[{"id":123,"tags":[42]}]}"#.utf8)
        }
        do { _ = try await client.inbox(filter: "tag:Tanken", maintenance: true, booked: []); XCTFail() }
        catch { XCTAssertEqual(error as? CarPaperError, .authentication) }
    }

    func testReviewRechecksCurrentDocumentAndRequiresAnAmount() async throws {
        let client = reader { url in
            XCTAssertEqual(url, self.server.service(123))
            return Data(#"{"id":123,"title":"Wartung","created":"2026-03-29","tags":[42]}"#.utf8)
        }
        let invoice = try await client.service(123, booked: [], now: now, zone: calendar.timeZone)
        XCTAssertEqual(invoice.profile, "1")
        XCTAssertEqual(invoice.tag, 42)
        XCTAssertEqual(invoice.source, ref)
        XCTAssertEqual(invoice.euros, "")
        XCTAssertNotNil(invoice.day)
        XCTAssertNil(invoice.expense(now: now, calendar: calendar))
        for data in [#"{"id":123,"tags":[42,55]}"#, #"{"id":124,"tags":[42]}"#, #"{"id":123}"#] {
            let other = reader { _ in Data(data.utf8) }
            do { _ = try await other.service(123, booked: [], now: now); XCTFail(data) }
            catch { XCTAssertEqual(error as? CarPaperError, .changed) }
        }
        let blocked = reader { _ in XCTFail("No request expected"); return Data() }
        do { _ = try await blocked.service(123, booked: [ref], now: now); XCTFail() }
        catch { XCTAssertEqual(error as? CarPaperError, .changed) }
    }
}
