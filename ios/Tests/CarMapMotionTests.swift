import XCTest
@testable import SpurfalkeKit

final class CarMapMotionTests: XCTestCase {
    private let metre = 111194.9266
    private func point(_ t: Double, _ east: Double, _ speed: Double = 36,
                       north: Double = 0, accuracy: Double = 4) -> Fix {
        Fix(time: Date(timeIntervalSinceReferenceDate: t), latitude: north / metre,
            longitude: east / metre, kmh: speed, accuracy: accuracy)
    }

    func testTwoMinuteReplayFromDrive14() throws {
        var map = CarMapMotion()
        var last = 0.0
        for t in 0...120 {
            let ideal = Double(t <= 60 ? t * 10 : t <= 90 ? 600 : 600 + (t - 90) * 10)
            let stopped = (61...90).contains(t)
            var east = ideal
            if stopped { east += t.isMultiple(of: 2) ? 4 : -4 }
            if t == 15 { east -= 22 }
            if t == 25 { east += 500 }
            if t == 40 { east += 20 }
            let p = point(Double(t), east, stopped ? 0 : 36, accuracy: 5)
            map.update(p, course: t == 32 ? 270 : 90, now: p.time)
            XCTAssertEqual(try XCTUnwrap(map.heading), 90, accuracy: 0.01)
            let display = try XCTUnwrap(map.position)
            let x = display.longitude * metre
            if stopped { XCTAssertNotEqual(display.time, p.time) }
            XCTAssertGreaterThanOrEqual(x, last - 0.001)
            XCTAssertLessThanOrEqual(x - last, 20.001)
            XCTAssertEqual(x, ideal, accuracy: 10.001)
            last = x
        }
        XCTAssertEqual(last, 900, accuracy: 0.001)
    }

    func testWrongBearingDoesNotReverseAnEastboundCar() throws {
        var map = CarMapMotion()
        for (t, x) in [(0.0, 0.0), (1, 15), (2, 30), (3, -2000)] {
            let p = point(t, x, 54)
            map.update(p, course: t == 0 ? 90 : 270, now: p.time)
            XCTAssertEqual(try XCTUnwrap(map.heading), 90, accuracy: 0.1)
        }
        XCTAssertEqual(map.position?.time, point(2, 30).time)
    }

    func testConfirmedReversalAndOutOfOrderFix() {
        var c = CarMapMotion.Course()
        c.update(point(0, 0), report: 90)
        c.update(point(1, 0, 0), report: 270)
        c.update(point(2, -10), report: 270)
        XCTAssertEqual(c.heading, 90)
        c.update(point(3, -20), report: 270)
        XCTAssertEqual(c.heading, 270)
        c.update(point(2, -10), report: 90)
        XCTAssertEqual(c.heading, 270)
    }

    func testReversalExpiresWithoutConfirmation() {
        var c = CarMapMotion.Course()
        c.update(point(0, 0), report: 90)
        c.update(point(1, -10), report: 270)
        c.update(point(5, -50), report: 270)
        XCTAssertEqual(c.heading, 90)
        c.update(point(6, -60), report: 270)
        XCTAssertEqual(c.heading, 270)
    }

    func testCameraJitterBackwardMotionAndReceptionGap() {
        var c = CarMapMotion.Camera()
        XCTAssertTrue(c.update(point(0, 0, 40), heading: 90))
        XCTAssertFalse(c.update(point(1, -4, 40), heading: 90))
        XCTAssertFalse(c.update(point(2, 1500, 40), heading: 90))
        XCTAssertTrue(c.update(point(3, 30, 40), heading: 90))
        XCTAssertFalse(c.update(point(4, 32, 0), heading: 90))
        XCTAssertTrue(c.update(point(5, 20, 40), heading: 270))
        XCTAssertTrue(c.update(point(24, 350, 40), heading: 90))
        XCTAssertFalse(c.update(point(24, 355, 40), heading: 90))
        XCTAssertFalse(c.update(point(25, 340, 40), heading: 90))
        XCTAssertTrue(c.update(point(26, 330, 40), heading: 90))
    }

    func testIsolatedDriftAfterLongStopAndConfirmedRelocation() {
        var c = CarMapMotion.Camera()
        XCTAssertTrue(c.update(point(0, 0, 0), heading: nil))
        for t in 1...30 { XCTAssertFalse(c.update(point(Double(t), 0, 0), heading: nil)) }
        XCTAssertFalse(c.update(point(31, 75000, 0), heading: nil))
        XCTAssertFalse(c.update(point(32, 0, 0), heading: nil))
        var resumed = c
        XCTAssertTrue(resumed.update(point(33, 10), heading: 90))
        XCTAssertFalse(c.update(point(33, 25, 0), heading: nil))
        XCTAssertTrue(c.update(point(34, 26, 0), heading: nil))
    }

    func testSuspiciousStepNeedsNearbySecondFix() {
        var steps = CarMapMotion.StepCheck()
        let start = point(0, 0)
        XCTAssertFalse(steps.accepts(start, point(1, 25)))
        XCTAssertTrue(steps.accepts(start, point(2, 35)))
        XCTAssertFalse(steps.accepts(start, point(1, 500)))
        XCTAssertFalse(steps.accepts(start, point(1, 25)))
        XCTAssertFalse(steps.accepts(start, point(6, 75)))
        XCTAssertTrue(steps.accepts(start, point(7, 85)))
    }

    func testBothDirectionsOfTurnAcrossNorth() throws {
        for direction in [-1.0, 1.0] {
            var c = CarMapMotion.Course()
            var lat = 48.0, lon = 16.0, heading = 350.0
            c.update(Fix(time: .init(timeIntervalSinceReferenceDate: 0), latitude: lat,
                         longitude: lon, kmh: 18, accuracy: 4), report: heading)
            for i in 1...20 {
                let raw = 350 + direction * Double(i) * 18
                let mid = (raw - direction * 9) * .pi / 180
                lat += 5 * cos(mid) / metre
                lon += 5 * sin(mid) / (metre * cos(lat * .pi / 180))
                let p = Fix(time: .init(timeIntervalSinceReferenceDate: Double(i)), latitude: lat,
                            longitude: lon, kmh: 18, accuracy: 4)
                c.update(p, report: CarMount.wrap(raw))
                let next = try XCTUnwrap(c.heading)
                XCTAssertGreaterThan(direction * CarMount.delta(heading, next), 0)
                XCTAssertLessThan(abs(CarMount.delta(next, raw)), 1.1)
                heading = next
            }
        }
    }

    func testNoExtraGainForNoiseOrGaps() {
        for t in [1.0, 3.0] {
            var c = CarMapMotion.Course()
            c.update(point(0, 0), report: 90)
            c.update(point(t, 10), report: 110)
            XCTAssertEqual(c.heading, 102)
        }
        var c = CarMapMotion.Course()
        c.update(point(0, 0), report: 90)
        c.update(point(1, 75), report: 120)
        XCTAssertEqual(c.heading, 90)
        c.update(point(2, 20, accuracy: 26), report: 120)
        XCTAssertEqual(c.heading, 90)
    }

    func testSlowTravelBuildsBearingWithoutGpsCourse() {
        var c = CarMapMotion.Course()
        for t in 0...2 {
            c.update(point(Double(t), Double(t) * 2.25, 8), report: nil)
            XCTAssertNil(c.heading)
        }
        c.update(point(3, 6.75, 8), report: .nan)
        XCTAssertEqual(c.heading, 90)
        c.update(point(4, 6.75, 0), report: 180)
        XCTAssertEqual(c.heading, 90)
    }

    func testExpiredInvalidAndFutureFixesNeverMoveDisplay() {
        var map = CarMapMotion()
        let p = point(1, 0)
        map.update(p, course: 15, now: p.time)
        for t in [2.0, 10] { map.update(point(t, 20), course: 50, now: point(8, 0).time) }
        map.update(point(3, 10, accuracy: .infinity), course: 45, now: point(3, 0).time)
        XCTAssertEqual(map.position?.time, p.time)
        XCTAssertEqual(map.heading, 15)
    }

    func testProjectionRequiresDirectionSpeedAccuracyAndDistance() throws {
        typealias Point = CarRouteMotion.Point
        let plan = try XCTUnwrap(CarGuidance(steps: [.init(points: [
            Point(latitude: 0, longitude: 0), Point(latitude: 0, longitude: 0.01)
        ], instructions: "Geradeaus")]))
        let p = point(0, 50, 6, north: 7.9)
        let match = try XCTUnwrap(plan.match(p, now: p.time))
        let projected = try XCTUnwrap(plan.mapProjection(match, fix: p, heading: 122))
        XCTAssertEqual(projected.latitude, 0)
        XCTAssertEqual(projected.longitude, p.longitude, accuracy: 0.000001)
        XCTAssertNotEqual(p.latitude, projected.latitude)
        for heading: Double? in [nil, .nan, 122.01, 270] {
            XCTAssertNil(plan.mapProjection(match, fix: p, heading: heading))
        }
        for other in [point(1, 50, 5.99), point(1, 50, north: 8.1),
                      point(1, 50, north: 14.1, accuracy: 20), point(1, 50, accuracy: 20.01)] {
            let candidate = try XCTUnwrap(plan.match(other, now: other.time))
            XCTAssertNil(plan.mapProjection(candidate, fix: other, heading: 90))
        }
    }
}
