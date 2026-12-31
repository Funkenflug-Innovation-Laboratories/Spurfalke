import XCTest
@testable import SpurfalkeKit

final class CarSensorPolicyTests: XCTestCase {
    func testSensorCoverageAndStatisticsIgnoreGaps() throws {
        func point(_ speed: Double, _ readings: [Int: Double]) -> CarSample {
            CarSample(Fix(time: Date(), latitude: 46, longitude: 15, kmh: speed, accuracy: 3), readings: readings)
        }
        let report = CarSensorReport([
            point(0, [5: 70, 66: 12.5]), point(3, [5: 80]), point(50, [:]),
            point(70, [66: 13.5, 5: .nan]), point(2.9, [5: 90]), point(3, [5: .infinity])
        ])
        XCTAssertEqual(report.points, 6)
        XCTAssertEqual(report.withData, 4)
        XCTAssertEqual(report.moving, 4)
        XCTAssertEqual(report.movingWithData, 2)
        let temperature = try XCTUnwrap(report.stats[5])
        XCTAssertEqual(temperature.count, 3)
        XCTAssertEqual(temperature.mean, 80)
        XCTAssertEqual(temperature.minimum, 70)
        XCTAssertEqual(temperature.maximum, 90)
        XCTAssertEqual(report.stats[66]?.mean, 13)
        XCTAssertEqual(report.stats[66]?.count, 2)
    }

    func testReportWithoutReadings() {
        let sample = CarSample(Fix(time: Date(), latitude: 46, longitude: 15, kmh: 50, accuracy: 3))
        let report = CarSensorReport([sample])
        XCTAssertTrue(report.stats.isEmpty)
        XCTAssertEqual(report.withData, 0)
        XCTAssertEqual(report.movingWithData, 0)
        XCTAssertEqual(report.moving, 1)
        XCTAssertEqual(CarSensorReport([]).points, 0)
    }

    func testInputRangeDecimalCommaAndRounding() {
        XCTAssertEqual(CarSensorLimits(temperature: " 215 ", voltage: "60"),
                       CarSensorLimits(coolant: 215, decivolts: 600))
        XCTAssertEqual(CarSensorLimits(temperature: "", voltage: " "), .init(coolant: 0, decivolts: 0))
        XCTAssertEqual(CarSensorLimits(temperature: "0", voltage: "11,45")?.decivolts, 115)
        XCTAssertEqual(CarSensorLimits(temperature: "95", voltage: "11.44")?.decivolts, 114)
        for t in ["-1", "216", "90.5", "95 °C", "NaN"] {
            XCTAssertNil(CarSensorLimits(temperature: t, voltage: "12"))
        }
        for v in ["-1", "60,01", "12,3,4", "inf", "NaN", "1e2"] {
            XCTAssertNil(CarSensorLimits(temperature: "100", voltage: v))
        }
    }

    func testPriorityAndExactBoundaries() {
        let limits = CarSensorLimits(coolant: 95, decivolts: 115)
        XCTAssertEqual(limits.warning([5: 95, 66: 10]), .coolant(95, 95))
        XCTAssertEqual(limits.warning([5: 94, 66: 11.4]), .voltage(11.4, 11.5))
        XCTAssertNil(limits.warning([5: 94, 66: 11.5]))
        XCTAssertNil(limits.warning([5: .infinity, 66: .nan]))
        XCTAssertNil(limits.warning([:]))
        XCTAssertNil(CarSensorLimits(coolant: 0, decivolts: 0).warning([5: 120, 66: 6]))
    }

    func testWarningRateAndExpiredReadings() {
        let limits = CarSensorLimits(coolant: 90, decivolts: 120)
        var notices = CarSensorWarnings()
        var history = SensorHistory()
        let start = Date(timeIntervalSince1970: 1000)
        history.add(101, pid: 5, time: start)
        let live = history.snapshot(at: start, live: true)
        XCTAssertNil(notices.next(limits: limits, values: [:], at: 1))
        XCTAssertEqual(notices.next(limits: limits, values: live, at: 2), .coolant(101, 90))
        XCTAssertNil(notices.next(limits: limits, values: [66: 11.9], at: 16.9))
        XCTAssertNil(notices.next(limits: limits, values: history.snapshot(at: start.addingTimeInterval(16), live: true), at: 18))
        XCTAssertEqual(notices.next(limits: limits, values: [66: 11.9], at: 19), .voltage(11.9, 12))
    }

    func testPollingMainValuesRotationAndTurningExtrasOff() throws {
        XCTAssertNil(CarSensorPlan(supported: []))
        var plan = try XCTUnwrap(CarSensorPlan(supported: [0x0D, 5, 66, 0x8B, 6, 7, 8, 9]))
        func round(_ extras: Bool) -> [Int] {
            var result = [Int]()
            for _ in 0..<32 {
                guard let pid = plan.next(at: 0, includeExtras: extras) else { break }
                result.append(pid)
                if extras && result.count == 11 || !extras && result.count == 7 { break }
            }
            return result
        }
        let base = [0x0D, 5, 66, 0x2F, 0x5C, 0x5E, 0x9D]
        XCTAssertEqual(round(false), base)
        XCTAssertEqual(round(true), base + [0x8B, 6, 7, 8])
        XCTAssertEqual(round(true), base + [0x8B, 9, 6, 7])
        XCTAssertEqual(plan.next(at: 1, includeExtras: true), 0x0D)
        XCTAssertEqual(round(false), base)
    }

    func testReadIntervalsAndRetryBackoff() throws {
        var plan = try XCTUnwrap(CarSensorPlan(supported: [5, 66]))
        for pid in [5, 66, 0x2F, 0x5C, 0x5E, 0x9D] {
            plan.finished(pid, received: pid == 5, at: 0)
        }
        XCTAssertNil(plan.next(at: 1.79, includeExtras: true))
        XCTAssertEqual(plan.next(at: 1.8, includeExtras: true), 5)
        plan.finished(5, received: true, at: 1.8)
        XCTAssertEqual(plan.next(at: 2.5, includeExtras: true), 66)
        plan.finished(66, received: false, at: 2.5)
        plan.finished(66, received: false, at: 5)
        func containsVoltage(_ time: Double) -> Bool {
            (0..<12).compactMap { _ in plan.next(at: time, includeExtras: true) }.contains(66)
        }
        XCTAssertFalse(containsVoltage(34.99))
        XCTAssertTrue(containsVoltage(35))
        plan.finished(66, received: true, at: 35)
        XCTAssertFalse(containsVoltage(36.75))
        XCTAssertTrue(containsVoltage(36.85))
    }
}
