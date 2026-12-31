import Foundation

/// A direction for the map only. This never contributes fixes, distances or trip samples.
struct CarMount {
    typealias Vector = SIMD3<Double>

    static func wrap(_ angle: Double) -> Double {
        let turns = angle.truncatingRemainder(dividingBy: 360)
        return turns < 0 ? turns + 360 : turns
    }

    static func delta(_ from: Double, _ to: Double) -> Double { wrap(to - from + 180) - 180 }

    private static func dot(_ v: Vector, _ w: Vector) -> Double {
        v.x * w.x + v.y * w.y + v.z * w.z
    }

    /// The columns of the Core Motion matrix are north, west and up in
    /// device coordinates. Use those directions even in a tilted mount.
    struct Frame {
        let north, west, up: Vector

        init?(north: Vector, west: Vector, up: Vector) {
            let cross = Vector(north.y * west.z - north.z * west.y,
                               north.z * west.x - north.x * west.z,
                               north.x * west.y - north.y * west.x)
            guard [north, west, up].allSatisfy({ abs(dot($0, $0) - 1) < 0.001 }),
                  abs(dot(north, west)) < 0.001, dot(up - cross, up - cross) < 0.000001 else { return nil }
            self.north = north
            self.west = west
            self.up = up
        }

        func forward(_ degrees: Double) -> Vector {
            let angle = degrees * .pi / 180
            return north * cos(angle) - west * sin(angle)
        }

        func heading(_ vector: Vector) -> Double? {
            let east = -dot(west, vector), n = dot(north, vector)
            guard hypot(east, n) >= 0.85 else { return nil }
            return wrap(atan2(east, n) * 180 / .pi)
        }

        func still(since first: Frame) -> Bool {
            let trace = dot(north, first.north) + dot(west, first.west) + dot(up, first.up)
            return trace >= 1 + 2 * cos(2 * .pi / 180)
        }
    }

    enum Mode: Codable, Equatable {
        case gps
        case learning
        case calibrated(Vector)
        case zero(Vector, offset: Double?)

        var axis: Vector? {
            switch self {
            case .calibrated(let v), .zero(let v, _): return v
            default: return nil
            }
        }

        static func restore(_ data: Data?) -> Self {
            guard let data, let mode = try? JSONDecoder().decode(Self.self, from: data) else { return .gps }
            if let axis = mode.axis, abs(dot(axis, axis) - 1) >= 0.001 { return .gps }
            if case .zero(_, let offset?) = mode, !(-180...180).contains(offset) { return .gps }
            return mode
        }
    }

    static func parked(driving: Bool, gps: Double?, obd: Double?) -> Bool {
        !driving && !((gps ?? 0) >= 3) && !((obd ?? 0) > 0)
    }

    struct Capture {
        private var first: Frame?
        private var count = 0
        private var since = 0.0, previous = 0.0

        /// Timestamps are monotonic seconds from the motion sensor, not the UI clock.
        mutating func sample(_ frame: Frame?, at time: TimeInterval, now: TimeInterval) -> Mode? {
            guard let frame, time.isFinite, (0...0.25).contains(now - time) else {
                self = Capture()
                return nil
            }
            if time <= previous || time - previous > 0.25 || first.map({ !frame.still(since: $0) }) != false {
                first = frame
                since = time
                count = 0
            }
            previous = time
            count += 1
            guard count >= 8, time - since >= 0.6 else { return nil }
            return .zero(frame.north, offset: nil)
        }
    }

    struct Straight {
        private var start: (fix: Fix, course: Double, axis: Vector)?
        private var previous: Fix?

        mutating func accepts(_ fix: Fix, course: Double, frame: Frame) -> Bool {
            guard fix.usable(at: fix.time), fix.kmh >= 15, fix.accuracy <= 12, course.isFinite else {
                self = Straight()
                return false
            }
            if let previous, fix.time <= previous.time { return false }
            defer { previous = fix }
            guard let start, let previous, fix.time.timeIntervalSince(previous.time) <= 2,
                  CarMapMotion.reachable(previous, fix),
                  fix.time.timeIntervalSince(start.fix.time) <= 15,
                  abs(delta(start.course, course)) <= 5,
                  let yaw = frame.heading(start.axis), abs(delta(0, yaw)) < 6 else {
                self.start = (fix, course, frame.north)
                return false
            }
            guard fix.time.timeIntervalSince(start.fix.time) >= 4, fix.metres(from: start.fix) >= 16 else { return false }
            let a = start.fix.latitude * .pi / 180, b = fix.latitude * .pi / 180
            let lon = (fix.longitude - start.fix.longitude) * .pi / 180
            let travel = atan2(sin(lon) * cos(b), cos(a) * sin(b) - sin(a) * cos(b) * cos(lon)) * 180 / .pi
            return abs(delta(travel, course)) < 10
        }
    }

    static func straightBias(raw: Double, bias: Double, gps: Double) -> Double {
        delta(0, bias + 0.65 * delta(raw + bias, gps))
    }

    struct Turn {
        private var previous: (angle: Double, time: TimeInterval)?
        private var agreement: TimeInterval?

        mutating func update(old: Double?, measured: Double, gps: Double, at time: TimeInterval) -> Double {
            guard measured.isFinite, time.isFinite else { self = Turn(); return gps }
            let smooth = previous.map {
                let dt = time - $0.time
                return dt > 0 && dt <= 0.2 && abs(delta($0.angle, measured)) <= 1.5 + 95 * dt
            } ?? false
            previous = (measured, time)
            if !smooth { agreement = nil }
            if abs(delta(gps, measured)) <= 55 {
                agreement = time
            } else {
                guard smooth, let agreement, time - agreement <= 2.2, let old,
                      abs(delta(old, measured)) < 18 else { return gps }
            }
            let base = old ?? gps
            return wrap(base + 0.38 * delta(base, measured))
        }
    }

    private(set) var mode: Mode
    private var straight = Straight()
    private var turn = Turn()
    private var bias = 0.0
    private var lastFix: Date?
    private var latest: (heading: Double, time: TimeInterval)?

    init(mode: Mode) { self.mode = mode }

    func heading(at time: TimeInterval) -> Double? {
        guard let latest, (0...0.75).contains(time - latest.time) else { return nil }
        return latest.heading
    }

    mutating func interrupt() {
        latest = nil
        turn = Turn()
        straight = Straight()
    }

    /// The raw GPS course is available only for an accepted measurement.
    /// A derived heading may guide straight-line learning, never the offset after a parked zero.
    mutating func update(frame: Frame, time: TimeInterval, now: Date, fix: Fix?,
                         gps: Double?, measured: Double?, route: Double?) {
        guard mode != .gps, let fix, time.isFinite, fix.usable(at: fix.time), fix.kmh >= 5 else {
            interrupt()
            return
        }
        let age = now.timeIntervalSince(fix.time)
        let tunnel = (3...90).contains(age) && route?.isFinite == true && mode.axis != nil
        guard let course = tunnel ? route : gps, course.isFinite, (tunnel || (0...3).contains(age)) else {
            interrupt()
            return
        }
        if heading(at: time) == nil { turn = Turn() }
        var offset = 0.0
        if case .zero(_, let correction) = mode { offset = correction ?? .nan }
        let fresh = lastFix.map { fix.time > $0 } ?? true
        if fresh { lastFix = fix.time }
        guard let axis = mode.axis, offset.isFinite else {
            guard !tunnel, fresh, straight.accepts(fix, course: course, frame: frame) else { return }
            if let axis = mode.axis {
                guard age <= 1.2, let measured, (0..<360).contains(measured),
                      let raw = frame.heading(axis) else { return }
                mode = .zero(axis, offset: Self.delta(raw, measured))
            } else {
                mode = .calibrated(frame.forward(course))
            }
            return
        }
        guard let azimuth = frame.heading(axis) else { interrupt(); return }
        let raw = azimuth + offset
        if !tunnel && fresh && straight.accepts(fix, course: course, frame: frame) {
            bias = Self.straightBias(raw: raw, bias: bias, gps: course)
        }
        let previous = heading(at: time)
        let next: Double
        if tunnel {
            let difference = Self.delta(course, raw + bias)
            next = abs(difference) <= 30 ? Self.wrap(course + 0.45 * difference) : course
            turn = Turn()
        } else {
            next = turn.update(old: previous, measured: raw + bias, gps: course, at: time)
        }
        if let previous, abs(Self.delta(previous, next)) <= 0.25 { latest = (previous, time) }
        else { latest = (next, time) }
    }
}
