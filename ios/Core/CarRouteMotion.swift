import Foundation

/// A display coordinate is deliberately not a GPS Fix. Only a fresh measurement
/// can anchor a new step, trigger speech, reroute or finish the journey.
struct CarRouteMotion {
    struct Point: Equatable {
        let latitude, longitude: Double

        func longitudeDelta(to other: Point) -> Double {
            let d = other.longitude - longitude
            return d > 180 ? d - 360 : d < -180 ? d + 360 : d
        }

        func metres(to other: Point) -> Double {
            let east = longitudeDelta(to: other) * cos((latitude + other.latitude) * .pi / 360)
            return hypot(east, other.latitude - latitude) * (.pi * 6_371_000 / 180)
        }

        func sample(to other: Point, fraction: Double) -> (point: Point, heading: Double) {
            let dx = longitudeDelta(to: other), dy = other.latitude - latitude
            let lat = latitude + dy * fraction, lon = longitude + dx * fraction
            let bearing = atan2(dx * cos(lat * .pi / 180), dy) * 180 / .pi
            let coordinate = Point(latitude: lat, longitude: lon > 180 ? lon - 360 : lon < -180 ? lon + 360 : lon)
            return (coordinate, bearing < 0 ? bearing + 360 : bearing)
        }
    }

    /// Starts at the perpendicular projection of the most recent fix and ends
    /// at the next manoeuvre. A repeated vertex must never create a zero divisor.
    struct Path {
        let points: [Point]
        let metres: [Double]
        var length: Double { metres[metres.count - 1] }

        init?(_ vertices: [Point]) {
            var points = [Point](), lengths = [Double]()
            for point in vertices {
                guard (-90...90).contains(point.latitude), (-180...180).contains(point.longitude) else { return nil }
                if let previous = points.last {
                    let distance = previous.metres(to: point)
                    if distance < 0.001 { continue }
                    lengths.append(lengths[lengths.count - 1] + distance)
                } else {
                    lengths.append(0)
                }
                points.append(point)
            }
            guard points.count > 1 else { return nil }
            self.points = points
            metres = lengths
        }

        func sample(at distance: Double) -> (point: Point, heading: Double, segment: Int) {
            let value = max(0, min(distance, length))
            var low = 1, high = metres.count - 1
            while low < high {
                let middle = (low + high) / 2
                if metres[middle] <= value { low = middle + 1 } else { high = middle }
            }
            let t = (value - metres[low - 1]) / (metres[low] - metres[low - 1])
            let result = points[low - 1].sample(to: points[low], fraction: t)
            return (result.point, result.heading, low)
        }
    }

    struct Estimate: Equatable {
        let point: Point
        let heading, kmh, travelled, remaining: Double
        let segment: Int
        let obd: Bool
        var label: String { obd ? "Geschätzt · OBD" : "Geschätzt · letztes Tempo" }
    }

    let path: Path
    private let start: TimeInterval
    private let stop: Double
    private var lastTick: TimeInterval
    private var speed: Double
    private var limit: Int?
    private var travelled = 0.0
    private var tunnelEnd: Double?
    private(set) var valid = true

    init?(fix: Fix, now: Date, uptime: TimeInterval, gap: Double, path: Path, destination: Bool) {
        let age = now.timeIntervalSince(fix.time)
        guard uptime.isFinite, fix.usable(at: now), age <= 3, fix.accuracy <= 20,
              (0...18).contains(gap), !destination || path.length >= 25 else { return nil }
        self.path = path
        start = uptime - age
        lastTick = start
        speed = fix.kmh
        stop = max(0, path.length - (destination ? 30 : 8))
    }

    /// Time and distance advance even in the three-second GPS grace period.
    /// A suspended app must get a new fix instead of jumping ahead on resume.
    mutating func advance(at now: TimeInterval, obd: Double?, speedLimit: Int? = nil,
                          tunnels: @autoclosure () -> CarTunnelIndex? = nil) -> Estimate? {
        let elapsed = now - start, delta = now - lastTick
        guard valid, (0...5).contains(delta), elapsed <= 900 else { valid = false; return nil }
        if let speedLimit, (5...150).contains(speedLimit) { limit = speedLimit }
        let live = obd.flatMap { (0...250).contains($0) ? $0 : nil }
        if let live { speed = live }
        var end = stop
        if elapsed > (live == nil ? 45 : 90) {
            if tunnelEnd == nil {
                tunnelEnd = tunnels()?.coverage(on: path).map { min(stop, $0 + 20) } ?? 0
            }
            guard let tunnelEnd, tunnelEnd > travelled, live != nil || elapsed <= 600 else { return nil }
            end = tunnelEnd
        }
        var kmh = speed < 2 ? 0 : speed
        if live == nil, let limit { kmh = min(kmh, Double(limit)) }
        travelled = min(end, travelled + kmh * delta / 3.6)
        lastTick = now
        guard elapsed >= 3 else { return nil }
        let sample = path.sample(at: travelled)
        return Estimate(point: sample.point, heading: sample.heading,
                        kmh: travelled >= end ? 0 : kmh, travelled: travelled,
                        remaining: path.length - travelled, segment: sample.segment, obd: live != nil)
    }
}
