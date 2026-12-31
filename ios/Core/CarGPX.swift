import Foundation

/// A route or one continuous track segment. Never bridge two segments of a track.
struct CarGPX {
    typealias Point = CarRouteMotion.Point
    static let byteLimit = 12 * 1_024 * 1_024
    enum Problem: Error { case invalid, oversized, tooManyPoints, tooManyStages }
    let isRoute: Bool
    let points: [Point]
    let metres: Double
    let anchors: [Point]

    // Same metre scale as LocalRoute.distance. Use the short arc across the date line.
    private static func distance(_ a: Point, _ b: Point) -> Double {
        let east = a.longitudeDelta(to: b) * cos((a.latitude + b.latitude) * .pi / 360)
        return 111_195 * hypot(a.latitude - b.latitude, east)
    }

    var label: String {
        let km = String(format: "%.1f", locale: Locale(identifier: "de_AT"), metres / 1_000)
        return "\(isRoute ? "Route" : "Track") · \(km) km · \(points.count) Punkte"
    }

    /// Keep a nearby final destination on a round trip, even when it equals the start.
    func targets(from start: Point, reversed: Bool) -> [Point] {
        var ordered = reversed ? Array(anchors.reversed()) : anchors
        if let first = ordered.first, Self.distance(start, first) < 35 { ordered.removeFirst() }
        return ordered
    }

    private init(isRoute: Bool, points: [Point], distances: [Double]) {
        self.isRoute = isRoute
        self.points = points
        let last = points.count - 1
        metres = distances[last]
        if isRoute && points.count <= 13 {
            anchors = points
            return
        }

        // GpxTour uses distance along the track, so retracing a road keeps its turnaround.
        var indices = [0, last]
        if last > 1, Self.distance(points[0], points[last]) < 35 {
            let half = distances[last] / 2
            var middle = 1
            for i in 2..<last where abs(distances[i] - half) < abs(distances[middle] - half) {
                middle = i
            }
            indices.insert(middle, at: 1)
        }
        while indices.count < min(13, points.count) {
            var deviation = 0.0, candidate: Int?
            for (start, end) in zip(indices, indices.dropFirst()) {
                let a = points[start], b = points[end]
                let scale = cos(a.latitude * .pi / 180)
                for i in (start + 1)..<end {
                    let ratio = (distances[i] - distances[start]) / (distances[end] - distances[start])
                    let dx = a.longitudeDelta(to: points[i]) - ratio * a.longitudeDelta(to: b)
                    let dy = points[i].latitude - a.latitude - ratio * (b.latitude - a.latitude)
                    let error = 111_200 * hypot(dx * scale, dy)
                    if error > deviation { deviation = error; candidate = i }
                }
            }
            guard let candidate, isRoute || deviation >= 25 || indices.count <= 2 else { break }
            indices.append(candidate)
            indices.sort()
        }
        anchors = indices.map { points[$0] }
    }

    static func read(_ url: URL) throws -> [CarGPX] {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = Data()
        while let block = try file.read(upToCount: 16_384), !block.isEmpty {
            guard data.count + block.count <= byteLimit else { throw Problem.oversized }
            data.append(block)
        }
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> [CarGPX] {
        guard data.count <= byteLimit else { throw Problem.oversized }
        // Check the whole document, including declarations before the first element.
        // UTF-16 uses a BOM. For byte-oriented GPX, disallow embedded NULs.
        let utf16 = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff])
        if utf16 {
            guard let text = String(data: data, encoding: .utf16), !text.contains("<!DOCTYPE"),
                  !text.utf8.contains(0) else { throw Problem.invalid }
        } else {
            guard !data.contains(0), data.range(of: Data("<!DOCTYPE".utf8)) == nil else { throw Problem.invalid }
        }
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = reader
        let succeeded = parser.parse()
        if let problem = reader.problem { throw problem }
        guard succeeded, parser.parserError == nil, reader.stack.isEmpty, !reader.items.isEmpty else {
            throw Problem.invalid
        }
        return reader.items
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var problem: Problem?
        var items = [CarGPX]()
        var stack = [String]()
        private var count = 0
        private var points = [Point]()
        private var distances = [Double]()

        private func reject(_ parser: XMLParser, _ reason: Problem) {
            if problem == nil { problem = reason }
            parser.abortParsing()
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            guard problem == nil else { return }
            guard stack.count < 48, !stack.isEmpty || name == "gpx" else { reject(parser, .invalid); return }
            stack.append(name)
            guard stack == ["gpx", "rte", "rtept"] || stack == ["gpx", "trk", "trkseg", "trkpt"] else { return }
            count += 1
            guard count <= 100_000 else { reject(parser, .tooManyPoints); return }
            guard let lat = Double((attributes["lat"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)),
                  let lon = Double((attributes["lon"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)),
                  (-90...90).contains(lat), (-180...180).contains(lon) else { reject(parser, .invalid); return }
            let point = Point(latitude: lat, longitude: lon)
            let step = points.last.map { CarGPX.distance($0, point) } ?? 0
            if !points.isEmpty && step < 1 { return }
            distances.append((distances.last ?? 0) + step)
            points.append(point)
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard problem == nil, stack.last == name else { return }
            defer { stack.removeLast() }
            guard stack == ["gpx", "rte"] || stack == ["gpx", "trk", "trkseg"] else { return }
            defer { points = []; distances = [] }
            guard points.count > 1 else { return }
            guard items.count < 100 else { reject(parser, .tooManyStages); return }
            items.append(CarGPX(isRoute: name == "rte", points: points, distances: distances))
        }
    }
}

/// Each leg has its own guidance. Matching only that leg prevents an immediate
/// arrival on loops and stops a recalculation from discarding later waypoints.
struct CarTour<Leg> {
    let targets: [CarGPX.Point]
    private(set) var legs: [Leg]
    private(set) var index = 0
    private var lengths: [Double]
    var target: CarGPX.Point { targets[index] }
    var current: Leg { legs[index] }
    var next: ArraySlice<Leg> { legs.dropFirst(index + 1) }
    var final: Bool { index == legs.count - 1 }
    var status: String { "GPX · Abschnitt \(index + 1) von \(legs.count)" }

    init?(targets: [CarGPX.Point], legs: [Leg], lengths: [Double]) {
        guard (1...13).contains(targets.count), targets.count == legs.count, lengths.count == legs.count,
              lengths.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
        self.targets = targets
        self.legs = legs
        self.lengths = lengths
    }

    mutating func replaceCurrent(_ leg: Leg, length: Double) {
        guard length.isFinite, length > 0 else { return }
        legs[index] = leg
        lengths[index] = length
    }

    @discardableResult mutating func advance() -> Bool {
        guard !final else { return false }
        index += 1
        return true
    }

    func progress(_ fraction: Double) -> Double {
        let completed = lengths.prefix(index).reduce(0, +)
        return (completed + max(0, min(1, fraction)) * lengths[index]) / lengths.reduce(0, +)
    }
}
