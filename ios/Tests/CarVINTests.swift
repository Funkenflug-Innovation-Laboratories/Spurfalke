import Foundation
import XCTest
@testable import SpurfalkeKit

final class CarVINTests: XCTestCase {
    let example = "WVWZZZAUZEA500001"
    let adapter = UUID(), other = UUID()
    private var hex: String { example.utf8.map { String(format: "%02X", $0) }.joined() }
    private var direct: String { "490201" + hex }
    private var indexed: String {
        "014\r0: 49 02 01 \(hex.prefix(6))\r1:\(hex.dropFirst(6).prefix(14))\r2:\(hex.dropFirst(20))"
    }

    func testReadFramesAndModelHint() throws {
        for frame in [direct, indexed, "0902\rSEARCHING...\r\n" + direct.lowercased() + "\r>",
                      "014\r0: " + direct, indexed.replacingOccurrences(of: "\r", with: "\r\n")] {
            let value = try XCTUnwrap(CarVIN.decode(frame))
            XCTAssertEqual(value, CarVIN(example))
            XCTAssertEqual(value.masked, "•••• •••• ••••• 0001")
            XCTAssertEqual(value.suggestedModel, "golf7-variant")
        }
        XCTAssertEqual(CarVIN("WVWZZZAUZEA400001")?.suggestedModel, "golf7")
        XCTAssertNil(CarVIN("ABCD1234567890123")?.suggestedModel)
    }

    func testFiveOlderFramesMustAppearExactlyOnceInOrder() {
        var frame = "490201000000\(hex.prefix(2))"
        for i in 2...5 { frame += "\r49020\(i)\(hex.dropFirst(i * 8 - 14).prefix(8))" }
        XCTAssertEqual(CarVIN.decode(frame), CarVIN(example))
        XCTAssertNil(CarVIN.decode(frame.replacingOccurrences(of: "490204", with: "490205")))
        XCTAssertNil(CarVIN.decode(String(frame.dropLast(2))))
        XCTAssertNil(CarVIN.decode(frame + "\r" + frame))
    }

    func testRejectAmbiguousCorruptAndInvalidIdentifiers() {
        for invalid in [indexed + indexed, direct + direct, indexed.replacingOccurrences(of: "1:", with: "2:"),
                        "NO DATA", "7F0911", "490201FFFF", String(direct.dropLast()), "490202" + hex,
                        "490201" + String(repeating:"30", count:17), direct + "ZZ"] {
            XCTAssertNil(CarVIN.decode(invalid))
        }
        for invalid in ["", "WVWZZZAUZEA50000", "WVWZZZAUZEA5000019", "WVWZZZIUZEA500001",
                        "WVWZZZOUZEA500001","WVWZZZQUZEA500001","00000000000000000",
                        "WVWZZZÄUZEA500001", "WVWZZZ-UZEA500001"] { XCTAssertNil(CarVIN(invalid)) }
    }

    func testSingleReadOneRetryAndManualRestart() {
        var query = CarVINQuery()
        XCTAssertNil(query.next(at: 0))
        query.arm(adapter)
        XCTAssertEqual(query.next(at: 1), "0902")
        XCTAssertNil(query.next(at: 100))
        XCTAssertEqual(query.receive("NO DATA", from: adapter), .invalid)
        XCTAssertNil(query.next(at: 60.999))
        XCTAssertEqual(query.next(at: 61), "0902")
        XCTAssertEqual(query.receive("NO DATA", from: adapter), .invalid)
        XCTAssertNil(query.next(at: 1000))
        query.arm(adapter)
        XCTAssertEqual(query.next(at: 1001), "0902")
        XCTAssertEqual(query.receive(direct, from: adapter), .valid(CarVIN(example)!))
        XCTAssertNil(query.next(at: 2000))
    }

    func testDisableDisconnectAndAdapterChangesRejectOldReplies() {
        var query = CarVINQuery()
        query.arm(adapter)
        XCTAssertNotNil(query.next(at: 0))
        query.arm(nil)
        XCTAssertEqual(query.receive(direct, from: adapter), .stale)
        query.arm(adapter)
        XCTAssertEqual(query.receive(direct, from: adapter), .stale)
        XCTAssertNotNil(query.next(at: 10))
        XCTAssertEqual(query.receive(direct, from: other), .stale)
        XCTAssertEqual(query.receive(direct, from: adapter), .valid(CarVIN(example)!))
        XCTAssertEqual(query.receive(direct, from: adapter), .stale)
    }

    func testOnlyUniquePairMayClaimUnknownIdentifierWithoutConfirmation() throws {
        let vin = try XCTUnwrap(CarVIN(example))
        let directory = CarVINRegistry()
        func pick(_ pairs: [String:UUID], confirm: Bool = false) -> CarVINRegistry.Decision {
            directory.decision(for: vin, current: "", adapter: adapter, pairs: pairs,
                               automatic: true, maySwitch: true, confirmed: confirm)
        }
        XCTAssertEqual(pick(["":adapter]), .assign)
        XCTAssertEqual(pick(["":adapter,"second":other]), .assign)
        XCTAssertEqual(pick(["":other],confirm:true), .wrongAdapter)
        XCTAssertEqual(pick([:]), .wrongAdapter)
        XCTAssertEqual(pick(["":adapter,"second":adapter]), .confirm)
        XCTAssertEqual(pick(["":adapter,"second":adapter],confirm:true), .assign)
    }

    func testKnownVehicleSwitchRequiresMatchingAdapterEnabledOptionAndIdleTrip() throws {
        var directory = CarVINRegistry()
        let vin = try XCTUnwrap(CarVIN(example))
        XCTAssertTrue(directory.link(vin,profile:"",now:Date()))
        func pick(_ paired: UUID, auto: Bool = true, idle: Bool = true, confirm: Bool = false) -> CarVINRegistry.Decision {
            directory.decision(for:vin,current:"second",adapter:adapter,pairs:["":paired,"second":adapter],
                               automatic:auto, maySwitch:idle, confirmed:confirm)
        }
        XCTAssertEqual(pick(adapter), .select(""))
        XCTAssertEqual(pick(other), .otherProfile)
        XCTAssertEqual(pick(adapter,auto:false), .otherProfile)
        XCTAssertEqual(pick(adapter,idle:false), .blocked)
        XCTAssertEqual(pick(adapter,confirm:true), .otherProfile)
        XCTAssertEqual(directory.decision(for:vin,current:"",adapter:adapter,pairs:["":adapter,"second":adapter],
                                          automatic:false,maySwitch:false), .assign)
    }

    func testPreventOverwritingRetainOtherProfilesAndRoundTrip() throws {
        var registry = CarVINRegistry()
        let one = try XCTUnwrap(CarVIN(example)), two = try XCTUnwrap(CarVIN("WVWZZZAUZEA500002"))
        let now = Date(timeIntervalSince1970: 99)
        XCTAssertTrue(registry.link(one,profile:"",now:now))
        XCTAssertFalse(registry.link(one,profile:"other",now:now))
        XCTAssertFalse(registry.link(two,profile:"",now:now))
        XCTAssertEqual(registry.decision(for:two,current:"",adapter:adapter,pairs:["":adapter],
                                         automatic:true,maySwitch:true,confirmed:true), .differentVIN)
        XCTAssertTrue(registry.link(two,profile:"other",now:now))
        XCTAssertTrue(registry.link(one,profile:"",now:now.addingTimeInterval(60)))
        XCTAssertEqual(registry.entries[""]?.lastSeen, now.addingTimeInterval(60))
        let loaded = try JSONDecoder().decode(CarVINRegistry.self, from: JSONEncoder().encode(registry))
        XCTAssertEqual(loaded, registry)
        registry.forget("")
        XCTAssertNil(registry.entries[""])
        XCTAssertEqual(registry.entries["other"]?.vin, two)
        XCTAssertThrowsError(try JSONDecoder().decode(CarVIN.self, from: Data("\"INVALID\"".utf8)))
    }
}
