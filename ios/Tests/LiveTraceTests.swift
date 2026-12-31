import Foundation
import XCTest
@testable import SpurfalkeKit

final class LiveTraceTests: XCTestCase {
    let epoch = Date(timeIntervalSince1970: 1_700_000_000)
    var trace = LiveTrace()

    func add(_ t: Double, _ x: Double, speed: Double = 36, course: Double? = nil) {
        let stamp = epoch.addingTimeInterval(t)
        let point = Fix(time: stamp, latitude: 0, longitude: x / 111194.9266,
                        kmh: speed, accuracy: 3)
        trace.update(point, course: course, now: stamp)
    }

    func testSplitAtGapsAndJumps() {
        add(0, 0)
        add(1, 10)
        add(7, 70)
        add(8, 80)
        add(9, 1800)
        add(10, 1810)
        XCTAssertEqual(trace.points.map(\.segment), [0, 0, 1, 1, 2, 2])
    }

    func testDirectionAcrossNorthAndAtStandstill() throws {
        add(0, 0, course: 359)
        add(1, 10, course: 1)
        XCTAssertEqual(try XCTUnwrap(trace.heading), 359.9, accuracy: 0.01)
        add(2, 12, speed: 0, course: 175)
        add(2, 13, course: 90)
        XCTAssertEqual(try XCTUnwrap(trace.heading), 359.9, accuracy: 0.01)
        XCTAssertEqual(trace.points.count, 2)
        add(10, 50)
        XCTAssertNil(trace.heading)
    }

    func testExpiryAndCap() {
        for t in 0...1240 { add(Double(t) / 2, Double(t) * 5) }
        XCTAssertEqual(trace.points.count, 1200)
        add(1600, 5000)
        XCTAssertEqual(trace.points.count, 1)
    }

    func testExpiryWithoutFurtherReadings() {
        add(0, 0)
        add(2, 20, course: 80)
        XCTAssertEqual(trace.nextExpiry, epoch.addingTimeInterval(900))
        trace.expire(at: epoch.addingTimeInterval(899.9))
        XCTAssertEqual(trace.points.count, 2)
        trace.expire(at: epoch.addingTimeInterval(900))
        XCTAssertEqual(trace.points.map(\.fix.time), [epoch.addingTimeInterval(2)])
        XCTAssertEqual(trace.nextExpiry, epoch.addingTimeInterval(902))
        trace.expire(at: epoch.addingTimeInterval(902))
        XCTAssertTrue(trace.points.isEmpty)
        XCTAssertNil(trace.latest)
        XCTAssertNil(trace.heading)
        XCTAssertNil(trace.nextExpiry)
        add(905, 1500)
        XCTAssertEqual(trace.points.count, 1)
        XCTAssertNil(trace.heading)
    }

    func testStationaryFixExpiresAfterLastLinePoint() {
        add(0, 0, course: 90)
        add(1, 0, speed: 0)
        trace.expire(at: epoch.addingTimeInterval(900))
        XCTAssertTrue(trace.points.isEmpty)
        XCTAssertEqual(trace.latest?.time, epoch.addingTimeInterval(1))
        XCTAssertEqual(trace.nextExpiry, epoch.addingTimeInterval(901))
        trace.expire(at: epoch.addingTimeInterval(901))
        XCTAssertNil(trace.nextExpiry)
        XCTAssertNil(trace.latest)
    }

    func testDelayedUpdateExpiresByWallClock() {
        add(0, 0)
        let delayed = Fix(time: epoch.addingTimeInterval(898), latitude: 0,
                          longitude: 0.1, kmh: 50, accuracy: 3)
        trace.update(delayed, course: nil, now: epoch.addingTimeInterval(901))
        XCTAssertEqual(trace.points.map(\.fix.time), [delayed.time])
    }

    func testBearingFromMovementOnlyAfterEnoughDistance() throws {
        add(0, 0)
        add(1, 5)
        XCTAssertNil(trace.heading)
        add(2, 15)
        XCTAssertEqual(try XCTUnwrap(trace.heading), 90, accuracy: 0.01)
        add(3, 2000)
        XCTAssertNil(trace.heading)
        add(4, 1980)
        XCTAssertEqual(try XCTUnwrap(trace.heading), 270, accuracy: 0.01)
        add(12, 1900)
        XCTAssertNil(trace.heading)
    }
}
