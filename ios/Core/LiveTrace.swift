import Foundation

/// A short-lived preview. Never encode the coordinates in the journal.
struct LiveTrace {
    struct Point {
        let fix: Fix
        let segment: Int
    }
    private(set) var points: [Point] = []
    private(set) var heading: Double?
    private(set) var latest: Fix?
    private var bearingOrigin: Fix?
    private var segment = 0
    private static let lifetime: TimeInterval = 15 * 60
    #if CAR
    var trackingTrip = false
    private(set) var measuredCourse: Double?
    init(trackingTrip: Bool = false) { self.trackingTrip = trackingTrip }
    #endif

    // The latest fix may not be a line point (for example at a traffic light).
    var nextExpiry: Date? {
        #if CAR
        if trackingTrip { return nil }
        #endif
        return [points.first?.fix.time, latest?.time, bearingOrigin?.time]
            .compactMap { $0 }.min()?.addingTimeInterval(Self.lifetime)
    }

    mutating func expire(at now: Date) {
        #if CAR
        if trackingTrip { return }
        #endif
        let cutoff = now.addingTimeInterval(-Self.lifetime)
        if let latest, latest.time <= cutoff {
            self = LiveTrace()
            return
        }
        if let bearingOrigin, bearingOrigin.time <= cutoff { self.bearingOrigin = nil }
        if let first = points.first, first.fix.time <= cutoff {
            points.removeAll { $0.fix.time <= cutoff }
        }
    }

    mutating func update(_ fix: Fix, course: Double?, now: Date) {
        expire(at: now)
        guard fix.usable(at: now), fix.time > (latest?.time ?? .distantPast) else { return }
        let gap = latest.map { fix.time.timeIntervalSince($0.time) } ?? 0
        let step = latest.map { fix.metres(from: $0) } ?? 0
        if gap > 5 || step > max(35, gap * 85) {
            segment += 1
            heading = nil
            bearingOrigin = nil
        }
        latest = fix
        #if CAR
        measuredCourse = course.flatMap { (0..<360).contains($0) ? $0 : nil }
        #endif
        if let course = reliableBearing(fix, course: course) {
            if let old = heading {
                let turn = (course - old + 540).truncatingRemainder(dividingBy: 360) - 180
                heading = (old + 0.45 * turn + 360).truncatingRemainder(dividingBy: 360)
            } else {
                heading = course
            }
        }
        if let end = points.last, end.segment == segment {
            guard fix.kmh >= 3, end.fix.metres(from: fix) >= 2 else { return }
        }
        points.append(Point(fix: fix, segment: segment))
        #if CAR
        if trackingTrip {
            if points.count > 3000 { points.removeFirst(points.count - 3000) }
            return
        }
        #endif
        if points.count > 1200 { points.removeFirst(points.count - 1200) }
    }

    /// Simulators and some GPS providers supply speed with no course accuracy.
    /// Only derive a direction after movement clearly exceeds positional noise.
    private mutating func reliableBearing(_ fix: Fix, course: Double?) -> Double? {
        guard fix.kmh >= 5 else {
            bearingOrigin = nil
            return nil
        }
        if let course, (0..<360).contains(course) {
            bearingOrigin = fix
            return course
        }
        guard let origin = bearingOrigin, fix.time.timeIntervalSince(origin.time) <= 10 else {
            bearingOrigin = fix
            return nil
        }
        guard fix.metres(from: origin) >= max(10, 1.5 * (origin.accuracy + fix.accuracy)) else { return nil }
        bearingOrigin = fix
        let rad = Double.pi / 180
        let a = origin.latitude * rad, b = fix.latitude * rad
        let delta = (fix.longitude - origin.longitude) * rad
        let y = sin(delta) * cos(b)
        let x = cos(a) * sin(b) - sin(a) * cos(b) * cos(delta)
        return (atan2(y, x) / rad + 360).truncatingRemainder(dividingBy: 360)
    }
}
