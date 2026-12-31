import XCTest
@testable import SpurfalkeKit

final class CarDriveDisplayTests: XCTestCase {
    let a = UUID(), b = UUID()
    private func request(_ trip: UUID?, enabled: Bool = true, visible: Bool = true,
                         map: Bool = true) -> CarFullScreen.Input {
        .init(trip: trip, enabled: enabled, visible: visible, hasMap: map)
    }

    func testAutoFullScreenWaitsForTripMapAndCockpit() {
        var policy = CarFullScreen()
        XCTAssertFalse(policy.update(request(nil), expanded: false))
        XCTAssertFalse(policy.update(request(a, enabled: false), expanded: false))
        XCTAssertFalse(policy.update(request(a, map: false), expanded: false))
        XCTAssertFalse(policy.update(request(a, visible: false), expanded: false))
        XCTAssertTrue(policy.update(request(a), expanded: false))
    }

    func testManualCollapseIsRespectedUntilNextTrip() {
        var policy = CarFullScreen()
        XCTAssertTrue(policy.update(request(a), expanded: false))
        XCTAssertFalse(policy.update(request(a), expanded: false))
        XCTAssertFalse(policy.update(request(a, visible: false), expanded: false))
        XCTAssertFalse(policy.update(request(a), expanded: false))
        XCTAssertTrue(policy.update(request(b), expanded: false))
        XCTAssertFalse(policy.update(request(b, map: false), expanded: true))
        XCTAssertFalse(policy.update(request(b), expanded: false))
        XCTAssertFalse(policy.update(request(nil), expanded: false))
        XCTAssertTrue(policy.update(request(a), expanded: false))
    }

    func testManualViewAndMissingOfflineMap() {
        var policy = CarFullScreen()
        XCTAssertTrue(policy.update(request(nil, enabled: false), expanded: true))
        XCTAssertTrue(policy.update(request(a), expanded: true))
        XCTAssertTrue(policy.update(request(nil), expanded: true))
        XCTAssertFalse(policy.update(request(nil, map: false), expanded: true))
    }

    func testComparisonAndThermalReadings() {
        let map = [13: 76.0, 5: 93.0, 66: 14.19]
        let options = CarDriveDisplay(compareSpeed: true, coolant: true, voltage: true)
        let other = ["Kühlmittel 93 °C", "Bordnetz 14,2 V"]
        XCTAssertEqual(options.readings(gps: 74.2, values: map, dual: false), ["GPS 74", "OBD 76 km/h"] + other)
        XCTAssertEqual(options.readings(gps: 74.2, values: map, dual: true), other)
        XCTAssertTrue(CarDriveDisplay().readings(gps: 70, values: map, dual: false).isEmpty)
        XCTAssertTrue(CarDriveDisplay(compareSpeed: true).readings(gps: 70, values: map, dual: true).isEmpty)
    }

    func testNoNumbersForMissingOrNonFiniteValues() {
        let display = CarDriveDisplay(compareSpeed: true, coolant: true, voltage: true)
        let expected = ["GPS –", "OBD – km/h", "Kühlmittel – °C", "Bordnetz – V"]
        XCTAssertEqual(display.readings(gps: nil, values: [:], dual: false), expected)
        XCTAssertEqual(display.readings(gps: .nan, values: [13: .infinity, 5: .nan, 66: -.infinity],
                                        dual: false), expected)
    }

    func testValuesExpireIndependently() {
        let time = Date()
        var history = SensorHistory()
        history.add(0, pid: 13, time: time)
        history.add(85, pid: 5, time: time)
        history.add(13.9, pid: 66, time: time)
        let display = CarDriveDisplay(compareSpeed: true, coolant: true, voltage: true)
        func text(_ after: Double) -> [String] {
            display.readings(gps: nil, values: history.snapshot(at: time.addingTimeInterval(after), live: true), dual: false)
        }
        XCTAssertEqual(text(3), ["GPS –", "OBD 0 km/h", "Kühlmittel 85 °C", "Bordnetz 13,9 V"])
        XCTAssertEqual(text(3.01), ["GPS –", "OBD – km/h", "Kühlmittel 85 °C", "Bordnetz 13,9 V"])
        XCTAssertEqual(text(15.01), text(-1))
        XCTAssertEqual(text(-1), ["GPS –", "OBD – km/h", "Kühlmittel – °C", "Bordnetz – V"])
    }

    func testHidingAndRestoringTheMeasuredTracePreservesGapsAndHeading() {
        var trace = LiveTrace(trackingTrip: true)
        let start = Date()
        for seconds in [0, 1, 2, 9, 10, 20] {
            let time = start.addingTimeInterval(Double(seconds))
            let point = Fix(time: time, latitude: 47, longitude: 15 + Double(seconds) * 0.0001, kmh: 27, accuracy: 3)
            trace.update(point, course: 90, now: time)
        }
        let heading = trace.heading
        XCTAssertTrue(CarDriveDisplay.lines(trace, visible: false).isEmpty)
        XCTAssertEqual(trace.points.count, 6)
        XCTAssertEqual(trace.heading, heading)
        let lines = CarDriveDisplay.lines(trace, visible: true)
        XCTAssertEqual(lines.map(\.count), [3, 2])
        XCTAssertEqual(lines.last?.first?.time, start.addingTimeInterval(9))
        XCTAssertEqual(trace.latest?.time, start.addingTimeInterval(20))
    }
}
