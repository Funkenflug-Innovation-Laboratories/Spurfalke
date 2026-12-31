import Foundation
import XCTest
@testable import SpurfalkeKit

final class CarOdometerTests: XCTestCase {
    let a = UUID(), b = UUID()
    let date = Date(timeIntervalSince1970: 1_700_000_000)

    func testCalibrationAppliesOnlyChangesSinceTheReading() {
        let start = 123.456
        XCTAssertEqual(CarOdometer.text("12000", baseline: start, travelled: start), "12000")
        XCTAssertEqual(CarOdometer.text("12000", baseline: start, travelled: start + 0.12), "12000,1")
        XCTAssertEqual(CarOdometer.text("12000", baseline: start, travelled: start + 12.367), "12012,4")
        XCTAssertEqual(CarOdometer.text("12000", baseline: start, travelled: start - 8.5), "11991,5")
        XCTAssertEqual(CarOdometer.text("12345,6", baseline: start + 12, travelled: start + 15), "12348,6")
        XCTAssertEqual(CarOdometer.text("10", baseline: start, travelled: 0), "0,0")
    }

    func testMigrationMissingJournalAndUncalibratedProfileKeepInput() {
        XCTAssertEqual(CarOdometer.text("8435", baseline: -1, travelled: 275), "8435")
        XCTAssertEqual(CarOdometer.text("8435", baseline: 25, travelled: nil), "8435")
        for prior in ["","12,","1e3","Unbekannt"] {
            XCTAssertEqual(CarOdometer.text(prior, baseline: 0, travelled: 20), prior)
        }
    }

    func testAdapterAndFreshnessAndRevalidation() throws {
        var h = SensorHistory()
        h.add(12345.6, pid: 0xA6, time: date)
        func read(_ id: String, _ selected: UUID?, _ connected: UUID?, _ age: Double) -> CarOdometer.Reading? {
            .init(profile: id, selected: selected, connected: connected, history: h, now: date.addingTimeInterval(age))
        }
        let first = try XCTUnwrap(read("", a, a, 0))
        XCTAssertEqual(first.km, 12345.6)
        XCTAssertEqual(first, read("", a, a, 15))
        XCTAssertNil(read("", a, a, 15.01))
        XCTAssertNil(read("", a, a, -1))
        XCTAssertNil(read("", a, nil, 1))
        XCTAssertNil(read("", nil, nil, 1))
        XCTAssertNil(read("", b, a, 1))
        XCTAssertNotEqual(first, read("second", a, a, 1))
        XCTAssertNotEqual(first, read("", b, b, 1))
        h.add(12345.7, pid: 0xA6, time: date.addingTimeInterval(2))
        XCTAssertNotEqual(first, read("", a, a, 3))
    }

    func testInvalidReadingsAndMode01Decode() {
        for value in [0,-1,10_000_000,Double.infinity,Double.nan] {
            var h = SensorHistory()
            h.add(value, pid: 0xA6, time: date)
            XCTAssertNil(CarOdometer.Reading(profile:"",selected:a,connected:a,history:h,now:date))
        }
        var codec = OBDCodec()
        XCTAssertEqual(codec.decode("41 A6 00 01 E2 40",pid:0xA6),12345.6)
    }

    func testLockUsesOBDThenGPSAndAcceptsOnlyFreshFixes() {
        let f = Fix(time:date,latitude:47,longitude:15,kmh:10,accuracy:4)
        XCTAssertFalse(CarOdometer.locked(false, obd: 55, gps: f, now: date))
        XCTAssertFalse(CarOdometer.locked(true, obd: 0, gps: f, now: date))
        XCTAssertTrue(CarOdometer.locked(true, obd: 1, gps: nil, now: date))
        XCTAssertTrue(CarOdometer.locked(true, obd: nil, gps: f, now: date.addingTimeInterval(10)))
        XCTAssertFalse(CarOdometer.locked(true, obd: nil, gps: f, now: date.addingTimeInterval(10.01)))
        XCTAssertFalse(CarOdometer.locked(true, obd: nil, gps: f, now: date.addingTimeInterval(-1)))
    }
}
