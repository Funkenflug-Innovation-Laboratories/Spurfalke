import Foundation
import zlib

/// Read the SFL1 index built by tools/limits.py. A nil result is deliberately
/// preferable to displaying an ambiguous limit from a parallel street.
final class CarLimits {
    private let file: Data
    private let count: Int
    private var cache = [Int: [UInt8]]()
    private var recent = [Int]()
    let stamp: String

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count >= 18,
              data.prefix(4) == Data("SFL1".utf8) else { return nil }
        let count = Self.integer(data, 14)
        guard count > 0, count <= (data.count - 18) / 12 else { return nil }
        self.count = count
        file = data
        stamp = String(decoding: data[4..<14], as: UTF8.self)
    }
    static func integer(_ data: Data, _ n: Int) -> Int {
        data[n..<(n + 4)].reduce(0) { $0 * 256 + Int($1) }
    }
    func tile(_ i: Int, _ j: Int) -> [UInt8] {
        let key = i << 16 | (j & 0xFFFF)
        if let bytes = cache[key] {
            recent.removeAll { $0 == key }
            recent.append(key)
            return bytes
        }
        var lo = 0, hi = count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2, pos = 18 + mid * 12
            let k = Self.integer(file, pos)
            if k < key { lo = mid + 1; continue }
            if k > key { hi = mid - 1; continue }
            let start = Self.integer(file, pos + 4), size = Self.integer(file, pos + 8)
            guard size > 0, start >= 18 + 12 * count, start + size <= file.count else { return [] }
            var buffer = [UInt8](repeating: 0, count: 256 * 1024)
            var length = uLongf(buffer.count)
            let result = file.withUnsafeBytes { bytes in
                uncompress(&buffer, &length, bytes.bindMemory(to: UInt8.self).baseAddress! + start, uLong(size))
            }
            guard result == Z_OK, length.isMultiple(of: 10) else { return [] }
            let rows = Array(buffer.prefix(Int(length)))
            cache[key] = rows
            recent.append(key)
            if recent.count > 16 { cache.removeValue(forKey: recent.removeFirst()) }
            return rows
        }
        return []
    }

    struct Road {
        let x, y, endX, endY: Double
        let major: Bool
    }

    // Reuse the indexed road centre lines for a network-free local preview.
    // No names, road classes, or routing restrictions are encoded here.
    func roads(around fix: Fix) -> [Road] {
        guard fix.usable(at: fix.time) else { return [] }
        let scale = cos(fix.latitude * .pi / 180)
        let cy = Int(floor(fix.latitude * 100)), cx = Int(floor(fix.longitude * 100))
        var roads = [Road]()
        for i in cy-2...cy+2 {
            for j in cx-2...cx+2 {
                let bytes = tile(i, j)
                let lat = fix.latitude * 1e6 - Double(i * 10000)
                let lon = fix.longitude * 1e6 - Double(j * 10000)
                func short(_ pos: Int) -> Double {
                    Double(Int16(bitPattern: UInt16(bytes[pos]) << 8 | UInt16(bytes[pos+1])))
                }
                for n in stride(from: 0, to: bytes.count, by: 10) {
                    let y = (lat - short(n)) * 0.111195, x = (short(n+2) - lon) * scale * 0.111195
                    let endY = (lat - short(n+4)) * 0.111195, endX = (short(n+6) - lon) * scale * 0.111195
                    if min(x, endX) > 950 || max(x, endX) < -950 || min(y, endY) > 950 || max(y, endY) < -950 { continue }
                    roads.append(Road(x: x, y: y, endX: endX, endY: endY, major: max(bytes[n+8], bytes[n+9]) >= 50))
                }
            }
        }
        return roads
    }

    func lookup(_ fix: Fix, course: Double?) -> Int? {
        guard fix.usable(at: fix.time), fix.accuracy <= 18 else { return nil }
        return lookup(latitude: fix.latitude, longitude: fix.longitude, accuracy: fix.accuracy,
                      course: fix.kmh >= 5 ? course : nil)
    }

    // Used only to cap the display-only fallback. This does not update the
    // speed sign, which continues to require a recent measured position.
    func lookup(_ estimate: CarRouteMotion.Estimate) -> Int? {
        lookup(latitude: estimate.point.latitude, longitude: estimate.point.longitude,
               accuracy: 5, course: estimate.heading)
    }

    private func lookup(latitude: Double, longitude: Double, accuracy: Double, course: Double?) -> Int? {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        let scale = cos(latitude * .pi / 180)
        let cy = Int(floor(latitude * 100)), cx = Int(floor(longitude * 100))
        let direction = course.flatMap { (0..<360).contains($0) ? $0 * .pi / 180 : nil }
        var best = min(15, max(7, accuracy + 4)), other = Double.infinity
        var limit: Int?
        for i in cy-1...cy+1 {
            for j in cx-1...cx+1 {
                let bytes = tile(i, j)
                let lat = latitude * 1e6 - Double(i * 10000)
                let lon = longitude * 1e6 - Double(j * 10000)
                func short(_ at: Int) -> Double {
                    Double(Int16(bitPattern: UInt16(bytes[at]) << 8 | UInt16(bytes[at + 1])))
                }
                for n in stride(from: 0, to: bytes.count, by: 10) {
                    let y = (short(n) - lat) * 0.111195, x = (short(n + 2) - lon) * scale * 0.111195
                    let dy = (short(n + 4) - lat) * 0.111195 - y, dx = (short(n + 6) - lon) * scale * 0.111195 - x
                    let squared = dx * dx + dy * dy
                    guard squared >= 0.01 else { continue }
                    let fraction = min(1, max(0, -(x * dx + y * dy) / squared))
                    let distance = hypot(x + fraction * dx, y + fraction * dy)
                    if distance > best + 5 { continue }
                    let f = Int(bytes[n + 8]), b = Int(bytes[n + 9])
                    let value: Int
                    if let direction {
                        let parallel = (sin(direction) * dx + cos(direction) * dy) / sqrt(squared)
                        guard abs(parallel) >= 0.77 else { continue }
                        value = parallel > 0 ? f : b
                    } else { value = f == b ? f : 0 }
                    if distance < best {
                        if limit != nil && value != limit { other = best }
                        limit = value
                        best = distance
                    } else if value != limit { other = min(distance, other) }
                }
            }
        }
        guard let limit, (5...150).contains(limit),
              other - best >= max(3, min(5, accuracy * 0.5)) else { return nil }
        return limit
    }
}
