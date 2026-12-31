import Foundation
import XCTest
@testable import SpurfalkeKit

final class RecoveryTests: XCTestCase {
    let epoch = Date(timeIntervalSince1970: 1_700_000_000)
    var trip: Trip {
        Trip(id: UUID(), start: epoch, end: epoch.addingTimeInterval(10), metres: 100, vehicle: "Test")
    }

    func testReadOldJournalWithoutCheckpointFields() throws {
        let legacy = #"{"trips":[{"id":"FCACCD31-2E13-4461-8CDE-1C4E4C1CAE3F","start":10,"end":20,"metres":45,"vehicle":"Alt","business":true,"note":"Termin"}],"fills":[]}"#
        var journal = try JSONDecoder().decode(Journal.self, from: Data(legacy.utf8))
        XCTAssertFalse(journal.recoverInterruptedTrip())
        XCTAssertNil(journal.trips.first?.interrupted)
        XCTAssertEqual(journal.trips.first?.note, "Termin")
    }

    func testCheckpointIntervalNoCoordinatesAndNoActiveTripInExport() throws {
        var book = Journal()
        var live = trip
        book.checkpoint(live)
        XCTAssertEqual(book.exportTrips().count, 0)
        live.end = epoch.addingTimeInterval(39)
        live.metres = 390
        book.checkpoint(live)
        XCTAssertEqual(book.pendingTrip?.metres, 100)
        live.end = epoch.addingTimeInterval(40)
        live.metres = 400
        book.checkpoint(live)
        XCTAssertEqual(book.pendingTrip?.metres, 400)
        let raw = String(decoding: try JSONEncoder().encode(book), as: UTF8.self)
        for key in ["latitude", "longitude", "accuracy", "heading", "vin"] {
            XCTAssertFalse(raw.contains("\"\(key)\""))
        }
    }

    func testRecoveryIsIdempotentWithNoAddedTimeOrDistance() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let live = trip
        var book = Journal()
        book.checkpoint(live)
        try book.write(to: file)
        var restored = try Journal.read(from: file)
        XCTAssertTrue(restored.recoverInterruptedTrip())
        XCTAssertNil(restored.pendingTrip)
        let result = try XCTUnwrap(restored.trips.first)
        XCTAssertEqual(result.id, live.id)
        XCTAssertEqual(result.interrupted, true)
        XCTAssertEqual(result.metres, 100)
        XCTAssertEqual(result.end, live.end)
        XCTAssertTrue(String(decoding: restored.exportTrips().encoded(), as: UTF8.self).contains(";Unterbrochen"))
        try restored.write(to: file)
        var again = try Journal.read(from: file)
        XCTAssertFalse(again.recoverInterruptedTrip())
        XCTAssertEqual(again.trips, [result])
    }

    func testNormalStopReplacesDraftAndDeletedTripStaysDeleted() {
        var book = Journal()
        var live = trip
        book.checkpoint(live)
        live.end = epoch.addingTimeInterval(27)
        live.metres = 270
        book.finish(live)
        book.finish(live)
        XCTAssertNil(book.pendingTrip)
        XCTAssertEqual(book.trips, [live])
        book.trips.removeAll()
        XCTAssertFalse(book.recoverInterruptedTrip())
        XCTAssertTrue(book.trips.isEmpty)
    }

    func testRecoveryNeverReplacesExistingEdits() {
        var book = Journal()
        let live = trip
        book.checkpoint(live)
        var edited = live
        edited.note = "Geprüft"
        edited.business = true
        book.trips = [edited]
        XCTAssertTrue(book.recoverInterruptedTrip())
        XCTAssertEqual(book.trips, [edited])
        XCTAssertNil(book.pendingTrip)
    }
}
