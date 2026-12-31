import Foundation
import zlib

/// SFN1 refers to SFL1 segments by tile and row. Both caches run on the limit queue.
/// A different road geometry must never inherit names from another extract.
final class CarRoadNames {
    let stamp: String
    private let limits: CarLimits
    private let data: Data
    private let count: Int
    private var cache = [Int: [String]]()
    private var recent = [Int]()

    init?(url: URL, limits: CarLimits) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count >= 28,
              data.prefix(4) == Data("SFN1".utf8),
              String(decoding: data[4..<14], as: UTF8.self) == limits.stamp else { return nil }
        let count = CarLimits.integer(data, 24)
        guard count > 0, count <= (data.count - 28) / 12 else { return nil }
        self.data = data
        self.limits = limits
        self.count = count
        stamp = String(decoding: data[14..<24], as: UTF8.self)
    }

    private func read(_ key: Int, roads: [UInt8]) -> [String] {
        var low = 0, high = count - 1
        while low <= high {
            let mid = (low + high) / 2, pos = 28 + mid * 12
            let candidate = CarLimits.integer(data, pos)
            if candidate < key { low = mid + 1; continue }
            if candidate > key { high = mid - 1; continue }
            let start = CarLimits.integer(data, pos + 4)
            let size = CarLimits.integer(data, pos + 8)
            guard size > 0, start >= 28 + count * 12, start + size <= data.count else { return [] }
            var buffer = [UInt8](repeating: 0, count: 524_288)
            var length = uLongf(buffer.count)
            let result = data.withUnsafeBytes { bytes in
                uncompress(&buffer, &length, bytes.bindMemory(to: UInt8.self).baseAddress! + start, uLong(size))
            }
            guard result == Z_OK, length <= uLongf(buffer.count) else { return [] }
            return Self.decode(buffer.prefix(Int(length)), roads: roads) ?? []
        }
        return []
    }

    static func decode(_ payload: ArraySlice<UInt8>, roads: [UInt8]) -> [String]? {
        let start = payload.startIndex
        let rows = roads.count / 10
        guard rows > 0, rows <= 26_214, roads.count.isMultiple(of: 10),
              payload.count > 4 + rows * 2 else { return nil }
        let fingerprint = roads.withUnsafeBufferPointer { crc32(0, $0.baseAddress, uInt($0.count)) }
        guard payload.prefix(4).reduce(uLong(0), { $0 * 256 + uLong($1) }) == fingerprint else { return nil }
        var labels = [""]
        for field in payload.dropFirst(4 + rows * 2).split(separator: 0, omittingEmptySubsequences: false) {
            guard labels.count <= rows, (1...256).contains(field.count),
                  let name = String(bytes: field, encoding: .utf8),
                  name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            labels.append(name)
        }
        var result = [String]()
        result.reserveCapacity(rows)
        for i in 0..<rows {
            let pos = start + 4 + 2 * i
            let index = 256 * Int(payload[pos]) + Int(payload[pos + 1])
            guard index < labels.count else { return nil }
            result.append(labels[index])
        }
        return result
    }

    private func names(_ key: Int, roads: [UInt8]) -> [String] {
        recent.removeAll { $0 == key }
        recent.append(key)
        if let names = cache[key] { return names }
        if recent.count > 16 { cache.removeValue(forKey: recent.removeFirst()) }
        let decoded = read(key, roads: roads)
        cache[key] = decoded
        return decoded
    }

    /// Nearest segment within 22 m, including unnamed roads. Near a crossing or
    /// between two equally plausible streets, suppress the label until unambiguous.
    func street(_ fix: Fix) -> String? {
        guard fix.usable(at: fix.time), fix.accuracy <= 25 else { return nil }
        let cx = Int(floor(fix.longitude * 100)), cy = Int(floor(fix.latitude * 100))
        let scale = 0.111195 * cos(fix.latitude * .pi / 180)
        var nearest = Double.infinity, other = Double.infinity
        var name = ""
        for i in cy-1...cy+1 {
            for j in cx-1...cx+1 {
                let roads = limits.tile(i, j)
                guard !roads.isEmpty else { continue }
                let labels = names(i << 16 | (j & 0xFFFF), roads: roads)
                let lat = fix.latitude * 1e6 - Double(i * 10000)
                let lon = fix.longitude * 1e6 - Double(j * 10000)
                func short(_ pos: Int) -> Double {
                    Double(Int16(bitPattern: UInt16(roads[pos]) << 8 | UInt16(roads[pos + 1])))
                }
                for n in stride(from: 0, to: roads.count, by: 10) {
                    let x = (short(n + 2) - lon) * scale, y = (short(n) - lat) * 0.111195
                    let endX = (short(n + 6) - lon) * scale, endY = (short(n + 4) - lat) * 0.111195
                    if min(x, endX) > 24 || max(x, endX) < -24 || min(y, endY) > 24 || max(y, endY) < -24 { continue }
                    let dx = endX - x, dy = endY - y
                    let t = min(1, max(0, -(x * dx + y * dy) / max(1e-12, dx * dx + dy * dy)))
                    let distance = hypot(x + t * dx, y + t * dy)
                    let label = labels.isEmpty ? "" : labels[n / 10]
                    if distance < nearest {
                        if label != name { other = nearest }
                        name = label
                        nearest = distance
                    } else if label != name { other = min(distance, other) }
                }
            }
        }
        return nearest < 22 && other - nearest >= 2 && !name.isEmpty ? name : nil
    }
}
