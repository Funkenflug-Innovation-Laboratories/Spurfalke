import Foundation
import CoreGraphics
import ImageIO

/// In-memory first page only. The original does not enter the journal or the price file.
enum CarReceiptPreview {
    static let limit = 24 * 1024 * 1024

    static func decode(_ data: Data) -> CGImage? {
        guard !data.isEmpty, data.count <= limit else { return nil }
        if data.starts(with: "%PDF-".utf8) { return pdf(data) }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              (1...50_000).contains(w), (1...50_000).contains(h), w * h <= 120_000_000 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2800,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func pdf(_ bytes: Data) -> CGImage? {
        guard let provider = CGDataProvider(data: bytes as CFData),
              let document = CGPDFDocument(provider), document.numberOfPages > 0,
              let page = document.page(at: 1) else { return nil }
        let box = page.getBoxRect(.cropBox)
        guard box.width.isFinite, box.height.isFinite, box.width >= 1, box.height >= 1 else { return nil }
        let scale = 2400 / max(box.width, box.height)
        let sideways = page.rotationAngle % 180 != 0
        let width = max(1, Int(((sideways ? box.height : box.width) * scale).rounded()))
        let height = max(1, Int(((sideways ? box.width : box.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let frame = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(frame)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: frame, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}
