import Foundation

/// Directed incoming lanes and outgoing ramps from the CAR offline extract.
/// Matching always uses the route geometry, never the phone's GPS position.
struct CarLaneIndex: Sendable {
    typealias Point = CarRouteMotion.Point
    private struct Node: Equatable, Sendable {
        let lat, lon: Int

        init?(_ lat: Int, _ lon: Int) {
            guard (45_000_000...51_000_000).contains(lat), (8_000_000...19_000_000).contains(lon) else { return nil }
            self.lat = lat
            self.lon = lon
        }
        init?(_ p: Point) {
            guard (45...51).contains(p.latitude), (8...19).contains(p.longitude) else { return nil }
            self.init(Int((p.latitude * 1e6).rounded()), Int((p.longitude * 1e6).rounded()))
        }
        // Even at the northern boundary a cell is wider than the 12 m
        // ambiguity check. Scanning the adjacent cells is therefore enough.
        var cell: Int { lat / 200 * 1_000_000 + lon / 200 }
        func near(_ other: Node) -> Bool { abs(lat - other.lat) <= 1 && abs(lon - other.lon) <= 1 }
        func metres(to other: Node) -> Double {
            hypot(Double(lon - other.lon) * cos(Double(lat) * .pi / 180e6), Double(lat - other.lat)) * 0.111195
        }
    }
    private struct Edge: Sendable {
        let junction, other: Node
        let ramp, fast: Bool
        let value: String

        // Apple sometimes samples the same straight road at different intervals.
        // Check the wider neighbourhood for competing ramps with the same
        // heading. Only a unique match within 4 m can be shown.
        func aligned(at joint: Node, toward end: Node) -> Bool {
            guard joint.metres(to: junction) <= 12 else { return false }
            let x = cos(Double(joint.lat) * .pi / 180e6) * 0.111195
            let y = 0.111195
            let a = Double(other.lon - junction.lon) * x, b = Double(other.lat - junction.lat) * y
            let c = Double(end.lon - joint.lon) * x, d = Double(end.lat - joint.lat) * y
            let u = hypot(a, b), v = hypot(c, d)
            return min(u, v) >= 8 && a * c + b * d >= 0.99027 * u * v
        }
    }

    private let cells: [Int: [Edge]]
    let date: String
    let count: Int

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        self.init(gzip: data)
    }

    init?(gzip: Data) {
        guard let bytes = CarGzip.member(in: gzip, from: 0, to: gzip.count, limit: 8 * 1024 * 1024),
              let text = String(bytes: bytes, encoding: .utf8) else { return nil }
        self.init(text: text)
    }

    init?(text: String) {
        let lines = text.split(separator: "\n")
        guard let first = lines.first else { return nil }
        let header = first.split(separator: " ")
        guard header.count == 2, header[0].utf8.count == 10,
              header[0].enumerated().allSatisfy({ i, c in i == 4 || i == 7 ? c == "-" : c.isASCII && c.isNumber }),
              let n = Int(header[1]), (1...100_000).contains(n), n == lines.count - 1 else { return nil }
        var grid = [Int: [Edge]]()
        for line in lines.dropFirst() {
            let p = line.split(separator: " ", maxSplits: 6)
            guard p.count == 7, p[0] == "L" || p[0] == "E", p[5] == "0" || p[5] == "1",
                  let a = Int(p[1]), let b = Int(p[2]), let c = Int(p[3]), let d = Int(p[4]),
                  let from = Node(a, b), let to = Node(c, d), from != to,
                  !p[6].isEmpty, p[6].utf8.count <= 1024 else { return nil }
            let ramp = p[0] == "E"
            let edge = Edge(junction: ramp ? from : to, other: ramp ? to : from,
                            ramp: ramp, fast: p[5] == "1", value: String(p[6]))
            grid[edge.junction.cell, default: []].append(edge)
        }
        date = String(header[0])
        count = n
        cells = grid
    }

    private func find(_ joint: Node, _ end: Node, ramp: Bool, allowAligned: Bool) -> Edge? {
        var exact = [Edge](), aligned = [Edge]()
        for x in -1...1 {
            for y in -1...1 {
                guard let group = cells[joint.cell + x * 1_000_000 + y] else { continue }
                for edge in group where edge.ramp == ramp {
                    if edge.junction.near(joint), edge.other.near(end) {
                        exact.append(edge)
                    } else if allowAligned && edge.aligned(at: joint, toward: end) {
                        aligned.append(edge)
                    }
                }
            }
        }
        let matches = exact.isEmpty ? aligned : exact
        guard let first = matches.first, joint.metres(to: first.junction) <= 4, matches.allSatisfy({
            $0.value == first.value && $0.fast == first.fast && $0.junction.near(first.junction)
        }) else { return nil }
        return first
    }

    func signs(before: Point, at: Point, after: Point, instruction: String) -> CarLaneAdvice {
        guard let joint = Node(at), let previous = Node(before), let next = Node(after),
              previous != joint, next != joint else { return .empty }
        let action = CarLaneAdvice.Action(instruction)
        guard !action.excluded else { return .empty }
        let approach = find(joint, previous, ramp: false, allowAligned: true)
        let ramp = find(joint, next, ramp: true, allowAligned: action.explicitExit)
        if let ramp, !action.consistent(with: ramp.value) { return .empty }
        if let left = approach, let right = ramp, !left.junction.near(right.junction) {
            return CarLaneAdvice(exit: right.value)
        }
        let arrows = approach.map { CarLaneAdvice.arrows($0.value, action: action, ramp: ramp != nil) } ?? []
        return CarLaneAdvice(exit: ramp?.value, arrows: arrows, fast: approach?.fast == true)
    }
}
