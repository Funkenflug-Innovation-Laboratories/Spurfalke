import XCTest
@testable import SpurfalkeKit

final class CarLaneTests: XCTestCase {
    typealias Point = CarRouteMotion.Point
    typealias Advice = CarLaneAdvice

    private let fixture = """
        2026-12-22 2
        L 47000000 15000000 47000200 15000000 1 none|through|slight_right
        E 47000200 15000000 47000400 15000200 1 Ausfahrt 23 · Testort
        """
    private let approach = Point(latitude: 47, longitude: 15)
    private let junction = Point(latitude: 47.000200, longitude: 15)
    private let ramp = Point(latitude: 47.000400, longitude: 15.000200)
    private let instant = Date(timeIntervalSince1970: 42)
    private var dataURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("app/src/main/assets/austria.lanes.bin")
    }
    private func arrows(_ value: String, _ action: String, ramp: Bool = false) -> [Advice.Lane] {
        Advice.arrows(value, action: .init(action), ramp: ramp)
    }

    func testRelease25MultipleLaneChoices() {
        let lanes = arrows("left|through;right|right", "Rechts abbiegen")
        XCTAssertEqual(lanes.map(\.symbols), ["←", "↑→", "→"])
        XCTAssertEqual(lanes.map(\.recommended), [false, true, true])
        let advice = Advice(exit: nil, arrows: lanes)
        XCTAssertEqual(advice.accessibilityLabel, "Empfohlene Spuren von links 2 und 3 von 3")
        XCTAssertTrue(arrows("left|through", "Rechts abbiegen").isEmpty)
        XCTAssertTrue(arrows("through|right", "Kreisverkehr · Ausfahrt 2").isEmpty)
        XCTAssertTrue(arrows("left|right", "Zwischenziel 1").isEmpty)
    }

    func testUnknownLaneRequiresActualRamp() {
        XCTAssertTrue(arrows("none|right", "Rechts abbiegen").isEmpty)
        XCTAssertTrue(arrows("none|right", "Rechts abbiegen", ramp: true).isEmpty)
        XCTAssertTrue(arrows("none|through", "Ausfahrt rechts", ramp: true).isEmpty)
        let lanes = arrows("none|through|slight_right", "Ausfahrt rechts", ramp: true)
        XCTAssertEqual(lanes.map(\.symbols).joined(separator: "  │  "), "·  │  ↑  │  ↗")
        XCTAssertEqual(lanes.map(\.recommended), [false, false, true])
        XCTAssertEqual(arrows("|slight_right|", "Leicht rechts", ramp: true).map(\.symbols), ["·", "↗", "·"])
    }

    func testDistinguishesSlightRegularAndSharp() {
        let raw = "through|slight_right|right|sharp_right"
        XCTAssertEqual(arrows(raw, "Rechts halten").map(\.recommended), [false, true, false, false])
        XCTAssertEqual(arrows(raw, "Rechts abbiegen").map(\.recommended), [false, false, true, false])
        XCTAssertEqual(arrows(raw, "Scharf rechts").map(\.recommended), [false, false, false, true])
        XCTAssertTrue(arrows("slight_right|right", "Scharf rechts").isEmpty)
        XCTAssertEqual(arrows("left|through", "Leicht links").map(\.recommended), [true, false])
        XCTAssertTrue(arrows("through|merge_to_right", "Leicht rechts").isEmpty)
        XCTAssertEqual(arrows("reverse|through", "Wenden").map(\.recommended), [true, false])
        XCTAssertEqual(arrows("left|through;right", "Geradeaus").map(\.recommended), [false, true])
    }

    func testMapKitInstructionsOnlyWhenDirectionIsUnambiguous() {
        XCTAssertEqual(arrows("left|right", "Nach rechts auf die B 67 abbiegen").map(\.recommended), [false, true])
        XCTAssertEqual(arrows("slight_left|through", "Keep left at the fork").map(\.recommended), [true, false])
        XCTAssertTrue(arrows("left|right", "Rechts, danach links").isEmpty)
        XCTAssertTrue(arrows("left|right", "Im Kreisverkehr die Ausfahrt rechts nehmen", ramp: true).isEmpty)
        XCTAssertTrue(arrows("left|right", "Ausfahrt 42 nehmen", ramp: true).isEmpty)
        XCTAssertTrue(arrows("left|right", "Rechtsgasse folgen").isEmpty)
    }

    func testInvalidOptionsNeverProducePartialHint() {
        for raw in ["left", "left|bus", "left|right;", "left;|through", "left|slide_left|",
                    "left|left|left|left|left|left|left|left|left",
                    String(repeating: "left;", count: 40) + "left|right"] {
            XCTAssertTrue(arrows(raw, "Ausfahrt links", ramp: true).isEmpty, raw)
        }
    }

    func testDirectionalMatchAndWrongRamp() throws {
        let index = try XCTUnwrap(CarLaneIndex(text: fixture))
        let hit = index.signs(before: approach, at: junction, after: ramp, instruction: "Ausfahrt rechts")
        XCTAssertEqual(hit.exit, "Ausfahrt 23 · Testort")
        XCTAssertEqual(hit.arrows.map(\.symbols), ["·", "↑", "↗"])
        XCTAssertTrue(hit.fast)
        let straight = Point(latitude: 47.0004, longitude: 15)
        let wrong = index.signs(before: approach, at: junction, after: straight, instruction: "Ausfahrt rechts")
        XCTAssertNil(wrong.exit)
        XCTAssertTrue(wrong.arrows.isEmpty)
        let reverse = index.signs(before: ramp, at: junction, after: approach, instruction: "Ausfahrt rechts")
        XCTAssertNil(reverse.exit)
        XCTAssertTrue(reverse.arrows.isEmpty)
        XCTAssertEqual(index.signs(before: approach, at: junction, after: ramp, instruction: "Ausfahrt 9 rechts"), .empty)
    }

    func testShiftedGeometryNeedsSharedJunctionAndDirectedHeading() throws {
        let index = try XCTUnwrap(CarLaneIndex(text: fixture))
        let before = Point(latitude: 46.999920, longitude: 15.000015)
        let turn = Point(latitude: 47.0002, longitude: 15.000015)
        let after = Point(latitude: 47.0006, longitude: 15.000415)
        let result = index.signs(before: before, at: turn, after: after, instruction: "Bei Ausfahrt 23 rechts halten")
        XCTAssertEqual(result.exit, "Ausfahrt 23 · Testort")
        XCTAssertEqual(result.arrows.count, 3)
        XCTAssertNil(index.signs(before: before, at: turn, after: after, instruction: "Rechts halten").exit)
        let parallel = Point(latitude: 47.0002, longitude: 15.00010)
        XCTAssertNil(index.signs(before: before, at: parallel, after: after, instruction: "Ausfahrt rechts").exit)
        let tooShort = Point(latitude: 47.00022, longitude: 15.000035)
        XCTAssertNil(index.signs(before: before, at: turn, after: tooShort, instruction: "Ausfahrt rechts").exit)
    }

    func testAmbiguityAndDifferentJunctionsSuppressAdvice() throws {
        let conflict = fixture.replacingOccurrences(of: "22 2\n", with: "22 3\n") +
            "\nE 47000200 15000000 47000400 15000200 1 Ausfahrt 27 · Anderer Ort"
        let index = try XCTUnwrap(CarLaneIndex(text: conflict))
        let result = index.signs(before: approach, at: junction, after: ramp, instruction: "Ausfahrt rechts")
        XCTAssertNil(result.exit)
        XCTAssertTrue(result.arrows.isEmpty)
        let shifted = fixture.replacingOccurrences(of: "E 47000200", with: "E 47000215")
        let nearby = try XCTUnwrap(CarLaneIndex(text: shifted))
        let different = nearby.signs(before: approach, at: junction, after: ramp, instruction: "Ausfahrt rechts")
        XCTAssertNotNil(different.exit)
        XCTAssertTrue(different.arrows.isEmpty)
    }

    func testParallelExitOutsideFourMetresStillSuppressesAmbiguousHint() throws {
        let text = fixture.replacingOccurrences(of: "22 2\n", with: "22 3\n") +
            "\nE 47000272 15000000 47000472 15000200 1 Ausfahrt 23 · Parallelstraße"
        let index = try XCTUnwrap(CarLaneIndex(text: text))
        let precise = index.signs(before: approach, at: junction, after: ramp, instruction: "Ausfahrt rechts")
        XCTAssertEqual(precise.exit, "Ausfahrt 23 · Testort")
        // The shifted route is approximately two metres from one ramp and
        // six from the other. Both have the same number and direction.
        let shifted = index.signs(before: approach,
                                  at: Point(latitude: 47.000218, longitude: 15),
                                  after: Point(latitude: 47.000418, longitude: 15.0002),
                                  instruction: "Ausfahrt 23 rechts")
        XCTAssertNil(shifted.exit)
        XCTAssertTrue(shifted.arrows.isEmpty)
    }

    func testLimitsFromRouteRibbon() throws {
        let index = try XCTUnwrap(CarLaneIndex(text: fixture))
        var hit = index.signs(before: approach, at: junction, after: ramp, instruction: "Ausfahrt rechts")
        func visible(_ m: Double, gap: Double = 0, accuracy: Double = 12, estimated: Bool = false) -> Advice {
            hit.visible(metres: m, gap: gap, accuracy: accuracy, estimated: estimated)
        }
        XCTAssertEqual(visible(800, gap: 14.99, accuracy: 15).arrows.count, 3)
        XCTAssertTrue(visible(801).arrows.isEmpty)
        XCTAssertTrue(visible(12, gap: 15).arrows.isEmpty)
        XCTAssertTrue(visible(12, accuracy: 15.1).arrows.isEmpty)
        XCTAssertTrue(visible(12, accuracy: 0).arrows.isEmpty)
        XCTAssertTrue(visible(12, estimated: true).arrows.isEmpty)
        XCTAssertEqual(visible(12, estimated: true).exit, hit.exit)
        XCTAssertEqual(visible(2000, gap: 29.99).exit, hit.exit)
        XCTAssertEqual(visible(2001), .empty)
        XCTAssertEqual(visible(12, gap: 30), .empty)
        hit.fast = false
        XCTAssertEqual(visible(250).arrows.count, 3)
        XCTAssertTrue(visible(251).arrows.isEmpty)
    }

    func testReleaseAssetArdningAndGraz() throws {
        let index = try XCTUnwrap(CarLaneIndex(url: dataURL))
        XCTAssertEqual(index.date, "2026-12-22")
        XCTAssertEqual(index.count, 29_375)
        let signs = index.signs(before: Point(latitude: 47.576144, longitude: 14.316688),
                                at: Point(latitude: 47.575971, longitude: 14.316480),
                                after: Point(latitude: 47.575915, longitude: 14.316344),
                                instruction: "Ausfahrt 67 rechts nehmen")
        XCTAssertEqual(signs.exit, "Ausfahrt 67 · Ardning / Admont / Hieflau / Sankt Gallen")
        XCTAssertEqual(signs.arrows.map(\.recommended), [false, false, true])
        let graz = index.signs(before: Point(latitude: 47.077891, longitude: 15.443601),
                               at: Point(latitude: 47.077864, longitude: 15.443515),
                               after: Point(latitude: 47.0781, longitude: 15.4433), instruction: "Rechts abbiegen")
        XCTAssertEqual(graz.arrows.map(\.symbols), ["←", "↑→", "→"])
        XCTAssertEqual(graz.arrows.map(\.recommended), [false, true, true])
    }

    func testMalformedAndIncompleteData() throws {
        for text in ["", "broken 1\nX", "2026-12-22 1\n", fixture + "\nL",
                     fixture.replacingOccurrences(of: "47000000", with: "-90"),
                     fixture.replacingOccurrences(of: "L ", with: "X ")] {
            XCTAssertNil(CarLaneIndex(text: text))
        }
        let bytes = try Data(contentsOf: dataURL)
        var corrupted = bytes
        corrupted[corrupted.count - 8] ^= 0x80
        XCTAssertNil(CarLaneIndex(gzip: corrupted))
        XCTAssertNil(CarLaneIndex(gzip: bytes.dropLast()))
        XCTAssertNil(CarGzip.member(in: bytes, from: 0, to: bytes.count, limit: 32))
        XCTAssertNil(CarGzip.member(in: bytes, from: -1, to: 5, limit: 32))
    }

    func testRouteAndSpokenExitWithSlowApproach() throws {
        let index = try XCTUnwrap(CarLaneIndex(text: fixture))
        let start = Point(latitude: 46.98, longitude: 15)
        let route = try XCTUnwrap(CarGuidance(steps: [
            .init(points: [start, approach, junction], instructions: ""),
            .init(points: [junction, ramp], instructions: "Ausfahrt rechts")
        ]))
        var voice = CarDirectionsVoice()
        func fix(_ distance: Double) -> Fix {
            Fix(time: instant, latitude: junction.latitude - distance / 111_195, longitude: 15, kmh: 50, accuracy: 4)
        }
        func say(_ distance: Double) throws -> String? {
            let f = fix(distance)
            let m = try XCTUnwrap(route.match(f, now: instant))
            let signs = route.signs(for: m, using: index)
            return voice.phrase(for: m, fix: f, now: instant, exit: signs.exit)
        }
        XCTAssertNil(try say(1501))
        XCTAssertEqual(try say(900), "In 900 Metern Ausfahrt rechts. Ausfahrt 23 · Testort")
        XCTAssertNil(try say(600))
        XCTAssertEqual(try say(200), "In 200 Metern Ausfahrt rechts. Ausfahrt 23 · Testort")
        XCTAssertEqual(try say(35), "Jetzt Ausfahrt rechts")
        let end = Fix(time: instant, latitude: ramp.latitude, longitude: ramp.longitude, kmh: 0, accuracy: 3)
        let arrived = try XCTUnwrap(route.match(end, now: instant))
        XCTAssertTrue(arrived.arrived)
        XCTAssertEqual(route.signs(for: arrived, using: index), .empty)
        XCTAssertEqual(try XCTUnwrap(arrived.progress()), 1, accuracy: 0.0001)
        let measured = try XCTUnwrap(route.match(fix(100), now: instant))
        let before = try XCTUnwrap(measured.progress())
        let after = try XCTUnwrap(measured.progress(estimatedMetres: 20))
        XCTAssertGreaterThan(after, before)
        XCTAssertLessThan(after, 1)
        XCTAssertEqual(route.signs(for: measured, using: nil), .empty)
    }
}
