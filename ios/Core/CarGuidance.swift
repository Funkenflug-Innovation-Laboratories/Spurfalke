import Foundation

/// A route is made of measured geometry and manoeuvre boundaries. The nearest
/// segment, not a circle around a junction, determines which turn is ahead.
struct CarGuidance {
    typealias Point = CarRouteMotion.Point
    struct Step {
        let points: [Point]
        let instructions: String
    }
    private struct Turn {
        let vertex: Int
        let text: String
    }
    struct Match {
        let projection: Point
        let segment: Int
        let gap, travelled, remaining, metres: Double
        let next: Int
        let action: String
        let destination: Bool
        let subsequent: String?
        let subsequentMetres: Int
        var arrived: Bool { destination && remaining < 25 && gap < 30 }
        func offRoute(accuracy: Double) -> Bool { gap > max(32, 2 * accuracy + 7) }

        func progress(estimatedMetres: Double? = nil) -> Double? {
            guard gap <= 65 else { return nil }
            let extra = min(metres, max(0, metres - (estimatedMetres ?? metres)))
            return min(1, (travelled + extra) / max(1, travelled + remaining))
        }

        func then(at distance: Double) -> String? {
            guard let subsequent, distance <= 300, gap < 35 else { return nil }
            return "Danach in \(subsequentMetres) m \(subsequent)"
        }
    }

    private let path: CarRouteMotion.Path
    private let turns: [Turn]

    init?(steps: [Step]) {
        var vertices = [Point]()
        var boundaries = [Turn]()
        for step in steps {
            guard let first = step.points.first else { continue }
            if let last = vertices.last, last.metres(to: first) > 30 { return nil }
            let text = step.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            if vertices.count > 1, !text.isEmpty, boundaries.last?.vertex != vertices.count - 1 {
                boundaries.append(Turn(vertex: vertices.count - 1, text: text))
            }
            for point in step.points {
                if let last = vertices.last, last.metres(to: point) < 0.001 { continue }
                vertices.append(point)
            }
        }
        guard let path = CarRouteMotion.Path(vertices) else { return nil }
        self.path = path
        turns = boundaries.filter { $0.vertex < vertices.count - 1 }
    }

    func match(_ fix: Fix, now: Date, intermediate: Bool = false) -> Match? {
        guard fix.usable(at: now), now.timeIntervalSince(fix.time) < 3 else { return nil }
        let here = Point(latitude: fix.latitude, longitude: fix.longitude)
        let scale = cos(fix.latitude * .pi / 180)
        var gap = Double.infinity, travelled = 0.0, segment = 1
        for i in 1..<path.points.count {
            let a = path.points[i - 1], b = path.points[i]
            let x = here.longitudeDelta(to: a) * scale, y = a.latitude - fix.latitude
            let dx = a.longitudeDelta(to: b) * scale, dy = b.latitude - a.latitude
            let t = min(1, max(0, -(x * dx + y * dy) / max(1e-18, dx * dx + dy * dy)))
            let distance = 111_195 * hypot(x + t * dx, y + t * dy)
            if distance < gap {
                gap = distance
                travelled = path.metres[i - 1] + t * (path.metres[i] - path.metres[i - 1])
                segment = i
            }
        }
        let index = turns.firstIndex { path.metres[$0.vertex] > travelled + 1 }
        let upcoming = index.map { turns[$0] }
        let next = upcoming?.vertex ?? (path.points.count - 1)
        let following = index.flatMap { $0 + 1 < turns.count ? turns[$0 + 1] : nil }
        let after = following.map { Int((path.metres[$0.vertex] - path.metres[next]).rounded()) } ?? 0
        return Match(projection: path.sample(at: travelled).point, segment: segment,
                     gap: gap, travelled: travelled, remaining: max(0, path.length - travelled),
                     metres: max(0, path.metres[next] - travelled), next: next,
                     action: upcoming?.text ?? (intermediate ? "Zum Zwischenziel" : "Zum Ziel"), destination: upcoming == nil,
                     subsequent: (1...150).contains(after) ? following?.text : nil, subsequentMetres: after)
    }

    /// Only the map marker may follow the projected road centreline.
    func mapProjection(_ match: Match, fix: Fix, heading: Double?) -> Point? {
        guard fix.usable(at: fix.time), fix.accuracy <= 20, fix.kmh >= 6,
              match.gap <= min(14, fix.accuracy + 4), let heading, heading.isFinite else { return nil }
        let road = path.sample(at: match.travelled)
        guard abs(CarMount.delta(heading, road.heading)) <= 32 else { return nil }
        return road.point
    }

    func signs(for match: Match, using index: CarLaneIndex?) -> CarLaneAdvice {
        let i = match.next
        guard let index, !match.destination, match.gap < 30, i > 0, i < path.points.count - 1 else { return .empty }
        return index.signs(before: path.points[i - 1], at: path.points[i], after: path.points[i + 1],
                           instruction: match.action)
    }

    func remaining(after match: Match) -> [Point] {
        [match.projection] + Array(path.points[match.segment...])
    }
    func leg(after match: Match) -> CarRouteMotion.Path? {
        guard match.segment <= match.next else { return nil }
        return CarRouteMotion.Path([match.projection] + Array(path.points[match.segment...match.next]))
    }
    func following(_ match: Match) -> ArraySlice<Point> {
        path.points[(match.next + 1)...]
    }
}

struct CarDirectionsVoice {
    private var turn: Int?
    private var phase = -1

    static func stage(metres: Int, kmh: Double, arrived: Bool) -> Int {
        if arrived { return 3 }
        if Double(metres) <= max(28, kmh * 1.1) { return 2 }
        return Double(metres) <= max(180, kmh * 5) ? 1 : 0
    }

    mutating func phrase(for match: CarGuidance.Match, fix: Fix, now: Date, exit: String? = nil,
                         intermediate: Bool = false) -> String? {
        guard fix.usable(at: now), now.timeIntervalSince(fix.time) < 3,
              fix.accuracy <= 25, match.gap <= 30 else { return nil }
        if match.next != turn { turn = match.next; phase = -1 }
        let metres = Int(match.metres.rounded())
        let stage = Self.stage(metres: metres, kmh: fix.kmh, arrived: match.arrived)
        guard stage > phase else { return nil }
        let sign = match.destination || match.gap >= 30 ? nil : exit
        if stage == 0 && (match.destination || metres > 1500 || (sign == nil && fix.kmh < 75)) { return nil }
        phase = stage
        switch stage {
        case 3: return intermediate ? "Zwischenziel erreicht" : "Ziel erreicht"
        case 2:
            if !match.destination { return "Jetzt \(match.action)" }
            return intermediate ? "Das Zwischenziel liegt vor dir" : "Das Ziel liegt vor dir"
        default:
            let rounded = (metres + 5) / 10 * 10
            var phrase = "In \(rounded) Metern \(match.action)"
            if let sign, !sign.isEmpty, !match.action.localizedCaseInsensitiveContains(sign) {
                phrase += ". " + sign
            }
            if stage == 1, let then = match.then(at: match.metres) {
                phrase += ". " + then.replacingOccurrences(of: " m ", with: " Metern ")
            }
            return phrase
        }
    }
}
