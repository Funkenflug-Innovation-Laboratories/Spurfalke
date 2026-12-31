import XCTest
import CoreGraphics
import ImageIO
@testable import SpurfalkeKit

final class CarReceiptPreviewTests: XCTestCase {
    private let server = CarPaperServer("https://example.invalid/a/")!
    private var ref: CarPaperRef { .init(server: server.id, document: 171) }

    private func reader(_ fetch: @escaping (URL) async throws -> Data) -> CarPaperReader {
        var map = CarPaperTags()
        XCTAssertTrue(map.assign(.init(id: 7, name: "Blau"), server: server.id, profile: ""))
        XCTAssertTrue(map.assign(.init(id: 9, name: "Rot"), server: server.id, profile: "B"))
        return CarPaperReader(server: server, assignments: map, profile: "", fetch: fetch)
    }

    private func pdf() throws -> Data {
        let bytes = try XCTUnwrap(CFDataCreateMutable(nil, 0))
        let consumer = try XCTUnwrap(CGDataConsumer(data: bytes))
        var bounds = CGRect(x: 0, y: 0, width: 120, height: 240)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &bounds, nil))
        context.beginPDFPage(nil)
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 5, y: 115, width: 110, height: 10))
        context.endPDFPage()
        context.closePDF()
        return bytes as Data
    }

    func testPageUsesAspectRatioAnd2400PixelLimit() throws {
        let page = try XCTUnwrap(CarReceiptPreview.decode(try pdf()))
        XCTAssertEqual(page.width, 1200)
        XCTAssertEqual(page.height, 2400)
    }

    func testRasterDownsamplingUses2800PixelLimit() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 3500, height: 700, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 3500, height: 700))
        let bytes = try XCTUnwrap(CFDataCreateMutable(nil, 0))
        let target = try XCTUnwrap(CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(target, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(target))
        let result = try XCTUnwrap(CarReceiptPreview.decode(bytes as Data))
        XCTAssertLessThanOrEqual(result.width, 2800)
        XCTAssertEqual(Double(result.width) / Double(result.height), 5, accuracy: 0.02)
    }

    func testUnreadableAndOversizedDataFailClosed() {
        for data in [Data(), Data("not an image".utf8), Data("%PDF-1.6".utf8),
                     Data(repeating: 0, count: CarReceiptPreview.limit + 1)] {
            XCTAssertNil(CarReceiptPreview.decode(data))
        }
        XCTAssertEqual(CarReceiptPreview.limit, 24 * 1024 * 1024)
    }

    func testPreviewURLsRetainHTTPSPrefixAndValidateID() {
        XCTAssertEqual(server.preview(171)?.absoluteString, "https://example.invalid/a/api/documents/171/preview/")
        XCTAssertEqual(server.metadata(171)?.lastPathComponent, "171")
        XCTAssertNil(server.preview(0))
        XCTAssertNil(server.metadata(-1))
    }

    func testVehicleCheckedBeforeOpeningPicture() async throws {
        var requests = [URL]()
        let expected = try pdf()
        let client = reader { url in
            requests.append(url)
            if url == self.server.metadata(171) { return Data(#"{"id":171,"tags":[7]}"#.utf8) }
            return expected
        }
        let bytes = try await client.picture(ref, archive: false, foreign: [])
        XCTAssertEqual(bytes, expected)
        XCTAssertEqual(requests, [try XCTUnwrap(server.metadata(171)), try XCTUnwrap(server.preview(171))])
    }

    func testOtherProfileOrServerCannotRequestEvenMetadata() async {
        let client = reader { _ in XCTFail("No request expected"); return Data() }
        for item in [ref, CarPaperRef(server: "different", document: 171), CarPaperRef(server: server.id, document: 0)] {
            do {
                _ = try await client.picture(item, archive: true, foreign: [ref])
                XCTFail()
            } catch { XCTAssertEqual(error as? CarPaperError, .changed) }
        }
    }

    func testForeignMissingAndChangedTagsNeverLoadPixels() async {
        for input in [#"{"id":171,"tags":[7,9]}"#, #"{"id":171}"#, #"{"id":170,"tags":[7]}"#] {
            for archive in [true, false] {
                let client = reader { url in
                    XCTAssertEqual(url, self.server.metadata(171))
                    return Data(input.utf8)
                }
                do { _ = try await client.picture(ref, archive: archive, foreign: []); XCTFail(input) }
                catch { XCTAssertEqual(error as? CarPaperError, .changed) }
            }
        }
    }

    func testUntaggedImageOnlyAvailableInThePriceArchive() async throws {
        var previews = 0
        let client = reader { url in
            if url == self.server.metadata(171) { return Data(#"{"id":171,"tags":[]}"#.utf8) }
            previews += 1
            return Data([0, 1])
        }
        do { _ = try await client.picture(ref, archive: false, foreign: []); XCTFail() }
        catch { XCTAssertEqual(error as? CarPaperError, .changed) }
        XCTAssertEqual(previews, 0)
        let data = try await client.picture(ref, archive: true, foreign: [])
        XCTAssertEqual(data, Data([0, 1]))
        XCTAssertEqual(previews, 1)
    }
}
