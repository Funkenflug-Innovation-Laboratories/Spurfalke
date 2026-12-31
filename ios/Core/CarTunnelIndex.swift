import Foundation

/// Local OpenStreetMap tunnel geometry. Route names and the mere absence of
/// GPS are never evidence that a long tunnel is present.
struct CarTunnelIndex: Sendable {
    private struct Extract: Decodable {
        let ways: [[Int]]
    }
    private struct Edge: Sendable {
        let x, y, dx, dy: Double
        let oneWay: Bool

        func matches(x: Double, y: Double, east: Double, north: Double) -> Bool {
            let squared = dx * dx + dy * dy
            guard squared > 0 else { return false }
            let dot = dx * east + dy * north
            guard (!oneWay || dot > 0), dot * dot >= 0.92 * 0.92 * squared else { return false }
            let along = ((x - self.x) * dx + (y - self.y) * dy) / squared
            let t = min(1, max(0, along))
            guard (along - t) * (along - t) * squared <= 4 else { return false }
            let a = x - self.x - t * dx, b = y - self.y - t * dy
            return a * a + b * b <= 12 * 12
        }
    }

    // Local metric grid for Austria. Only used for a narrow match corridor.
    private static let xScale = 111_195 * cos(47.5 * Double.pi / 180)
    private static let yScale = 111_195.0
    private static let side = 400.0
    private let tiles: [Int: [Edge]]

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count < 5_000_000 else { return nil }
        self.init(data: data)
    }

    init?(data: Data) {
        guard let extract = try? JSONDecoder().decode(Extract.self, from: data) else { return nil }
        var grid = [Int: [Edge]]()
        for row in extract.ways {
            guard row.count >= 6, row.count.isMultiple(of: 2), row[1] == 0 || row[1] == 1 else { return nil }
            var previous: (x: Double, y: Double)?
            for i in stride(from: 2, to: row.count, by: 2) {
                let lat = Double(row[i]) / 1e6, lon = Double(row[i + 1]) / 1e6
                guard (45...51).contains(lat), (8...19).contains(lon) else { return nil }
                let x = lon * Self.xScale, y = lat * Self.yScale
                if let p = previous {
                    let edge = Edge(x: p.x, y: p.y, dx: x - p.x, dy: y - p.y, oneWay: row[1] == 1)
                    guard abs(edge.dx) <= 10_000, abs(edge.dy) <= 10_000 else { return nil }
                    let columns = Int((min(x, p.x) - 12) / Self.side)...Int((max(x, p.x) + 12) / Self.side)
                    let rows = Int((min(y, p.y) - 12) / Self.side)...Int((max(y, p.y) + 12) / Self.side)
                    for a in columns {
                        for b in rows { grid[a * 100_000 + b, default: []].append(edge) }
                    }
                }
                previous = (x, y)
            }
        }
        guard !grid.isEmpty else { return nil }
        tiles = grid
    }

    /// Follow the first continuous tunnel beginning within 150 m. Crossing
    /// another road, a gap between bores or an unconfirmed turn ends coverage.
    func coverage(on path: CarRouteMotion.Path) -> Double? {
        var last: Double?
        var metres = 0.0
        while metres <= 62_500 {
            if last == nil && metres >= 150 { return nil }
            let sample = path.sample(at: metres)
            let x = sample.point.longitude * Self.xScale, y = sample.point.latitude * Self.yScale
            let key = Int(x / Self.side) * 100_000 + Int(y / Self.side)
            let angle = sample.heading * .pi / 180
            let east = sin(angle), north = cos(angle)
            if tiles[key]?.contains(where: { $0.matches(x: x, y: y, east: east, north: north) }) == true {
                last = metres
            } else if last != nil {
                break
            }
            if metres >= path.length { break }
            metres = min(path.length, metres + 8)
        }
        return last
    }
}
