import Foundation
import XCTest
@testable import SpurfalkeKit

final class CarMotionTests: XCTestCase {
    let epoch = Date(timeIntervalSince1970: 1_700_000_000)
    func date(_ t: Double) -> Date { epoch.addingTimeInterval(t) }
    func fix(_ t: Double, _ x: Double) -> Fix {
        Fix(time: date(t), latitude: 0, longitude: x / 111_195, kmh: 36, accuracy: 3)
    }
    private func gps(_ recorder: inout TripRecorder, _ t: Double, _ x: Double, stopped: Bool = false) {
        let f = fix(t, x)
        _ = recorder.recordCar(f, now: f.time, vehicle: "CAR", stopped: stopped)
        var sample = CarSample(f, readings: [0x5E:3.6])
        if stopped { sample.excludedStep = true }
        recorder.attach(sample, history: true, sensors: true)
    }
    @discardableResult
    private func obd(_ recorder: inout TripRecorder, _ t: Double, _ v: Double, age: Double = 0) -> Trip? {
        recorder.obdSpeed(v, at: date(t), now: date(t+age), vehicle: "CAR")
    }

    func testImmediateOBDStartRequiresFreshNonzeroPhysicalSpeed() throws {
        var recorder = TripRecorder()
        for v in [-1, 0, 251, .infinity, .nan] as [Double] { obd(&recorder, 0, v) }
        obd(&recorder, 1, 20, age: -0.01)
        obd(&recorder, 2, 20, age: 3.01)
        XCTAssertNil(recorder.current)
        obd(&recorder, 3, 1, age: 3)
        let active = try XCTUnwrap(recorder.current)
        XCTAssertEqual(active.purpose, .open)
        XCTAssertEqual(active.start, date(3))
        XCTAssertEqual(active.metres, 0)
        XCTAssertNil(active.samples)
        XCTAssertEqual(recorder.idleDeadline, date(303))
        obd(&recorder, 2, 50)
        XCTAssertEqual(recorder.idleDeadline, date(303))
        obd(&recorder, 45, 250)
        XCTAssertEqual(recorder.current?.id, active.id)
        XCTAssertNil(recorder.expire(at: date(344)))
        let ended = try XCTUnwrap(recorder.expire(at: date(345)))
        XCTAssertEqual(ended.end, date(45))
        XCTAssertNil(ended.samples)
        XCTAssertEqual(ended.metres, 0)
    }

    func testPendingGPSIsPromotedIncludingDistanceAndReadings() throws {
        var recorder = TripRecorder()
        gps(&recorder, 0, 0)
        gps(&recorder, 4, 40)
        XCTAssertTrue(recorder.detecting)
        let id = recorder.pending?.id
        obd(&recorder, 19, 9)
        XCTAssertFalse(recorder.detecting)
        let active = try XCTUnwrap(recorder.current)
        XCTAssertEqual(active.id, id)
        XCTAssertEqual(active.start, date(0))
        XCTAssertEqual(active.end, date(19))
        XCTAssertEqual(active.samples?.count, 2)
        XCTAssertEqual(active.measurement?.points, 2)
        XCTAssertEqual(active.metres, 40, accuracy: 0.1)
        gps(&recorder, 20, 200)
        XCTAssertEqual(recorder.current?.metres ?? -1, 40, accuracy: 0.1)
    }

    func testLateOBDDoesNotImportAnOldCandidateOrItsFuel() throws {
        var recorder = TripRecorder()
        gps(&recorder, 0, 0)
        gps(&recorder, 3, 30)
        obd(&recorder, 18.01, 30)
        XCTAssertNil(recorder.current?.samples)
        XCTAssertEqual(recorder.current?.start, date(18.01))
        gps(&recorder, 19, 190)
        let active = try XCTUnwrap(recorder.current)
        XCTAssertEqual(active.metres, 0)
        XCTAssertEqual(active.samples?.count, 1)
        XCTAssertEqual(active.measurement?.points, 1)
        XCTAssertEqual(active.measurement?.litres, 0)
    }

    func testGPSDriftIsRejectedWhenVehicleReportsStandstill() throws {
        var recorder = TripRecorder()
        gps(&recorder, 0, 0, stopped: true)
        gps(&recorder, 10, 100, stopped: true)
        XCTAssertFalse(recorder.detecting)
        XCTAssertNil(recorder.current)
        obd(&recorder, 11, 12)
        gps(&recorder, 12, 120)
        gps(&recorder, 13, 135, stopped: true)
        XCTAssertEqual(recorder.idleDeadline, date(312))
        gps(&recorder, 14, 145)
        let trip = try XCTUnwrap(recorder.finish())
        let samples = try XCTUnwrap(trip.samples)
        XCTAssertEqual(samples[1].kmh, 36)
        XCTAssertFalse(samples[1].moving)
        XCTAssertEqual(trip.metres, 10, accuracy: 0.1)
        XCTAssertEqual(trip.measurement?.matched ?? -1, 10, accuracy: 0.1)
        let restored = try JSONDecoder().decode([CarSample].self, from: JSONEncoder().encode(samples))
        XCTAssertEqual(CarPlayback(restored).cut(trip, at: 1)?.firstMetres, 0)
    }

    func testBatchedFixCannotSetEndOrDeadlineBack() throws {
        var recorder = TripRecorder()
        obd(&recorder, 2, 10)
        gps(&recorder, 1, 10)
        XCTAssertNil(recorder.current?.samples)
        gps(&recorder, 3, 30)
        obd(&recorder, 6, 10)
        gps(&recorder, 5, 50)
        XCTAssertEqual(recorder.current?.samples?.count, 2)
        XCTAssertEqual(recorder.current?.end, date(6))
        XCTAssertEqual(recorder.idleDeadline, date(306))
        XCTAssertEqual(recorder.current?.metres ?? -1, 20, accuracy: 0.1)
    }

    func testStopFromZeroAndNoStopWithActiveNavigation() {
        var recorder = TripRecorder()
        obd(&recorder, 0, 1)
        XCTAssertNil(obd(&recorder, 299.99, 0))
        XCTAssertEqual(obd(&recorder, 300, 0)?.end, date(300))
        XCTAssertNil(recorder.finish())
        recorder.guided = true
        obd(&recorder, 600, 1)
        XCTAssertNil(obd(&recorder, 950, 0))
        XCTAssertNil(recorder.expire(at: date(951)))
        recorder.guided = false
        XCTAssertEqual(recorder.expire(at: date(952))?.end, date(600))
    }

    func testWheelSpeedExpiresAfterThreeSeconds() {
        var history = SensorHistory()
        history.add(0, pid: 13, time: date(3))
        XCTAssertNil(history.snapshot(at: date(2), live: true)[13])
        XCTAssertEqual(history.snapshot(at: date(6), live: true)[13], 0)
        XCTAssertNil(history.snapshot(at: date(6.001), live: true)[13])
    }

    func testGPSFallbackRestartsTheTenSecondWindow() {
        var r = TripRecorder()
        for i in 0..<15 { gps(&r, Double(i), Double(i * 10), stopped: true) }
        XCTAssertNil(r.current)
        for i in 15..<25 {
            gps(&r, Double(i), Double(i * 10))
            XCTAssertNil(r.current)
        }
        gps(&r, 25, 250)
        XCTAssertEqual(r.current?.start, date(15))
        XCTAssertEqual(r.current?.metres ?? -1, 100, accuracy: 0.1)
    }

    func testNavigationDefersStopWithoutRenewingStationaryMotion() {
        var r = TripRecorder()
        r.guided = true
        gps(&r, 1, 0, stopped: true)
        gps(&r, 305, 0, stopped: true)
        XCTAssertNil(obd(&r, 306, 0))
        XCTAssertEqual(r.current?.metres, 0)
        r.guided = false
        let ended = r.recordCar(fix(307, 0), now: date(307), vehicle: "CAR", stopped: true)
        XCTAssertEqual(ended?.start, date(1))
        XCTAssertEqual(ended?.end, date(307))
        XCTAssertNil(r.current)
    }

    func testRouteStartKeepsRecentBufferAndMotionRenewsTimeout() {
        var r = TripRecorder()
        gps(&r, 0, 0)
        gps(&r, 1, 10)
        r.guided = true
        gps(&r, 2, 20)
        XCTAssertEqual(r.current?.start, date(0))
        XCTAssertEqual(r.current?.samples?.count, 3)
        XCTAssertEqual(r.current?.metres ?? -1, 20, accuracy: 0.1)
        r.guided = false
        XCTAssertNil(r.expire(at: date(301.999)))
        obd(&r, 302, 12)
        XCTAssertNil(r.expire(at: date(302.001)))
        r.guided = true
        XCTAssertNil(r.expire(at: date(602)))
        r.guided = false
        XCTAssertEqual(r.expire(at: date(602.001))?.end, date(302))
        XCTAssertNil(r.expire(at: date(606)))
    }
}
