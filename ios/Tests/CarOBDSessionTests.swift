import XCTest
@testable import SpurfalkeKit

final class CarOBDSessionTests: XCTestCase {
    let a = UUID(), b = UUID()
    let parked = CarOBDSession.Power()
    let charging = CarOBDSession.Power(gps: true, plugged: true)

    func testAutomaticConnectionNeedsSavedAdapterAndPower() {
        var link = CarOBDSession()
        XCTAssertEqual(link.tick(at: 0, saved: nil, power: charging), .none)
        XCTAssertEqual(link.tick(at: 1, saved: a, power: .init(plugged: true)), .none)
        XCTAssertEqual(link.tick(at: 2, saved: a, power: .init(gps: true)), .none)
        XCTAssertEqual(link.phase, .waitingForPower)
        XCTAssertFalse(link.engaged)
        XCTAssertEqual(link.tick(at: 3, saved: a, power: charging), .open(a))
        XCTAssertEqual(link.tick(at: 4, saved: a, power: charging), .none)
        link.received(from: a)
        XCTAssertEqual(link.phase, .live)
        XCTAssertEqual(link.tick(at: 5, saved: a, power: parked), .close)
        XCTAssertEqual(link.tick(at: 6, saved: a, power: parked), .none)
    }

    func testDrivingRequiresRecentFixOrGuidance() {
        for age in [-0.001, 15, 16, .infinity, .nan] as [Double] {
            XCTAssertFalse(CarOBDSession.Power(gps: true, recording: true, fixAge: age).automatic)
        }
        XCTAssertFalse(CarOBDSession.Power(gps: true, guided: true, fixAge: 1).automatic)
        XCTAssertTrue(CarOBDSession.Power(gps: true, recording: true, fixAge: 0).automatic)
        XCTAssertTrue(CarOBDSession.Power(gps: true, recording: true, fixAge: 14.999).automatic)
        XCTAssertTrue(CarOBDSession.Power(gps: true, recording: true, guided: true).automatic)
    }

    func testRunningEngineAndPowerLoss() {
        var link = CarOBDSession()
        XCTAssertEqual(link.tick(at: 0, saved: a, power: charging), .open(a))
        link.received(from: a)
        XCTAssertEqual(link.tick(at: 1, saved: a, power: .init(gps: true, rpm: 780)), .none)
        XCTAssertEqual(link.phase, .live)
        XCTAssertEqual(link.tick(at: 2, saved: a, power: .init(gps: true, rpm: 0)), .close)
        XCTAssertEqual(link.phase, .waitingForPower)
        XCTAssertFalse(CarOBDSession.Power(gps: true, rpm: .infinity).automatic)
        XCTAssertFalse(CarOBDSession.Power(gps: true, rpm: .nan).automatic)
    }

    func testFiveMinuteTestWithoutGPSIsExplicitAndRenewable() {
        var link = CarOBDSession()
        link.test(a, at: 15)
        XCTAssertEqual(link.tick(at: 15, saved: nil, power: parked), .open(a))
        XCTAssertEqual(link.tick(at: 309.99, saved: a, power: parked), .none)
        link.test(a, at: 310)
        XCTAssertEqual(link.tick(at: 315, saved: a, power: parked), .none)
        XCTAssertEqual(link.tick(at: 610, saved: a, power: parked), .close)
        XCTAssertNil(link.testUntil)
    }

    func testManualTestTransitionsToAutomaticWithoutReconnect() {
        var link = CarOBDSession()
        link.test(a, at: 0)
        XCTAssertEqual(link.tick(at: 0, saved: b, power: parked), .open(a))
        link.received(from: a)
        XCTAssertEqual(link.tick(at: 300, saved: a, power: charging), .none)
        XCTAssertEqual(link.phase, .live)
        XCTAssertNil(link.testUntil)
    }

    func testFailedSelectionCannotLeakIntoOtherProfileOrRetryAfterExpiry() {
        var link = CarOBDSession()
        link.test(b, at: 0)
        XCTAssertEqual(link.tick(at: 0, saved: a, power: parked), .open(b))
        XCTAssertEqual(link.failed(b, at: 299), 2)
        XCTAssertEqual(link.tick(at: 300, saved: a, power: parked), .close)
        XCTAssertEqual(link.tick(at: 301, saved: a, power: parked), .none)
        XCTAssertEqual(link.tick(at: 302, saved: a, power: charging), .open(a))
        XCTAssertEqual(link.tick(at: 303, saved: b, power: charging), .close)
        XCTAssertEqual(link.tick(at: 304, saved: b, power: charging), .open(b))
        XCTAssertEqual(link.tick(at: 305, saved: nil, power: charging), .close)
        XCTAssertNil(link.target)
    }

    func testRetryBackoffCapsAndOnlySuccessfulSampleResetsIt() {
        var link = CarOBDSession()
        var t = 0.0
        XCTAssertEqual(link.tick(at: t, saved: a, power: charging), .open(a))
        for delay in [2, 4, 8, 16, 16, 16, 16] {
            link.received(from: b)
            XCTAssertNil(link.failed(b, at: t))
            XCTAssertEqual(link.failed(a, at: t), delay)
            XCTAssertNil(link.failed(a, at: t))
            link.received(from: a)
            t += Double(delay)
            XCTAssertEqual(link.tick(at: t - 0.01, saved: a, power: charging), .none)
            XCTAssertEqual(link.tick(at: t, saved: a, power: charging), .open(a))
        }
        link.received(from: a)
        XCTAssertEqual(link.failed(a, at: t), 2)
    }

    func testSuspendAndManualStopCancelPendingRetry() {
        var link = CarOBDSession()
        link.test(a, at: 0)
        XCTAssertEqual(link.tick(at: 1, saved: a, power: parked), .open(a))
        link.failed(a, at: 2)
        link.suspend()
        XCTAssertNil(link.testUntil)
        XCTAssertEqual(link.tick(at: 6, saved: a, power: parked), .none)
        XCTAssertEqual(link.tick(at: 7, saved: a, power: charging), .open(a))
        link.stop()
        link.suspend()
        XCTAssertNil(link.failed(a, at: 8))
        XCTAssertEqual(link.tick(at: 100, saved: a, power: charging), .none)
        XCTAssertEqual(link.tick(at: 101, saved: a, power: parked), .none)
        XCTAssertEqual(link.tick(at: 102, saved: a, power: charging), .open(a))
    }

    func testTwoFailedECURoundsButNoPenaltyForProbesOrTimerTicks() throws {
        var plan = try XCTUnwrap(CarSensorPlan(supported: [0x0D]))
        func round(_ now: Double, valid: Bool) {
            for _ in 0..<12 {
                guard let pid = plan.next(at: now, includeExtras: false) else { break }
                plan.finished(pid, received: pid == 0x0D && valid, at: now)
            }
        }
        round(0, valid: false)
        for i in 1...15 { round(Double(i) / 10, valid: false) }
        XCTAssertFalse(plan.lostContact)
        round(3, valid: true)
        round(4, valid: false)
        XCTAssertFalse(plan.lostContact)
        round(7, valid: false)
        XCTAssertTrue(plan.lostContact)
    }
}
