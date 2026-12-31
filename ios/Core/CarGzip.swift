import Foundation
import zlib

/// A single, bounded gzip member in a bundled map asset. zlib verifies the
/// trailer checksum. A second member or trailing garbage is never accepted.
enum CarGzip {
    static func member(in data: Data, from start: Int, to end: Int, limit: Int) -> [UInt8]? {
        guard start >= 0, end <= data.count, end > start,
              (18...8_388_608).contains(end - start) else { return nil }
        let size = data[(data.startIndex + end - 4)..<(data.startIndex + end)].reversed()
            .reduce(0) { $0 * 256 + Int($1) }
        guard size > 0, size <= limit else { return nil }
        var stream = z_stream()
        guard inflateInit2_(&stream, 31, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { inflateEnd(&stream) }
        var bytes = [UInt8](repeating: 0, count: size)
        let result = data.withUnsafeBytes { input in
            bytes.withUnsafeMutableBufferPointer { output in
                stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: UInt8.self).baseAddress! + start)
                stream.avail_in = uInt(end - start)
                stream.next_out = output.baseAddress
                stream.avail_out = uInt(size)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard result == Z_STREAM_END, stream.total_out == size, stream.avail_in == 0 else { return nil }
        return bytes
    }
}
