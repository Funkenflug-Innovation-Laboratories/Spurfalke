import Foundation
import XCTest
@testable import SpurfalkeKit

final class TripTests: XCTestCase {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    func fix(_ t: Double, _ metres: Double, _ speed: Double = 36, _ accuracy: Double = 5) -> Fix {
        Fix(time: base.addingTimeInterval(t), latitude: 0, longitude: metres / 111194.9266,
            kmh: speed, accuracy: accuracy)
    }

    @discardableResult
    func feed(_ r: inout TripRecorder, _ point: Fix) -> Trip? {
        r.record(point, now: point.time, vehicle: "Test")
    }

    func testAutoStartIncludesBufferAndStopsOnlyOnce() throws {
        var recorder = TripRecorder()
        for i in 0..<10 { feed(&recorder, fix(Double(i), Double(i * 10))) }
        XCTAssertNil(recorder.current)
        feed(&recorder, fix(10, 100))
        let trip = try XCTUnwrap(recorder.current)
        XCTAssertEqual(trip.start, base)
        XCTAssertEqual(trip.metres, 100, accuracy: 0.1)
        XCTAssertNil(feed(&recorder, fix(309, 110, 0)))
        let completed = try XCTUnwrap(feed(&recorder, fix(310, 120, 0)))
        XCTAssertEqual(completed.seconds, 310)
        XCTAssertEqual(completed.id, trip.id)
        XCTAssertEqual(completed.metres, trip.metres)
        XCTAssertNil(recorder.finish())
    }

    func testNoDriftOrInventedDistance() throws {
        var r = TripRecorder()
        feed(&r, fix(0, 0))
        feed(&r, fix(10, 100))
        feed(&r, fix(10, 105))
        feed(&r, fix(9, 110))
        feed(&r, fix(11, 130, 0))
        feed(&r, fix(12, 131))
        feed(&r, fix(13, 135, 80, 36))
        feed(&r, fix(14, 9000))
        feed(&r, fix(45, 9100))
        feed(&r, fix(46, 9110))
        XCTAssertEqual(try XCTUnwrap(r.finish()).metres, 110, accuracy: 0.1)
        XCTAssertFalse(r.detecting)
    }

    func testCandidateRestartsAfterGapJumpAndSlowFix() {
        var r = TripRecorder()
        for f in [fix(0, 0), fix(20, 200), fix(29, 290), fix(30, 5000),
                  fix(39, 5010), fix(40, 5011, 2), fix(41, 5012), fix(50, 5102)] {
            feed(&r, f)
            XCTAssertNil(r.current)
        }
        feed(&r, fix(51, 5112))
        XCTAssertEqual(r.current?.start, base.addingTimeInterval(41))
    }

    func testFreshnessAndAccuracy() {
        XCTAssertTrue(fix(-4.99, 0, 250, 35).usable(at: base))
        for f in [fix(1, 0), fix(-5, 0), fix(0, 0, 0, 0), fix(0, 0, 0, 36),
                  fix(0, 0, -1), fix(0, 0, 251), fix(0, .nan), fix(0, 30_000_000)] {
            XCTAssertFalse(f.usable(at: base))
        }
    }

    func testStopDiscardsCandidate() {
        var r = TripRecorder()
        feed(&r, fix(0, 0))
        XCTAssertNil(r.finish())
        feed(&r, fix(10, 100))
        XCTAssertNil(r.current)
    }
}

final class JournalTests: XCTestCase {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    func fill(_ km: Double, _ litres: Double, full: Bool = true) throws -> Fill {
        try XCTUnwrap(Fill(date: date, odometer: km, litres: litres, cost: nil, full: full))
    }
    func testFullToFullWithPartials() throws {
        var journal = Journal()
        XCTAssertTrue(journal.append(try fill(50, 5, full: false)))
        XCTAssertTrue(journal.append(try fill(100, 50)))
        XCTAssertTrue(journal.append(try fill(300, 10, full: false)))
        XCTAssertNil(journal.lastConsumption)
        XCTAssertTrue(journal.append(try fill(600, 20)))
        XCTAssertTrue(journal.append(try fill(650, 6, full: false)))
        XCTAssertEqual(journal.lastConsumption, 6)
        XCTAssertFalse(journal.append(try fill(649, 2)))
        XCTAssertEqual(journal.fills.count, 5)
        journal.undoLastFill()
        journal.undoLastFill()
        XCTAssertNil(journal.lastConsumption)
    }
    func testRejectInvalidNumbersAndZeroDistance() throws {
        for input in ["1e6", "-5", "nan", "inf", "1.2,3", "", "2,"] {
            XCTAssertNil(Tank.number(input))
        }
        XCTAssertEqual(Tank.number(" 12,5 "), 12.5)
        XCTAssertNil(Fill(date: date, odometer: 0, litres: 0, cost: nil, full: true))
        XCTAssertNil(Fill(date: date, odometer: -1, litres: 1, cost: nil, full: true))
        XCTAssertNil(Fill(date: date, odometer: 0, litres: 1, cost: .infinity, full: true))
        var journal = Journal()
        XCTAssertTrue(journal.append(try fill(100, 30)))
        XCTAssertTrue(journal.append(try fill(100, 30)))
        XCTAssertNil(journal.lastConsumption)
    }
    func testRoundTripContainsNoCoordinatesAndRejectsUnreadableFile() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        var journal = try Journal.read(from: path)
        journal.trips = [Trip(id: UUID(), start: date, end: date, metres: 100, vehicle: "Test")]
        XCTAssertTrue(journal.append(try fill(100, 12)))
        try journal.write(to: path)
        XCTAssertEqual(try Journal.read(from: path), journal)
        let raw = try String(contentsOf: path, encoding: .utf8)
        XCTAssertFalse(raw.contains("latitude") || raw.contains("longitude"))
        try Data("invalid".utf8).write(to: path)
        XCTAssertThrowsError(try Journal.read(from: path))
    }
}
