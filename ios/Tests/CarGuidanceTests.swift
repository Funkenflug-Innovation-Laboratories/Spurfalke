import XCTest
@testable import SpurfalkeKit

final class CarGuidanceTests: XCTestCase {
    typealias Point = CarRouteMotion.Point
    private let time = Date(timeIntervalSince1970: 12345)
    // Synthetic metric geometry near the equator.
    private func p(_ x: Double, _ y: Double) -> Point {
        Point(latitude: y / 111_195, longitude: x / 111_195)
    }
    private func fix(_ x: Double, _ y: Double, speed: Double = 60, accuracy: Double = 5) -> Fix {
        let point = p(x, y)
        return Fix(time: time, latitude: point.latitude, longitude: point.longitude, kmh: speed, accuracy: accuracy)
    }

    private func doubleTurn() throws -> CarGuidance {
        try XCTUnwrap(CarGuidance(steps: [
            .init(points: [p(0, 0)], instructions: "Start"),
            .init(points: [p(0, 0), p(0, 500), p(0, 1000)], instructions: ""),
            .init(points: [p(0, 1000), p(100, 1000)], instructions: "Rechts abbiegen"),
            .init(points: [p(100, 1000), p(100, 1600)], instructions: "Links abbiegen"),
            .init(points: [p(100, 1600)], instructions: "Ziel erreicht")
        ]))
    }

    func testNeverSkipsTurnInOldEighteenMetreRadius() throws {
        let g = try doubleTurn()
        let before = try XCTUnwrap(g.match(fix(0, 986), now: time))
        XCTAssertEqual(before.action, "Rechts abbiegen")
        XCTAssertEqual(before.metres, 14, accuracy: 0.01)
        let leg = try XCTUnwrap(g.leg(after: before))
        var m = try XCTUnwrap(CarRouteMotion(fix: fix(0, 986), now: time, uptime: 10, gap: before.gap,
                                           path: leg, destination: before.destination))
        let estimated = try XCTUnwrap(m.advance(at: 13, obd: 100))
        XCTAssertEqual(estimated.remaining, 8, accuracy: 0.01)
        XCTAssertLessThan(estimated.point.metres(to: p(0, 992)), 0.01)
        XCTAssertEqual(g.following(before).first, p(100, 1000))
        let actual = try XCTUnwrap(g.match(fix(15, 1000), now: time))
        XCTAssertEqual(actual.action, "Links abbiegen")
        XCTAssertEqual(actual.metres, 85, accuracy: 0.01)
    }

    func testFollowUpOnlyBeforeCloselySpacedTurns() throws {
        let g = try doubleTurn()
        let result = try XCTUnwrap(g.match(fix(3, 780), now: time))
        XCTAssertEqual(result.gap, 3, accuracy: 0.01)
        XCTAssertEqual(result.travelled, 780, accuracy: 0.01)
        XCTAssertEqual(result.remaining, 920, accuracy: 0.01)
        XCTAssertEqual(result.then(at: 300), "Danach in 100 m Links abbiegen")
        XCTAssertNil(result.then(at: 301))
        XCTAssertEqual(g.remaining(after: result).last, p(100, 1600))
        XCTAssertNil(g.match(fix(50, 1000), now: time)?.then(at: 50))
    }

    func testReturnFromLostSignalPicksActualSegment() throws {
        let g = try doubleTurn()
        let m = try XCTUnwrap(g.match(fix(100, 1380), now: time))
        XCTAssertTrue(m.destination)
        XCTAssertFalse(m.arrived)
        XCTAssertEqual(m.action, "Zum Ziel")
        XCTAssertEqual(m.metres, 220, accuracy: 0.01)
        XCTAssertEqual(g.following(m).count, 0)
        XCTAssertNil(g.match(fix(100, 1599), now: time.addingTimeInterval(3)))
        XCTAssertNil(g.match(fix(100, 1599), now: time.addingTimeInterval(-1)))
        XCTAssertTrue(try XCTUnwrap(g.match(fix(100, 1599), now: time)).arrived)
        XCTAssertFalse(try XCTUnwrap(g.match(fix(135, 1599), now: time)).arrived)
    }

    func testPassingDestinationOnEarlierLegIsNotArrival() throws {
        let route = try XCTUnwrap(CarGuidance(steps: [
            .init(points: [p(0, 0), p(0, 900)], instructions: ""),
            .init(points: [p(0, 900), p(17, 900), p(17, 10)], instructions: "Kehren")
        ]))
        let near = try XCTUnwrap(route.match(fix(0, 10), now: time))
        XCTAssertFalse(near.arrived)
        XCTAssertGreaterThan(near.remaining, 1700)
    }

    func testOffRouteRespectsAccuracyAndDistance() throws {
        let m = try XCTUnwrap(doubleTurn().match(fix(-38, 430), now: time))
        XCTAssertTrue(m.offRoute(accuracy: 5))
        XCTAssertFalse(m.offRoute(accuracy: 16))
        XCTAssertNil(m.then(at: 20))
    }

    func testSpokenDistancePhases() {
        XCTAssertEqual(CarDirectionsVoice.stage(metres: 600, kmh: 70, arrived: false), 0)
        XCTAssertEqual(CarDirectionsVoice.stage(metres: 320, kmh: 70, arrived: false), 1)
        XCTAssertEqual(CarDirectionsVoice.stage(metres: 36, kmh: 50, arrived: false), 2)
        XCTAssertEqual(CarDirectionsVoice.stage(metres: 0, kmh: 0, arrived: true), 3)
        XCTAssertEqual(CarDirectionsVoice.stage(metres: 28, kmh: 0, arrived: false), 2)
    }

    func testVoiceNeverRepeatsEarlierPhaseAndResetsAtNextTurn() throws {
        let g = try doubleTurn()
        var voice = CarDirectionsVoice()
        func speak(_ x: Double, _ y: Double, _ kmh: Double) throws -> String? {
            let f = fix(x, y, speed: kmh)
            return voice.phrase(for: try XCTUnwrap(g.match(f, now: time)), fix: f, now: time)
        }
        XCTAssertNil(try speak(0, 100, 50))
        XCTAssertEqual(try speak(0, 100, 100), "In 900 Metern Rechts abbiegen")
        XCTAssertNil(try speak(0, 110, 100))
        XCTAssertEqual(try speak(0, 778, 60), "In 220 Metern Rechts abbiegen. Danach in 100 Metern Links abbiegen")
        XCTAssertNil(try speak(0, 785, 60))
        XCTAssertEqual(try speak(0, 975, 30), "Jetzt Rechts abbiegen")
        XCTAssertNil(try speak(0, 970, 15))
        XCTAssertEqual(try speak(10, 1000, 55), "In 90 Metern Links abbiegen")
        XCTAssertEqual(try speak(100, 1560, 60), "Das Ziel liegt vor dir")
        XCTAssertEqual(try speak(100, 1590, 20), "Ziel erreicht")
        XCTAssertNil(try speak(100, 1590, 0))
    }

    func testPoorOrStalePositionCannotConsumeAnnouncement() throws {
        let g = try doubleTurn()
        var voice = CarDirectionsVoice()
        let f = fix(0, 950)
        let m = try XCTUnwrap(g.match(f, now: time))
        XCTAssertNil(voice.phrase(for: m, fix: f, now: time.addingTimeInterval(3)))
        XCTAssertNil(voice.phrase(for: m, fix: fix(0, 950, accuracy: 26), now: time))
        let far = try XCTUnwrap(g.match(fix(-32, 950), now: time))
        XCTAssertNil(voice.phrase(for: far, fix: fix(-32, 950), now: time))
        XCTAssertEqual(voice.phrase(for: m, fix: f, now: time), "Jetzt Rechts abbiegen")
    }

    func testRejectsBrokenGeometry() {
        XCTAssertNil(CarGuidance(steps: []))
        XCTAssertNil(CarGuidance(steps: [.init(points: [p(0, 0), p(0, 0)], instructions: "")]))
        XCTAssertNil(CarGuidance(steps: [
            .init(points: [p(0, 0), p(0, 200)], instructions: ""),
            .init(points: [p(0, 250), p(0, 400)], instructions: "Abbiegen")
        ]))
    }
}
