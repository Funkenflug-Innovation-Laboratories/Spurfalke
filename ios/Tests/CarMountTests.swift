import XCTest
@testable import SpurfalkeKit

final class CarMountTests: XCTestCase {
    typealias Frame = CarMount.Frame
    let flat = Frame(north: [0,1,0], west: [-1,0,0], up: [0,0,1])!
    let upright = Frame(north: [0,0,-1], west: [-1,0,0], up: [0,1,0])!
    let landscape = Frame(north: [0,0,-1], west: [0,1,0], up: [1,0,0])!

    func turned(_ frame: Frame, _ angle: Double) -> Frame {
        Frame(north: frame.forward(-angle), west: frame.forward(-90 - angle), up: frame.up)!
    }

    func fix(_ second: Int, speed: Double = 28, accuracy: Double = 4, east: Double? = nil) -> Fix {
        Fix(time: Date(timeIntervalSinceReferenceDate: Double(second)), latitude: 0,
            longitude: (east ?? Double(second * 8)) / 111194.9266, kmh: speed, accuracy: accuracy)
    }

    func testMountIndependentOfScreenAngle() throws {
        for frame in [flat, upright, landscape, turned(upright, 38)] {
            let axis = frame.forward(350)
            XCTAssertEqual(try XCTUnwrap(frame.heading(axis)), 350, accuracy: 0.001)
            XCTAssertEqual(try XCTUnwrap(turned(frame, 20).heading(axis)), 10, accuracy: 0.001)
            XCTAssertEqual(try XCTUnwrap(turned(frame, -90).heading(axis)), 260, accuracy: 0.001)
        }
    }

    func testCoreMotionColumnsAndInvalidFrames() {
        let identity = Frame(north: [1,0,0], west: [0,1,0], up: [0,0,1])!
        XCTAssertEqual(identity.heading([1,0,0]), 0)
        XCTAssertEqual(identity.heading([0,1,0]), 270)
        XCTAssertEqual(identity.heading([0,-1,0]), 90)
        XCTAssertNil(flat.heading(upright.forward(0)))
        XCTAssertNil(Frame(north: [1,0,0], west: [1,0,0], up: [0,0,1]))
        XCTAssertNil(Frame(north: [1,0,0], west: [0,1,0], up: [0,0,-1]))
        XCTAssertNil(Frame(north: [.nan,0,0], west: [0,1,0], up: [0,0,1]))
    }

    func testParkedExcludesMovementAndActiveTrip() {
        XCTAssertFalse(CarMount.parked(driving: true, gps: 0, obd: 0))
        XCTAssertFalse(CarMount.parked(driving: false, gps: 3, obd: 0))
        XCTAssertFalse(CarMount.parked(driving: false, gps: 0, obd: 1))
        XCTAssertTrue(CarMount.parked(driving: false, gps: nil, obd: nil))
        XCTAssertTrue(CarMount.parked(driving: false, gps: 2.9, obd: 0))
    }

    func testCaptureRequiresEightDistinctReadingsAndSixHundredMilliseconds() {
        var stable = CarMount.Capture()
        for i in 0..<12 {
            let t = Double(i) / 20
            XCTAssertNil(stable.sample(flat, at: t, now: t))
        }
        XCTAssertNil(stable.sample(upright, at: 0.6, now: 0.6))
        for i in 0..<12 {
            let t = 1 + Double(i) / 20
            XCTAssertNil(stable.sample(upright, at: t, now: t))
        }
        XCTAssertEqual(stable.sample(upright, at: 1.6, now: 1.6), .zero(upright.north, offset: nil))
        for i in 0..<7 {
            let t = 3 + Double(i) / 10
            XCTAssertNil(stable.sample(flat, at: t, now: t))
        }
        XCTAssertNotNil(stable.sample(flat, at: 3.7, now: 3.7))
    }

    func testMotionInterruptionUnreliableAndStaleSamplesRestartCapture() {
        for (frame, time, now) in [(turned(flat, 2.1) as Frame?, 0.6, 0.6), (nil, 0.6, 0.6),
                                   (flat, 0.6, 0.851), (flat, 0.55, 0.6), (flat, 0.9, 0.9)] {
            var capture = CarMount.Capture()
            for i in 0..<12 {
                let t = Double(i) / 20
                XCTAssertNil(capture.sample(flat, at: t, now: t))
            }
            XCTAssertNil(capture.sample(frame, at: time, now: now))
            XCTAssertNil(capture.sample(flat, at: now + 0.05, now: now + 0.05))
        }
    }

    func testStraightTravelAndResetOnTurnOrGap() {
        var s = CarMount.Straight()
        for i in 0..<6 { XCTAssertFalse(s.accepts(fix(i, speed: 3), course: 90, frame: upright)) }
        for i in 6..<10 { XCTAssertFalse(s.accepts(fix(i), course: 90, frame: upright)) }
        XCTAssertTrue(s.accepts(fix(10), course: 90, frame: upright))
        XCTAssertFalse(s.accepts(fix(10), course: 90, frame: upright))
        XCTAssertFalse(s.accepts(fix(11), course: 92, frame: turned(upright, 15)))
        XCTAssertFalse(s.accepts(fix(12), course: 160, frame: upright))
        XCTAssertFalse(s.accepts(fix(20), course: 90, frame: upright))
    }

    func testRejectsWrongTravelDirectionSparseFixesNoiseAndLargeSteps() {
        for sample in [fix(4, speed: 14.99), fix(4, accuracy: 12.1), fix(4, east: 500), fix(4, east: 15), fix(7)] {
            var s = CarMount.Straight()
            for i in 0..<4 { XCTAssertFalse(s.accepts(fix(i), course: 90, frame: upright)) }
            XCTAssertFalse(s.accepts(sample, course: 90, frame: upright))
        }
        var s = CarMount.Straight()
        for i in 0..<10 { XCTAssertFalse(s.accepts(fix(i), course: 0, frame: upright)) }
    }

    func testZeroRequiresMeasuredCourseAndFreshFixAfterStraightStretch() throws {
        var m = CarMount(mode: .zero(upright.north, offset: nil))
        for second in 0...5 {
            let now = fix(second).time.addingTimeInterval(second == 5 ? 1.21 : 0)
            m.update(frame: turned(upright, 10), time: Double(second), now: now, fix: fix(second),
                     gps: 90, measured: second == 5 ? 90 : nil, route: nil)
            XCTAssertEqual(m.mode, .zero(upright.north, offset: nil))
            XCTAssertNil(m.heading(at: Double(second)))
        }
        m.update(frame: turned(upright, 10), time: 6, now: fix(6).time, fix: fix(6),
                 gps: 90, measured: 90, route: nil)
        guard case let .zero(axis, correction?) = m.mode else { return XCTFail("GPS-Abgleich fehlt") }
        XCTAssertEqual(correction, 80, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(turned(upright, 20).heading(axis)) + correction, 100, accuracy: 0.001)
    }

    func testLearnsAtFifteenAndReturnsToGpsOnStaleSensorOrTilt() throws {
        var m = CarMount(mode: .learning)
        for i in 0...4 {
            let p = fix(i, speed: 15, accuracy: 12, east: Double(i) * 4.1)
            m.update(frame: landscape, time: Double(i), now: p.time, fix: p, gps: 90, measured: nil, route: nil)
        }
        guard case .calibrated = m.mode else { return XCTFail("Halterung nicht kalibriert") }
        let p = fix(5)
        m.update(frame: landscape, time: 5, now: p.time, fix: p, gps: 90, measured: nil, route: nil)
        XCTAssertEqual(try XCTUnwrap(m.heading(at: 5.75)), 90, accuracy: 0.001)
        XCTAssertNil(m.heading(at: 5.751))
        m.update(frame: upright, time: 5.8, now: p.time, fix: p, gps: 90, measured: nil, route: nil)
        XCTAssertNil(m.heading(at: 5.8))
    }

    func testBiasAcrossNorthAndSmoothTurnWithOneGpsSamplePerSecond() {
        var bias = 0.0
        for _ in 0..<5 { bias = CarMount.straightBias(raw: 327, bias: bias, gps: 2) }
        XCTAssertEqual(CarMount.delta(327 + bias, 2), 0, accuracy: 0.2)
        for _ in 0..<5 { bias = CarMount.straightBias(raw: 28, bias: bias, gps: 359) }
        XCTAssertEqual(CarMount.delta(28 + bias, 359), 0, accuracy: 0.4)
        var turn = CarMount.Turn()
        var angle = 350.0
        for tick in 1...80 {
            let gps = Double((350 + 30 * (tick / 20)) % 360)
            let next = turn.update(old: angle, measured: 350 + Double(tick) * 1.5, gps: gps, at: Double(tick) / 20)
            let step = CarMount.delta(angle, next)
            XCTAssertTrue(step > 0 && step < 2)
            angle = next
        }
        XCTAssertEqual(angle, 110, accuracy: 3)
    }

    func testRejectsDivergenceAndAllowsOnlyShortContinuousTurns() {
        var turn = CarMount.Turn()
        XCTAssertEqual(turn.update(old: 90, measured: 270, gps: 90, at: 0), 90)
        XCTAssertEqual(turn.update(old: 90, measured: .nan, gps: 90, at: 0.05), 90)
        XCTAssertEqual(turn.update(old: 359, measured: 1, gps: 359, at: 1), 359.76, accuracy: 0.001)
        var angle = 0.0
        for i in 0...40 { angle = turn.update(old: angle, measured: Double(i * 2), gps: 0, at: 2 + Double(i) / 20) }
        XCTAssertGreaterThan(angle, 75)
        XCTAssertEqual(turn.update(old: angle, measured: 82, gps: 0, at: 4.21), 0)
        for i in 0...80 { angle = turn.update(old: angle, measured: Double(i * 2), gps: 0, at: 5 + Double(i) / 20) }
        XCTAssertEqual(angle, 0)
    }

    func testTunnelContributionBoundedByAngleAgeAndSpeed() throws {
        for (age, degrees, expected) in [(3.0, 10.0, 4.5), (90, 30, 13.5), (4, 31, 0), (4, -10, 355.5)] {
            var m = CarMount(mode: .calibrated(flat.north))
            m.update(frame: turned(flat, degrees), time: age, now: fix(0).time.addingTimeInterval(age),
                     fix: fix(0), gps: nil, measured: nil, route: 0)
            XCTAssertEqual(try XCTUnwrap(m.heading(at: age)), expected, accuracy: 0.001)
        }
        for (age, speed) in [(2.99, 50.0), (90.01, 50), (5, 4.9)] {
            var m = CarMount(mode: .calibrated(flat.north))
            m.update(frame: flat, time: age, now: fix(0).time.addingTimeInterval(age), fix: fix(0, speed: speed),
                     gps: nil, measured: nil, route: 0)
            XCTAssertNil(m.heading(at: age))
        }
    }

    func testCalibrationPersistenceRejectsInvalidOrTruncatedProfiles() throws {
        for mode in [CarMount.Mode.gps, .learning, .calibrated(upright.north),
                     .zero(flat.north, offset: nil), .zero(landscape.north, offset: -30)] {
            let encoded = try JSONEncoder().encode(mode)
            XCTAssertEqual(CarMount.Mode.restore(encoded), mode)
            XCTAssertEqual(CarMount.Mode.restore(Data(encoded.dropLast())), .gps)
        }
        XCTAssertEqual(CarMount.Mode.restore(nil), .gps)
        XCTAssertEqual(CarMount.Mode.restore(try JSONEncoder().encode(CarMount.Mode.calibrated(.zero))), .gps)
        XCTAssertEqual(CarMount.Mode.restore(try JSONEncoder().encode(CarMount.Mode.zero(flat.north, offset: 181))), .gps)
    }

    func testRawGpsCourseDoesNotOutliveItsFix() {
        var trace = LiveTrace()
        trace.update(fix(1), course: 90, now: fix(1).time)
        XCTAssertEqual(trace.measuredCourse, 90)
        trace.update(fix(2), course: nil, now: fix(2).time)
        XCTAssertNil(trace.measuredCourse)
        XCTAssertEqual(trace.heading, 90)
        trace.update(fix(3), course: -1, now: fix(3).time)
        XCTAssertNil(trace.measuredCourse)
        trace.expire(at: fix(1000).time)
        XCTAssertNil(trace.heading)
    }
}
