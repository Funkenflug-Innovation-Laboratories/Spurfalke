import XCTest
@testable import SpurfalkeKit

final class CarMapZoomTests: XCTestCase {
    typealias Zoom = CarMapZoom

    func testMotorwayTurnTakesPriorityFromRelease25() {
        XCTAssertEqual(Zoom.stable(current: 14, speed: 130, turn: 1012), 14)
        XCTAssertEqual(Zoom.stable(current: 14, speed: 130, turn: 1011), 15)
        XCTAssertEqual(Zoom.stable(current: 15, speed: 130, turn: 542), 15)
        XCTAssertEqual(Zoom.stable(current: 15, speed: 130, turn: 541), 16)
        XCTAssertEqual(Zoom.stable(current: 16, speed: 130, turn: 550), 16)
        XCTAssertEqual(Zoom.stable(current: 16, speed: 130, turn: 252), 17)
        XCTAssertEqual(Zoom.stable(current: 15, speed: 55, turn: 500), 15)
        XCTAssertEqual(Zoom.stable(current: 15, speed: 55, turn: 360), 16)
    }

    func testMotorwayApproachIsGradual() {
        var zoom = Zoom(), changes = [Int]()
        for (i, remaining) in stride(from: 1500, through: 0, by: -35).enumerated() {
            if let next = zoom.update(speed: 130, metres: Double(remaining), at: Double(i)) {
                changes.append(next.level)
            }
        }
        XCTAssertEqual(changes, [14, 15, 16, 17])
        XCTAssertEqual(Zoom.desired(speed: 25, turn: 35), 18)
        XCTAssertEqual(Zoom.desired(speed: 90, turn: 40), 17)
        XCTAssertEqual(Zoom.desired(speed: 130, turn: -1), 14)
    }

    func testHysteresisAtSpeedAndCityThresholds() {
        XCTAssertEqual(Zoom.stable(current: 14, speed: 90, turn: -1), 14)
        XCTAssertEqual(Zoom.stable(current: 14, speed: 89, turn: -1), 15)
        XCTAssertEqual(Zoom.stable(current: 15, speed: 53, turn: -1), 15)
        XCTAssertEqual(Zoom.stable(current: 15, speed: 52, turn: -1), 16)
        XCTAssertEqual(Zoom.stable(current: 18, speed: 46, turn: 64), 18)
        XCTAssertEqual(Zoom.stable(current: 18, speed: 46, turn: 65), 17)
        XCTAssertEqual(Zoom.stable(current: 17, speed: 30, turn: 154), 17)
        XCTAssertEqual(Zoom.stable(current: 17, speed: 30, turn: 155), 16)
        XCTAssertEqual(Zoom.stable(current: 16, speed: 90, turn: 400), 16)
        XCTAssertEqual(Zoom.stable(current: 16, speed: 90, turn: 410), 15)
    }

    func testPauseBetweenChangesDoesNotDelayApproach() {
        var zoom = Zoom()
        XCTAssertEqual(zoom.update(speed: 110, metres: nil, at: 20), .init(level: 14, duration: 0))
        XCTAssertNil(zoom.update(speed: 30, metres: nil, at: 23.49))
        XCTAssertEqual(zoom.update(speed: 30, metres: nil, at: 23.5), .init(level: 16, duration: 0.85))
        XCTAssertEqual(zoom.update(speed: 30, metres: 40, at: 23.6), .init(level: 18, duration: 0.85))
        XCTAssertNil(zoom.update(speed: 30, metres: 480, at: 25))
        XCTAssertEqual(zoom.update(speed: 30, metres: 480, at: 28), .init(level: 16, duration: 1.05))
        XCTAssertNil(zoom.update(speed: 30, metres: nil, at: 50))
    }

    func testManualZoomOverridesApproachingTurnForThirtySeconds() {
        var zoom = Zoom()
        XCTAssertEqual(zoom.update(speed: 120, metres: 1800, at: 1)?.level, 14)
        zoom.manual(at: 3)
        XCTAssertNil(zoom.update(speed: 30, metres: 30, at: 24))
        zoom.manual(at: 25)
        XCTAssertNil(zoom.update(speed: 30, metres: 25, at: 54.99))
        XCTAssertEqual(zoom.update(speed: 30, metres: 25, at: 55), .init(level: 18, duration: 0.85))
    }

    func testMissingSpeedAndClockReset() {
        var zoom = Zoom()
        zoom.manual(at: 100)
        XCTAssertNil(zoom.update(speed: nil, metres: 20, at: 131))
        XCTAssertNil(zoom.update(speed: .nan, metres: 20, at: 131))
        XCTAssertNil(zoom.update(speed: -1, metres: 20, at: 131))
        XCTAssertEqual(zoom.update(speed: 50, metres: .nan, at: 1)?.level, 16)
        XCTAssertEqual(zoom.update(speed: 58, metres: nil, at: 5)?.level, 15)
    }

    func testDistanceScaleLocalLimitsAndDelays() {
        let changes = (14...18).map { Zoom.Change(level: $0, duration: 0) }
        XCTAssertEqual(changes.map(\.distance), [3800, 1900, 950, 475, 237.5])
        XCTAssertEqual(changes.map(\.previewSpan), [1050, 840, 420, 210, 120])
        XCTAssertEqual(Zoom.delays, [5, 10, 15, 30, 60])
        for delay in Zoom.delays { XCTAssertEqual(Zoom.delay(delay), delay) }
        XCTAssertEqual(Zoom.delay(0), 15)
        XCTAssertEqual(Zoom.delay(Int.max), 15)
    }
}
