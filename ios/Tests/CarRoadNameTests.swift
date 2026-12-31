import XCTest
@testable import SpurfalkeKit

final class CarRoadNameTests: XCTestCase {
    // Two small adjacent tiles. A Road crosses the tile boundary and Hauptweg.
    // The unnamed segment is ten metres south of B 17.
    private let geometry = Data(base64Encoded: "U0ZMMTIwMjYtMTItMjIAAAACElwGPwAAACoAAAASElwGQAAAADwAAAAfeJwT7lDWEO7Q+mFkBAAPAAMIeJzjX8D4RbyA8YuRkbwDow4Qg1izgKxZIBYAiWAIwQ==")!
    private let names = Data(base64Encoded: "U0ZOMTIwMjYtMTItMjIyMDI2LTEyLTMwAAAAAhJcBj8AAAA0AAAAFBJcBkAAAABIAAAAH3ja05FjVGRgdFQIyk9MAQAKgQJVeNorNHjXwMDIwMDA5JFYWlBSnprO4KRgaA4ATKcGIg==")!
    private let raw = [UInt8](Data(base64Encoded: "D6AB9BdwAfQyMh9AASwfQAH0MjIfmgEsH5oB9DIy")!)
    private let payload = [UInt8](Data(base64Encoded: "cTDugAABAAAAAkhhdXB0d2VnAEIgMTc=")!)

    private func reader(_ bytes: Data? = nil) throws -> CarRoadNames? {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("fixture.limits")
        let labels = directory.appendingPathComponent("fixture.roads.bin")
        try geometry.write(to: source)
        try (bytes ?? names).write(to: labels)
        return CarRoadNames(url: labels, limits: try XCTUnwrap(CarLimits(url: source)))
    }

    private func at(_ lat: Double, _ lon: Double, accuracy: Double = 4) -> Fix {
        Fix(time: Date(), latitude: lat, longitude: lon, kmh: 50, accuracy: accuracy)
    }

    func testBoundaryAndDistance() throws {
        let index = try XCTUnwrap(reader())
        XCTAssertEqual(index.stamp, "2026-12-30")
        XCTAssertEqual(index.street(at(47.005, 15.9998)), "A Road")
        XCTAssertEqual(index.street(at(47.005, 16.0002)), "A Road")
        XCTAssertEqual(index.street(at(47.005197, 15.9995)), "A Road")
        XCTAssertNil(index.street(at(47.005198, 15.9995)))
        XCTAssertNil(index.street(at(47.005, 16.005)))
    }

    func testBundledAustrianStreetNamesAndUncertainPositions() throws {
        let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let geometry = ios.deletingLastPathComponent().appendingPathComponent("app/src/main/assets/austria.limits")
        let labels = ios.appendingPathComponent("Resources/austria.roads.bin")
        let index = try XCTUnwrap(CarRoadNames(url: labels, limits: try XCTUnwrap(CarLimits(url: geometry))))
        XCTAssertEqual(index.street(at(47.073878, 15.421767)), "Keplerstraße")
        XCTAssertEqual(index.street(at(47.2688, 11.3923)), "Herzog-Otto-Straße")
        XCTAssertEqual(index.street(at(46.6231, 14.3073)), "8.-Mai-Straße")
        XCTAssertNil(index.street(at(47.2609, 11.3942))) // Nearest road has no name.
        XCTAssertNil(index.street(at(48.20817, 16.37382))) // No nearby road.
        XCTAssertEqual(index.street(at(47.073878, 15.421767)), "Keplerstraße")
    }

    func testUncertainCrossingAndLowAccuracy() throws {
        let index = try XCTUnwrap(reader())
        XCTAssertNil(index.street(at(47.005, 16.0005)))
        XCTAssertNil(index.street(at(47.00501, 16.0005)))
        XCTAssertEqual(index.street(at(47.00533, 16.0005, accuracy: 25)), "Hauptweg")
        XCTAssertNil(index.street(at(47.00533, 16.0005, accuracy: 25.1)))
        XCTAssertNil(index.street(at(.nan, 16.0005)))
    }

    func testAnUnnamedRoadDoesNotInheritTheNearbyReference() throws {
        let index = try XCTUnwrap(reader())
        XCTAssertNil(index.street(at(47.008, 16.0004)))
        XCTAssertNil(index.street(at(47.008045, 16.0004)))
        XCTAssertEqual(index.street(at(47.00809, 16.0004)), "B 17")
    }

    func testRejectsMismatchedDataAndTruncatedTile() throws {
        var changed = names
        changed[13] = 49
        XCTAssertNil(try reader(changed))
        XCTAssertNil(try reader(Data(names.prefix(27))))
        XCTAssertNil(try reader(Data(names.prefix(48))))
        let cut = try XCTUnwrap(reader(Data(names.dropLast())))
        XCTAssertNil(cut.street(at(47.00533, 16.0005)))
        XCTAssertEqual(cut.street(at(47.005, 15.9995)), "A Road")
    }

    func testCorruptOrUnknownRowsDoNotShiftFollowingNames() {
        let labels = ["Hauptweg", "", "B 17"]
        XCTAssertEqual(CarRoadNames.decode(payload[...], roads: raw), labels)
        XCTAssertEqual(CarRoadNames.decode(([99] + payload).dropFirst(), roads: raw), labels)
        var stale = raw
        stale[0] ^= 1
        XCTAssertNil(CarRoadNames.decode(payload[...], roads: stale))
        XCTAssertNil(CarRoadNames.decode(payload.prefix(9), roads: raw))
        var corrupt = payload
        corrupt[5] = 3
        XCTAssertNil(CarRoadNames.decode(corrupt[...], roads: raw))
        corrupt = payload
        corrupt[10] = 255
        XCTAssertNil(CarRoadNames.decode(corrupt[...], roads: raw))
        XCTAssertNil(CarRoadNames.decode(payload[...], roads: []))
    }
}
