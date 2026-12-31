import XCTest
@testable import SpurfalkeKit

final class CarRouteMotionTests: XCTestCase {
    typealias Point = CarRouteMotion.Point
    typealias Path = CarRouteMotion.Path
    private let epoch = Date(timeIntervalSince1970: 1_800_000_000)
    private let start = 100.0

    private func p(_ metres: Double, east: Double = 0) -> Point {
        Point(latitude: 47 + metres / 111_195, longitude: 15 + east / 75_835)
    }
    private func motion(_ kmh: Double = 36, _ length: Double = 12_000, gap: Double = 0, age: Double = 0,
                        accuracy: Double = 5, destination: Bool = false, points: [Point]? = nil) -> CarRouteMotion? {
        let path = Path(points ?? [p(0), p(length)])!
        let fix = Fix(time: epoch.addingTimeInterval(-age), latitude: path.points[0].latitude,
                      longitude: path.points[0].longitude, kmh: kmh, accuracy: accuracy)
        return CarRouteMotion(fix: fix, now: epoch, uptime: start, gap: gap, path: path, destination: destination)
    }
    private func index(_ ways: [[Point]], oneWay: Bool = false) throws -> CarTunnelIndex {
        let rows = ways.enumerated().map { id, way in
            [id, oneWay ? 1 : 0] + way.flatMap { [Int(($0.latitude * 1e6).rounded()), Int(($0.longitude * 1e6).rounded())] }
        }
        let data = try JSONSerialization.data(withJSONObject: ["ways": rows])
        return try XCTUnwrap(CarTunnelIndex(data: data))
    }

    func testPolylineUsesNextSegmentAtVertexAndClampsEndpoints() throws {
        let first = p(0), middle = p(100), last = p(100, east: 50)
        let path = try XCTUnwrap(Path([first, first, middle, middle, last]))
        XCTAssertEqual(path.sample(at: -99).point, first)
        XCTAssertLessThan(path.sample(at: 1e8).point.metres(to: last), 0.001)
        XCTAssertEqual(path.sample(at: 30).heading, 0, accuracy: 1e-6)
        XCTAssertEqual(path.sample(at: path.metres[1]).segment, 2)
        XCTAssertEqual(path.sample(at: 101).heading, 90, accuracy: 1e-6)
        XCTAssertNil(Path([first, first]))
        XCTAssertNil(Path([first, Point(latitude: .nan, longitude: 15)]))
        let dateline = try XCTUnwrap(Path([Point(latitude: 0, longitude: 179.999), Point(latitude: 0, longitude: -179.999)]))
        XCTAssertEqual(dateline.length, 222.39, accuracy: 0.01)
        XCTAssertEqual(abs(dateline.sample(at: dateline.length / 2).point.longitude), 180, accuracy: 1e-6)
    }

    func testNeedsFreshAccuratePositionNearRouteWithoutArrival() {
        XCTAssertNotNil(motion(gap: 18, age: 3, accuracy: 20))
        XCTAssertNil(motion(gap: 18.01))
        XCTAssertNil(motion(accuracy: 20.01))
        XCTAssertNil(motion(age: -0.01))
        XCTAssertNil(motion(age: 3.01))
        XCTAssertNil(motion(.nan))
        XCTAssertNil(motion(36, 24, destination: true))
    }

    func testThreeSecondDelayAndDelayedGPSDelivery() throws {
        var m = try XCTUnwrap(motion(age: 1.5))
        XCTAssertNil(m.advance(at: start, obd: 36))
        XCTAssertNil(m.advance(at: start + 1.49, obd: nil))
        let estimate = try XCTUnwrap(m.advance(at: start + 1.5, obd: nil))
        XCTAssertEqual(estimate.travelled, 30, accuracy: 1e-6)
        XCTAssertEqual(estimate.label, "Geschätzt · letztes Tempo")
        XCTAssertEqual(estimate.point.metres(to: p(30)), 0, accuracy: 0.01)
    }

    func testMotionUsesLatestOBDAndCappedFallbackOnly() throws {
        var m = try XCTUnwrap(motion(90))
        let live = try XCTUnwrap(m.advance(at: start + 3, obd: 72, speedLimit: 36))
        XCTAssertEqual(live.travelled, 60)
        XCTAssertEqual(live.label, "Geschätzt · OBD")
        XCTAssertEqual(m.advance(at: start + 4, obd: nil)?.travelled, 70)
        XCTAssertEqual(m.advance(at: start + 5, obd: .nan)?.travelled, 80)
        XCTAssertEqual(m.advance(at: start + 6, obd: 251, speedLimit: 18)?.travelled, 85)
        XCTAssertEqual(m.advance(at: start + 7, obd: -1)?.travelled, 90)
        XCTAssertEqual(m.advance(at: start + 8, obd: 72)?.travelled, 110)
        XCTAssertEqual(m.advance(at: start + 9, obd: nil, speedLimit: 0)?.kmh, 18)
    }

    func testOBDStopFreezesPositionAlsoAfterSampleExpires() throws {
        var m = try XCTUnwrap(motion(18))
        XCTAssertEqual(m.advance(at: start + 3, obd: nil)?.travelled, 15)
        XCTAssertEqual(m.advance(at: start + 4, obd: 0)?.travelled, 15)
        XCTAssertEqual(m.advance(at: start + 5, obd: nil)?.travelled, 15)
        XCTAssertEqual(m.advance(at: start + 6, obd: 1.9)?.travelled, 15)
        XCTAssertEqual(m.advance(at: start + 7, obd: 36)?.travelled, 25)
    }

    func testStopsBeforeTurnOrDestinationAndNeverMovesBackwards() throws {
        for destination in [true, false] {
            var m = try XCTUnwrap(motion(90, 60, destination: destination))
            let e = try XCTUnwrap(m.advance(at: start + 3, obd: 110))
            XCTAssertEqual(e.remaining, destination ? 30 : 8, accuracy: 0.01)
            XCTAssertEqual(e.kmh, 0)
            XCTAssertEqual(m.advance(at: start + 4, obd: 90)?.travelled, e.travelled)
        }
        var near = try XCTUnwrap(motion(90, 26, destination: true))
        XCTAssertEqual(near.advance(at: start + 4, obd: nil)?.travelled, 0)
    }

    func testLongPauseAndClockReversalDiscardAnchor() throws {
        for delta in [-0.1, 5.01, .infinity, Double.nan] {
            var m = try XCTUnwrap(motion())
            XCTAssertNil(m.advance(at: start + delta, obd: 90))
            XCTAssertFalse(m.valid)
            XCTAssertNil(m.advance(at: start + 4, obd: 90))
        }
    }

    func testUnmappedRouteExpiresAt45Or90Seconds() throws {
        for obd: Double? in [nil, 36] {
            var m = try XCTUnwrap(motion())
            let seconds = obd == nil ? 45 : 90
            for i in 1...seconds {
                let display = m.advance(at: start + Double(i), obd: obd)
                if i >= 3 { XCTAssertNotNil(display) }
            }
            XCTAssertNil(m.advance(at: start + Double(seconds) + 0.001, obd: obd))
        }
    }

    func testMappedLengthStopsAtGapAndRejectsLateEntries() throws {
        let path = try XCTUnwrap(Path([p(0), p(500), p(2_000)]))
        let nearby = try index([[p(140), p(400)], [p(400), p(730)], [p(790), p(1700)]])
        XCTAssertEqual(try XCTUnwrap(nearby.coverage(on: path)), 730, accuracy: 8)
        XCTAssertNil(try index([[p(151), p(1500)]]).coverage(on: path))
        XCTAssertNil(try index([[p(50, east: 30), p(1500, east: 30)]]).coverage(on: path))
        XCTAssertNil(try index([[p(48, east: -50), p(48, east: 50)]]).coverage(on: path))
        XCTAssertNil(try index([[p(1000), p(0)]], oneWay: true).coverage(on: path))
        XCTAssertNotNil(try index([[p(1000), p(0)]]).coverage(on: path))
    }

    func testMappedFallbackStopsNearPortal() throws {
        let tunnels = try index([[p(0), p(500)]])
        var m = try XCTUnwrap(motion())
        var last: CarRouteMotion.Estimate?
        for i in 1...57 {
            if let e = m.advance(at: start + Double(i), obd: nil, tunnels: tunnels) { last = e }
        }
        XCTAssertEqual(try XCTUnwrap(last).travelled, 520, accuracy: 8)
        XCTAssertNil(m.advance(at: start + 58, obd: 36, tunnels: tunnels))
    }

    func testMappedTimeBoundsWithAndWithoutOBD() throws {
        let tunnels = try index([[p(0), p(6_000)], [p(6_000), p(12_000)]])
        for obd: Double? in [nil, 36] {
            var m = try XCTUnwrap(motion())
            let seconds = obd == nil ? 600 : 900
            for i in 1...seconds {
                let e = m.advance(at: start + Double(i), obd: obd, tunnels: tunnels)
                if i >= 3 { XCTAssertEqual(e?.travelled, Double(i) * 10) }
            }
            XCTAssertNil(m.advance(at: start + Double(seconds + 1), obd: obd, tunnels: tunnels))
        }
    }

    func testA9MappedSixMinuteDrive() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/austria.tunnels.json")
        let tunnels = try XCTUnwrap(CarTunnelIndex(url: url))
        struct Extract: Decodable { let ways: [[Int]] }
        let extract = try JSONDecoder().decode(Extract.self, from: Data(contentsOf: url))
        // Plabutschtunnel, one directional carriageway. The last approach
        // point is outside the tunnel, the route continues through the portal.
        var vertices = [Point]()
        for id in [4_302_769, 1_232_948_999, 1_232_948_998, 1_232_949_003] {
            let row = try XCTUnwrap(extract.ways.first { $0.first == id })
            let part = stride(from: 2, to: row.count, by: 2).map {
                Point(latitude: Double(row[$0]) / 1e6, longitude: Double(row[$0 + 1]) / 1e6)
            }
            if let last = vertices.last { XCTAssertEqual(last, part.first) }
            vertices.append(contentsOf: part)
        }
        let approach = Point(latitude: 47.1080, longitude: 15.3785)
        var m = try XCTUnwrap(motion(95, points: [approach] + vertices))
        XCTAssertGreaterThan(try XCTUnwrap(tunnels.coverage(on: m.path)), 9800)
        var display: CarRouteMotion.Estimate?
        for i in 1...354 { display = m.advance(at: start + Double(i), obd: 99, tunnels: tunnels) }
        XCTAssertEqual(try XCTUnwrap(display).travelled, 354 * 99 / 3.6, accuracy: 0.1)
    }

    func testRejectsDamagedIndex() {
        for text in ["", "{}", #"{"ways":[]}"#, #"{"ways":[[1,0,1,2]]}"#,
                     #"{"ways":[[5,0,47000000,15000000,49000000,15000000]]}"#] {
            XCTAssertNil(CarTunnelIndex(data: Data(text.utf8)))
        }
    }
}
