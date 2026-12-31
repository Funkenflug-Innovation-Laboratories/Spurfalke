import XCTest
@testable import SpurfalkeKit

final class CarPaperlessTests: XCTestCase {
    private let server = CarPaperServer("https://example.invalid/archiv/")!
    private var vienna: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return calendar
    }
    private var now: Date {
        vienna.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 8))!
    }
    private var tagged: CarPaperTags {
        var map = CarPaperTags()
        XCTAssertTrue(map.assign(.init(id: 7, name: "Blau"), server: server.id, profile: ""))
        XCTAssertTrue(map.assign(.init(id: 9, name: "Rot"), server: server.id, profile: "B"))
        return map
    }
    private func document(_ raw: String, id: Int64 = 10, date: String = "2026-03-28") -> CarPaperDocument {
        CarPaperDocument(id: id, title: "Tankbeleg", created: date, tags: [7], content: raw)
    }
    private func source(_ id: Int64) -> CarPaperRef { .init(server: server.id, document: id) }

    func testHTTPSAndPrefixRequiredForEveryRequest() throws {
        for text in ["", "http://example.invalid", "https:///api", "ftp://example.invalid",
                     "https://name@example.invalid", "https://example.invalid/a#b", "https://example.invalid?q",
                     "https://example.invalid/a/../b", "https://example.invalid/./b", "https://example.invalid/%2f",
                     "https://example.invalid:65536", "https://example.invalid:0", "https://exam ple.invalid",
                     "https://example.invalid/" + String(repeating: "a", count: 2048)] {
            XCTAssertNil(CarPaperServer(text), text)
        }
        let equivalent = try XCTUnwrap(CarPaperServer("  HTTPS://EXAMPLE.INVALID:443/archiv///  "))
        XCTAssertEqual(equivalent.id, server.id)
        XCTAssertNotEqual(server.id, CarPaperServer("https://example.invalid")?.id)
        XCTAssertNotEqual(server.id, CarPaperServer("https://example.invalid:8000/archiv")?.id)
        XCTAssertEqual(equivalent.document(22)?.absoluteString, "https://example.invalid/archiv/api/documents/22/")
        XCTAssertNil(server.document(0))
    }

    func testFilterIsOneParameterAndPagesBounded() throws {
        let term = "tag:Tankbeleg & Preis + Öl"
        let url = try XCTUnwrap(server.receipts(tag: 7, filter: "  " + term + "  ", page: 10))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(query, ["query": term, "tags__id__all": "7", "fields": "id,title,tags,created",
                               "page": "10", "page_size": "20", "ordering": "-added"])
        XCTAssertTrue(url.absoluteString.contains("%2B"))
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.path, "/archiv/api/documents/")
        XCTAssertNil(server.receipts(tag: 0, filter: term, page: 1))
        XCTAssertNil(server.receipts(tag: 7, filter: " \t ", page: 1))
        XCTAssertNil(server.receipts(tag: 7, filter: term, page: 11))
        XCTAssertNil(server.receipts(tag: 7, filter: String(repeating: "ü", count: 257), page: 1))
        XCTAssertNotNil(server.tags(page: 20))
        XCTAssertNil(server.tags(page: 21))
        XCTAssertNil(server.tags(page: 0))
    }

    func testVehicleTagsCannotOverlapOnOneServer() throws {
        var map = tagged
        for label in ["  ", " TANKBELEG ", "Fahrzeuge"] {
            XCTAssertFalse(map.assign(.init(id: 8, name: label), server: server.id, profile: ""))
        }
        XCTAssertFalse(map.assign(.init(id: 9, name: "Alias"), server: server.id, profile: ""))
        XCTAssertTrue(map.assign(.init(id: 9, name: "Anderer Server"), server: "other", profile: ""))
        XCTAssertTrue(map.accepts([2, 7], server: server.id, profile: ""))
        for tags: [Int]? in [nil, [], [9], [7, 9], [2]] {
            XCTAssertFalse(map.accepts(tags, server: server.id, profile: ""))
        }
        let data = try JSONEncoder().encode(map)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("example.invalid"))
        var loaded = try JSONDecoder().decode(CarPaperTags.self, from: data)
        XCTAssertEqual(map, loaded)
        loaded.remove(server: server.id, profile: "B")
        XCTAssertNil(loaded.selected(server: server.id, profile: "B"))
        XCTAssertTrue(loaded.assign(.init(id: 9, name: "Rot"), server: server.id, profile: ""))
    }

    func testPagedTagsNeverFollowSuppliedNextURL() async throws {
        var pages = 0
        let reader = CarPaperReader(server: server, assignments: tagged, profile: "") { url in
            pages += 1
            XCTAssertEqual(url, self.server.tags(page: pages))
            return Data(#"{"results":[{"id":7,"name":"Blau"},{"id":9,"name":"Rot"},{"id":11,"name":"Tankbeleg"}],"next":"https://other.invalid/api/"}"#.utf8)
        }
        let tags = try await reader.tags()
        XCTAssertEqual(tags.map(\.id), [7])
        XCTAssertEqual(pages, 20)
    }

    func testListFiltersForeignMissingBookedAndRepeatedDocuments() async throws {
        var pages = 0
        let reader = CarPaperReader(server: server, assignments: tagged, profile: "") { url in
            pages += 1
            XCTAssertEqual(url, self.server.receipts(tag: 7, filter: "tag:Tankbeleg", page: pages))
            return Data(#"""
            {"results":[{"id":1,"tags":[7]},{"id":2,"tags":[7,9]},{"id":3},{"id":4,"tags":[9]},
            {"id":5,"tags":[7,11],"content":"no storage"},{"id":0,"tags":[7]}],"next":"https://other.invalid/"}
            """#.utf8)
        }
        let rows = try await reader.receipts(filter: "tag:Tankbeleg", booked: [source(1)])
        XCTAssertEqual(pages, 10)
        XCTAssertEqual(rows.map(\.id), [5])
        XCTAssertNil(rows.first?.content)
    }

    func testNoRequestWithoutVehicleOrForBookedID() async {
        let reader = CarPaperReader(server: server, assignments: CarPaperTags(), profile: "") { _ in
            XCTFail("No vehicle tag"); return Data()
        }
        do { _ = try await reader.receipts(filter: "tag:Tankbeleg", booked: []); XCTFail() }
        catch { XCTAssertEqual(error as? CarPaperError, .input) }
        let connected = CarPaperReader(server: server, assignments: tagged, profile: "", fetch: reader.fetch)
        do { _ = try await connected.review(id: 10, booked: [source(10)], now: now); XCTFail() }
        catch { XCTAssertEqual(error as? CarPaperError, .changed) }
    }

    func testDetailRechecksIDAndVehicleAfterSelection() async throws {
        for body in [#"{"id":11,"tags":[7]}"#, #"{"id":10,"tags":[7,9]}"#, #"{"id":10}"#] {
            let reader = CarPaperReader(server: server, assignments: tagged, profile: "") { _ in Data(body.utf8) }
            do { _ = try await reader.review(id: 10, booked: [], now: now); XCTFail(body) }
            catch { XCTAssertEqual(error as? CarPaperError, .changed) }
        }
        let reader = CarPaperReader(server: server, assignments: tagged, profile: "") { url in
            XCTAssertEqual(url, self.server.document(10))
            return Data(#"{"id":10,"tags":[7],"created":"2026-03-27","content":"Diesel B7\n30,00 L x 1,599\nGesamt 47,97"}"#.utf8)
        }
        let draft = try await reader.review(id: 10, booked: [], now: now)
        XCTAssertEqual(draft.kind, .fuel(.diesel))
        XCTAssertEqual(draft.source, source(10))
        XCTAssertEqual(Tank.number(draft.total), 47.97)
        XCTAssertFalse(draft.full)
    }

    func testCorruptOrOversizedListIsRejected() async {
        let entries = Array(repeating: #"{"id":1,"tags":[7]}"#, count: 21).joined(separator: ",")
        for (body, expected) in [(#"{"results":[\#(entries)]}"#, CarPaperError.limit), ("{}", .response)] {
            let reader = CarPaperReader(server: server, assignments: tagged, profile: "") { _ in Data(body.utf8) }
            do { _ = try await reader.receipts(filter: "tag:Tankbeleg", booked: []); XCTFail() }
            catch { XCTAssertEqual(error as? CarPaperError, expected) }
        }
    }

    func testOnlyValidPastDatesOrTodayInLocalCalendar() throws {
        for day in ["", "2026-02-29", "2026-04-00", "2026-03-30", "2026-13-24", "05.03.2026"] {
            XCTAssertNil(document("", date: day).date(now: now, zone: vienna.timeZone))
        }
        XCTAssertEqual(document("", date: "2026-03-29T00:00:00Z").date(now: now, zone: vienna.timeZone), now)
        let previous = try XCTUnwrap(document("").date(now: now, zone: vienna.timeZone))
        XCTAssertEqual(vienna.component(.hour, from: previous), 12)
        XCTAssertEqual(now.timeIntervalSince(previous), 19 * 3600)
    }

    func testProductCasesFromAndroidFuelArchive() {
        let cases: [(String, CarReceiptScan.Product)] = [
            ("Diesel + Super 95", .unknown), ("Super E10", .petrol), ("Benzin bleifrei", .petrol),
            ("Super Diesel", .grade(.diesel)), ("Tankbeleg", .unknown), ("Säule 1 SUPER 95", .grade(.petrol95)),
            ("SUPERplus 98", .grade(.petrol98)), ("Super 100", .grade(.petrol100)), ("Säule 2 DIESEL", .grade(.diesel)),
            ("Säule 2 DIESEL PLUS", .grade(.premium)), ("Diesel+", .grade(.premium)),
            ("Heizöl extra leicht", .heating), ("Super 95\nDiesel Plus", .unknown), ("Super 95\nSuper Plus 98", .unknown)
        ]
        for (text, result) in cases { XCTAssertEqual(CarReceiptScan.classify(text), result, text) }
    }

    func testOnlyConsistentFiguresAreProposed() throws {
        let good = CarReceiptScan(title: "Diesel B7", content: "30,00 L x 1,599\nGesamt 47,97\n1,599 EUR/L")
        XCTAssertEqual(good.figures, CarReceiptScan.Figures(litres: 30, unit: 1.599, total: 47.97))
        XCTAssertFalse(good.conflicting)
        let missing = CarReceiptScan(title: "Diesel", content: "44,00 l\nSumme 72,40")
        XCTAssertNil(missing.figures)
        XCTAssertFalse(missing.conflicting)
        for text in ["44,00 l\n1,50 EUR/L\nSumme 80,00", "44,00 l\n1,50 EUR/L\n2,10 EUR/L",
                     "30,00 l x 1,599\n15,00 l", "30,00 l x 1,599\nGesamt 47,97\nSumme 45,00"] {
            let scan = CarReceiptScan(title: "Diesel", content: text)
            XCTAssertTrue(scan.conflicting, text)
            XCTAssertNil(scan.figures, text)
        }
        let big = CarReceiptScan(title: "Diesel", content: String(repeating: "1", count: 131_073))
        XCTAssertNil(big.figures)
    }

    func testUnknownProductAndMissingPriceRequireManualCorrection() throws {
        var draft = try XCTUnwrap(document("30,00 L x 1,599").draft(server: server.id, now: now))
        var journal = Journal()
        XCTAssertFalse(journal.recordReceipt(draft, selection: .all, now: now))
        draft.kind = .fuel(.premium)
        draft.unit = ""
        XCTAssertFalse(journal.recordReceipt(draft, selection: .diesel, now: now))
        draft.unit = "1,599"
        XCTAssertTrue(journal.recordReceipt(draft, selection: .diesel, now: now))
        XCTAssertEqual(journal.fills.first?.grade, .premium)
        XCTAssertNil(journal.fills.first?.measuredKM)
    }

    func testReferencesSurviveReloadWithoutStoringRawText() throws {
        let raw = "Diesel B7\n30,00 L x 1,599\nGesamt 47,97\nTestvermerk"
        let fuel = try XCTUnwrap(document(raw).draft(server: server.id, now: now))
        let oil = try XCTUnwrap(document("Heizöl 2000,00 l x 1,200", id: 11).draft(server: server.id, now: now))
        var journal = Journal()
        XCTAssertTrue(journal.recordReceipt(fuel, selection: .all, now: now))
        XCTAssertTrue(journal.recordReceipt(oil, selection: .all, now: now))
        let data = try JSONEncoder().encode(journal)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Testvermerk"))
        var reopened = try JSONDecoder().decode(Journal.self, from: data)
        XCTAssertEqual(reopened.paperIDs, [source(10), source(11)])
        XCTAssertEqual(reopened.fills.count, 1)
        XCTAssertEqual(reopened.heating?.first?.amount, 2400)
        XCTAssertFalse(reopened.recordReceipt(fuel, selection: .all, confirmed: true, now: now))
        XCTAssertFalse(reopened.recordReceipt(oil, selection: .all, confirmed: true, now: now))
        reopened.undoLastFill()
        XCTAssertEqual(reopened.paperIDs, [source(11)])
    }

    func testOtherProfilesBlockDuplicatesAndUnreadableProfilesStopImport() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let other = UUID().uuidString, active = UUID().uuidString
        let list = [other, active, UUID().uuidString].joined(separator: ",")
        let oil = try XCTUnwrap(document("Heizöl 2000,00 l x 1,200", id: 11).draft(server: server.id, now: now))
        var journal = Journal()
        XCTAssertTrue(journal.recordReceipt(oil, selection: .all, now: now))
        let otherFile = dir.appendingPathComponent("CAR-" + other + ".json")
        try journal.write(to: otherFile)
        let ids = try CarPaperIndex.otherIDs(directory: dir, profile: active, registered: list)
        XCTAssertEqual(ids, [source(11)])
        XCTAssertTrue(try CarPaperIndex.otherIDs(directory: dir, profile: other, registered: list).isEmpty)
        try Data("{}".utf8).write(to: otherFile)
        XCTAssertThrowsError(try CarPaperIndex.otherIDs(directory: dir, profile: active, registered: list))
        XCTAssertThrowsError(try CarPaperIndex.otherIDs(directory: dir, profile: "", registered: "../"))
    }
}
