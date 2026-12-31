import XCTest
@testable import SpurfalkeKit

final class CarFaultTests: XCTestCase {
    func testMode03ExamplesFromRelease25() {
        XCTAssertEqual(CarFaults.decode("43 02 03 01 04 20"), ["P0301", "P0420"])
        XCTAssertEqual(CarFaults.decode("43000000000000"), [])
        XCTAssertNil(CarFaults.decode("NO DATA"))
        XCTAssertEqual(CarFaults.decode("00A\r0:430403010302\r1:03030304"), ["P0301", "P0302", "P0303", "P0304"])
    }

    func testMultipleControllersPaddingAndDuplicatesInOrder() {
        let reply = "03\rSEARCHING...\r\n43 03 01 00 00 04 20\r\n43 02 04 20 01 71\r\n4300\r>"
        XCTAssertEqual(CarFaults.decode(reply), ["P0301", "P0420", "P0171"])
        XCTAssertEqual(CarFaults.decode("43 00\r>"), [])
        XCTAssertEqual(CarFaults.decode("43 00 00"), [])
        XCTAssertEqual(CarFaults.decode("43 01 00 01>430302"), ["P0001"])
    }

    func testAllFamiliesAndLowercaseHex() {
        XCTAssertEqual(CarFaults.decode("43\t3fff 4000 8abc ffff"), ["P3FFF", "C0000", "B0ABC", "U3FFF"])
        for (code, prefix) in [("P2000","Antrieb"), ("U0111","Kommunikation"), ("B1212","Karosserie"), ("C0200","Fahrwerk")] {
            XCTAssertEqual(CarFaults.meaning(code), prefix + " · Herstellerunterlagen prüfen")
        }
    }

    func testDescriptions() {
        for n in 1...9 {
            XCTAssertEqual(CarFaults.meaning("P030\(n)"), "Verbrennungsaussetzer an Zylinder \(n)")
        }
        for code in ["P0300","P0171","P0172","P0420","P0401","P0101","P0299","P0562","P0118"] {
            XCTAssertFalse(CarFaults.meaning(code).contains("Herstellerunterlagen"))
        }
        XCTAssertEqual(CarFaults.meaning("P0420"), "Katalysatorwirkung unter Schwelle, Bank 1")
    }

    func testNoFalseClearOnCorruptOrPartialReplies() {
        for invalid in ["", "03\r>", "43", "430", "4302", "43020301", "4300000X", "43+001",
                        "7F 03 11", "41030000", "4300\r4302", "00A\r0:430000", "0:430000\r2:0000"] {
            XCTAssertNil(CarFaults.decode(invalid), invalid)
        }
    }

    func testRequiresFreshOBDDataAndOnlySendsOnce() {
        for last: Double? in [nil, 15, 31] {
            var scan = CarFaultScan.start(lastSample: last, now: 30)
            XCTAssertEqual(scan, .unavailable)
            XCTAssertNil(scan.nextRequest(at: 30))
        }
        var scan = CarFaultScan.start(lastSample: 15.01, now: 30)
        XCTAssertEqual(scan.nextRequest(at: 31), "03")
        XCTAssertNil(scan.nextRequest(at: 32))
        scan.receive("43010303", at: 33)
        XCTAssertEqual(scan, .result(["P0303"]))
        XCTAssertNil(scan.nextRequest(at: 34))
        scan.disconnected()
        XCTAssertEqual(scan, .unavailable)
    }

    func testQueueTimeoutLateReplyAndDisconnect() {
        var scan = CarFaultScan.start(lastSample: 10, now: 10)
        XCTAssertNil(scan.nextRequest(at: 18))
        XCTAssertEqual(scan, .timeout)
        scan = .queued(20)
        XCTAssertEqual(scan.nextRequest(at: 27.9), "03")
        scan.receive("4300", at: 36)
        XCTAssertEqual(scan, .timeout)
        scan = .reading(40)
        scan.disconnected()
        scan.receive("4300", at: 41)
        XCTAssertEqual(scan, .timeout)
    }

    func testDismissAndReopenDropsPreviousReply() {
        var scan = CarFaultScan.closed
        XCTAssertNil(scan.nextRequest(at: 1))
        scan.receive("4300", at: 2)
        XCTAssertEqual(scan, .closed)
        scan = .start(lastSample: 1, now: 3)
        scan.receive("4300", at: 4)
        XCTAssertEqual(scan, .queued(3))
        XCTAssertEqual(scan.nextRequest(at: 4), "03")
        scan.receive("NO DATA\r>", at: 5)
        XCTAssertEqual(scan, .ambiguous)
    }
}
