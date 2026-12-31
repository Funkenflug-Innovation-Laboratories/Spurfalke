import XCTest
@testable import SpurfalkeKit

final class CarGPXTests: XCTestCase {
    typealias Point = CarGPX.Point
    private let segment = "<trkseg><trkpt lat='47' lon='15'/><trkpt lat='47.01' lon='15.03'/></trkseg>"
    private let pair = "<rtept lat='47' lon='15'/><rtept lat='47.1' lon='15'/>"

    private func parse(_ xml: String) throws -> [CarGPX] {
        try CarGPX.parse(Data(xml.utf8))
    }
    private func stage(_ xml: String) throws -> CarGPX { try XCTUnwrap(parse(xml).first) }

    func testSeparateTrackSegmentsAndRoutes() throws {
        let items = try parse("<gpx xmlns='http://www.topografix.com/GPX/1/1'><trk>\(segment)\(segment)</trk>" +
            "<rte>\(pair)<rtept lat='47.2' lon='15'/></rte></gpx>")
        XCTAssertEqual(items.count, 3)
        XCTAssertFalse(items[0].isRoute)
        XCTAssertEqual(items[0].points, items[1].points)
        XCTAssertGreaterThan(items[0].metres, 2000)
        XCTAssertTrue(items[0].label.contains("Track · 2,5 km"))
        XCTAssertTrue(items[2].isRoute)
        XCTAssertEqual(items[2].points, items[2].anchors)
        XCTAssertEqual(items[2].anchors.count, 3)
    }

    func testPrefixedElementsAndNestedMetadata() throws {
        let gpx = "<g:gpx xmlns:g='urn:gpx'><g:metadata><rte>\(pair)</rte></g:metadata>" +
            "<g:rte><g:rtept lat='48' lon='16'/><extensions><rtept lat='999'/></extensions>" +
            "<g:rtept lat='49' lon='17'/></g:rte></g:gpx>"
        let items = try parse(gpx)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.points.count, 2)
        XCTAssertEqual(items.first?.points.last?.latitude, 49)
    }

    func testInvalidCoordinatesAndIncompleteFiles() {
        for bad in ["NaN", "inf", "-91", "90.1", "", "abc"] {
            XCTAssertThrowsError(try parse("<gpx><rte>\(pair)<rtept lat='\(bad)' lon='0'/></rte></gpx>"))
        }
        for xml in ["<gpx/>", "<other><rte>\(pair)</rte></other>", "<gpx><rte>\(pair)</rte>",
                    "<gpx><trk>\(segment.replacingOccurrences(of: "15.03", with: "200"))</trk></gpx>",
                    "<gpx><rte>\(pair)<rtept lat='1'/></rte></gpx>", "<gpx><trk>\(pair)</trk></gpx>"] {
            XCTAssertThrowsError(try parse(xml))
        }
    }

    func testDeclarationsRejectedBeforeParsing() throws {
        let valid = "<gpx><trk>\(segment)</trk></gpx>"
        let utf16 = try XCTUnwrap(valid.data(using: .utf16))
        XCTAssertEqual(try CarGPX.parse(utf16).count, 1)
        for text in ["<!DOCTYPE gpx>", "<!DOCTYPE gpx [<!ENTITY x 'test'>]>"] {
            XCTAssertThrowsError(try parse(text + valid))
            let encoded = try XCTUnwrap((text + valid).data(using: .utf16))
            XCTAssertThrowsError(try CarGPX.parse(encoded))
        }
    }

    func testDepthAndStageLimits() throws {
        func nested(_ n: Int) -> String {
            "<gpx><rte>\(pair)</rte>" + String(repeating: "<x>", count: n)
                + String(repeating: "</x>", count: n) + "</gpx>"
        }
        XCTAssertEqual(try parse(nested(47)).count, 1)
        XCTAssertThrowsError(try parse(nested(48)))
        let many = String(repeating: segment, count: 100)
        XCTAssertEqual(try parse("<gpx><trk>\(many)</trk></gpx>").count, 100)
        XCTAssertThrowsError(try parse("<gpx><trk>\(many)\(segment)</trk></gpx>"))
    }

    func testAllPointsCountEvenIfCoordinatesRepeat() throws {
        let point = "<rtept lat='47.1' lon='15'/>"
        let body = pair + String(repeating: point, count: 99_998)
        XCTAssertEqual(try stage("<gpx><rte>\(body)</rte></gpx>").points.count, 2)
        XCTAssertThrowsError(try parse("<gpx><rte>\(body)\(point)</rte></gpx>")) { error in
            guard case CarGPX.Problem.tooManyPoints = error else { XCTFail("\(error)"); return }
        }
    }

    func testByteLimitIncludingCommentsAndFileRead() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let head = Data("<gpx><trk>\(segment)</trk><!--".utf8)
        let tail = Data("--></gpx>".utf8)
        let middle = Data("--><!--".utf8)
        let size = CarGPX.byteLimit - head.count - middle.count - tail.count
        var data = head + Data(repeating: 65, count: size / 2)
        data.append(middle)
        data.append(Data(repeating: 65, count: size - size / 2))
        data.append(tail)
        try data.write(to: url)
        XCTAssertEqual(try CarGPX.read(url).count, 1)
        data.append(32)
        XCTAssertThrowsError(try CarGPX.parse(data))
        try data.write(to: url)
        XCTAssertThrowsError(try CarGPX.read(url)) { error in
            guard case CarGPX.Problem.oversized = error else { XCTFail("\(error)"); return }
        }
        try Data("<gpx><trk>\(segment)</trk></gpx>".utf8).write(to: url)
        XCTAssertEqual(try CarGPX.read(url).count, 1)
    }

    func testSubmetreStepsAndOrphansAreOmitted() throws {
        let first = "<rtept lat='47' lon='15'/>"
        let body = first + "<rtept lat='47.000007' lon='15'/><rtept lat='47.000014' lon='15'/>"
        let items = try parse("<gpx><rte>\(first)</rte><rte>\(body)</rte></gpx>")
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].points.count, 2)
        XCTAssertEqual(items[0].metres, 1.557, accuracy: 0.001)
    }

    func testClosedTourKeepsTurnaround() throws {
        let track = (0...200).map { i -> String in
            let a = Double(i) * .pi / 100
            return "<trkpt lat='\(47 + 0.1 * sin(a))' lon='\(15 + 0.1 * cos(a))'/>"
        }.joined()
        let loop = try stage("<gpx><trk><trkseg>\(track)</trkseg></trk></gpx>")
        XCTAssertEqual(loop.anchors.count, 13)
        XCTAssertEqual(loop.anchors.first, loop.points.first)
        XCTAssertEqual(loop.anchors.last, loop.points.last)
        XCTAssertTrue(loop.anchors.contains(loop.points[100]))
        XCTAssertEqual(loop.targets(from: loop.points[0], reversed: false).count, 12)
    }

    func testLongRouteKeepsOrderAndBothEnds() throws {
        let stops = (0...35).map {
            "<rtept lat='\(47 + Double($0) * 0.01)' lon='\($0.isMultiple(of: 2) ? 15 : 16)'/>"
        }.joined()
        let route = try stage("<gpx><rte>\(stops)</rte></gpx>")
        XCTAssertEqual(route.anchors.count, 13)
        XCTAssertEqual(route.anchors.first, route.points.first)
        XCTAssertEqual(route.anchors.last, route.points.last)
        XCTAssertEqual(route.anchors.map(\.latitude), route.anchors.map(\.latitude).sorted())
    }

    func testReferenceWaypointsForBothTrackAndRoute() throws {
        for isRoute in [false, true] {
            let tag = isRoute ? "rtept" : "trkpt"
            let body = (0..<37).map { i -> String in
                let lat = 47 + Double(i) / 1000
                let lon = 15 + Double((i * i + 3 * i) % 19) / 5000
                return "<\(tag) lat=' \(lat) ' lon='\(lon)'/>"
            }.joined()
            let xml = isRoute ? "<rte>\(body)</rte>" : "<trk><trkseg>\(body)</trkseg></trk>"
            let item = try stage("<gpx>\(xml)</gpx>")
            let indices = [0, 3, 5, 11, 13, 16, 18, 19, 22, 24, 32, 35, 36]
            XCTAssertEqual(item.anchors, indices.map { item.points[$0] })
            XCTAssertEqual(item.metres, 5899.70615, accuracy: 0.001)
        }
    }

    func testDirectionAndNearStartRule() throws {
        let route = try stage("<gpx><rte>\(pair)<rtept lat='47.2' lon='15'/></rte></gpx>")
        let near = Point(latitude: 47.00031, longitude: 15)
        let far = Point(latitude: 47.00032, longitude: 15)
        XCTAssertEqual(route.targets(from: near, reversed: false), Array(route.points.dropFirst()))
        XCTAssertEqual(route.targets(from: far, reversed: false), route.points)
        XCTAssertEqual(route.targets(from: near, reversed: true), Array(route.points.reversed()))
        XCTAssertEqual(route.targets(from: route.points[2], reversed: true), [route.points[1], route.points[0]])
    }

    func testAntiMeridianDoesNotSpanTheGlobe() throws {
        let route = try stage("<gpx><rte><rtept lat='0' lon='179.999'/><rtept lat='0' lon='-179.999'/></rte></gpx>")
        XCTAssertEqual(route.metres, 222.39, accuracy: 0.1)
    }

    func testGrazOutAndBackStartsOnOutboundLeg() throws {
        let route = try stage("<gpx><rte><rtept lat='47.0717' lon='15.4312'/>" +
            "<rtept lat='47.0463' lon='15.4507'/><rtept lat='47.0717' lon='15.4312'/></rte></gpx>")
        let a = route.points[0], b = route.points[1]
        let outbound = try XCTUnwrap(CarGuidance(steps: [.init(points: [a, b], instructions: "")]))
        let inbound = try XCTUnwrap(CarGuidance(steps: [.init(points: [b, a], instructions: "")]))
        var journey = try XCTUnwrap(CarTour(targets: route.targets(from: a, reversed: false),
                                            legs: [outbound, inbound], lengths: [3000, 3000]))
        let now = Date()
        func fix(_ p: Point) -> Fix { Fix(time: now, latitude: p.latitude, longitude: p.longitude, kmh: 0, accuracy: 4) }
        let first = try XCTUnwrap(journey.current.match(fix(a), now: now, intermediate: !journey.final))
        XCTAssertFalse(first.arrived)
        XCTAssertEqual(first.action, "Zum Zwischenziel")
        let stop = try XCTUnwrap(journey.current.match(fix(b), now: now, intermediate: !journey.final))
        XCTAssertTrue(stop.arrived)
        var voice = CarDirectionsVoice()
        XCTAssertEqual(voice.phrase(for: stop, fix: fix(b), now: now, intermediate: true), "Zwischenziel erreicht")
        XCTAssertTrue(journey.advance())
        XCTAssertTrue(journey.final)
        XCTAssertFalse(try XCTUnwrap(journey.current.match(fix(b), now: now)).arrived)
        let end = try XCTUnwrap(journey.current.match(fix(a), now: now))
        XCTAssertTrue(end.arrived)
        voice = CarDirectionsVoice()
        XCTAssertEqual(voice.phrase(for: end, fix: fix(a), now: now), "Ziel erreicht")
        XCTAssertFalse(journey.advance())
    }

    func testRecalculationPreservesFutureLegsAndProgress() throws {
        let p = (0...2).map { Point(latitude: Double($0), longitude: 0) }
        var journey = try XCTUnwrap(CarTour(targets: p, legs: ["A", "B", "C"], lengths: [10, 30, 60]))
        XCTAssertEqual(journey.progress(0.5), 0.05, accuracy: 0.0001)
        XCTAssertTrue(journey.advance())
        XCTAssertEqual(journey.status, "GPX · Abschnitt 2 von 3")
        XCTAssertEqual(journey.progress(0.5), 0.25, accuracy: 0.0001)
        journey.replaceCurrent("B2", length: 10)
        XCTAssertEqual(journey.target, p[1])
        XCTAssertEqual(journey.legs, ["A", "B2", "C"])
        XCTAssertEqual(Array(journey.next), ["C"])
        XCTAssertEqual(journey.progress(1), 0.25, accuracy: 0.0001)
        XCTAssertTrue(journey.advance())
        XCTAssertEqual(journey.progress(1), 1)
    }

    func testPartialOrInvalidPlanCannotStart() {
        let p = Point(latitude: 47, longitude: 15)
        XCTAssertNil(CarTour(targets: [p, p], legs: [1], lengths: [100]))
        XCTAssertNil(CarTour(targets: [p], legs: [1], lengths: [0]))
        XCTAssertNil(CarTour(targets: [p], legs: [1], lengths: [.nan]))
        XCTAssertNil(CarTour(targets: [p], legs: [1], lengths: []))
        XCTAssertNil(CarTour<Int>(targets: [], legs: [], lengths: []))
    }
}
