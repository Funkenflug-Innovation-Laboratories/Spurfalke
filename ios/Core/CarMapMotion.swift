import Foundation

/// Independent of the recorder. A rejected camera step must not change the bearing
/// anchor or reappear through a manual recenter or a transition to full screen.
struct CarMapMotion {
    private var course = Course()
    private var camera = Camera()
    var position: Fix? { camera.last }
    var heading: Double? { course.heading }

    mutating func update(_ point: Fix, course report: Double?, now: Date) {
        guard point.usable(at: now) else { return }
        course.update(point, report: report)
        camera.update(point, heading: course.heading)
    }

    static func reachable(_ a: Fix, _ b: Fix) -> Bool {
        let dt = b.time.timeIntervalSince(a.time)
        if dt > 15 { return true }
        let limit = (max(a.kmh, b.kmh) / 3.6 + 8) * dt + a.accuracy + b.accuracy + 5
        return dt > 0 && b.metres(from: a) <= min(max(35, dt * 85), limit)
    }

    private static func bearing(_ a: Fix, _ b: Fix) -> Double {
        let lat = a.latitude * .pi / 180, next = b.latitude * .pi / 180
        let lon = (b.longitude - a.longitude) * .pi / 180
        let x = cos(lat) * sin(next) - sin(lat) * cos(next) * cos(lon)
        return CarMount.wrap(atan2(sin(lon) * cos(next), x) * 180 / .pi)
    }

    struct StepCheck {
        private var suspect: Fix?

        mutating func accepts(_ a: Fix, _ b: Fix) -> Bool {
            guard reachable(a, b) else { return false }
            let dt = b.time.timeIntervalSince(a.time)
            let expected = max(a.kmh, b.kmh) * dt / 3.6
            let allowance = max(12, min(14, (a.accuracy + b.accuracy) * 0.65))
            if dt <= 15 && b.metres(from: a) > expected + allowance {
                let prior = suspect
                suspect = b
                guard let prior, b.time.timeIntervalSince(prior.time) <= 3.5, reachable(prior, b) else { return false }
            }
            suspect = nil
            return true
        }
    }

    struct Course {
        private var steps = StepCheck()
        private var anchor, previous: Fix?
        private var reversal: (heading: Double, time: Date)?
        private(set) var heading: Double?

        mutating func update(_ fix: Fix, report: Double?) {
            guard fix.usable(at: fix.time) else { return }
            if let previous, !steps.accepts(previous, fix) { return }
            let from = previous
            previous = fix
            guard fix.kmh >= 5, fix.accuracy <= 25 else {
                anchor = nil
                reversal = nil
                return
            }
            if let anchor, fix.time.timeIntervalSince(anchor.time) > 15 { self.anchor = nil }
            let gps = report.flatMap { (0..<360).contains($0) ? $0 : nil }
            var raw = gps
            if let anchor, fix.metres(from: anchor) >= max(6, max(fix.accuracy, anchor.accuracy)) {
                let movement = bearing(anchor, fix)
                if gps.map({ abs(CarMount.delta($0, movement)) > 110 }) ?? true { raw = movement }
                self.anchor = fix
            } else if anchor == nil { anchor = fix }
            guard let raw else { return }
            guard let old = heading else { heading = raw; return }
            let difference = CarMount.delta(old, raw)
            if abs(difference) > 115 {
                guard let reversal, fix.time.timeIntervalSince(reversal.time) <= 3.5,
                      abs(CarMount.delta(reversal.heading, raw)) < 45 else {
                    self.reversal = (raw, fix.time)
                    return
                }
                self.reversal = nil
                heading = raw
                return
            }
            reversal = nil
            guard abs(difference) >= 2 else { return }
            var gain = abs(difference) > 35 ? 0.85 : 0.6
            if let from, gps == raw, fix.time.timeIntervalSince(from.time) <= 2,
               min(from.kmh, fix.kmh) >= 10, max(from.accuracy, fix.accuracy) <= 10,
               (8...65).contains(abs(difference)),
               fix.metres(from: from) >= max(4, max(from.accuracy, fix.accuracy)) {
                let progress = CarMount.delta(old, bearing(from, fix)) / difference
                if (0.2...1.2).contains(progress) { gain = 0.95 }
            }
            heading = CarMount.wrap(old + gain * difference)
        }
    }

    struct Camera {
        private var steps = StepCheck()
        private var seen: Date?
        private var parkedCandidate: Fix?
        private var backwards = false
        private(set) var last: Fix?

        @discardableResult
        mutating func update(_ fix: Fix, heading: Double?) -> Bool {
            guard fix.usable(at: fix.time), seen.map({ fix.time > $0 }) ?? true else { return false }
            let continuous = seen.map { fix.time.timeIntervalSince($0) <= 15 } ?? false
            seen = fix.time
            let candidate = parkedCandidate
            parkedCandidate = nil
            if let last, continuous {
                guard steps.accepts(last, fix) else { return false }
                let distance = fix.metres(from: last)
                let noise = max(3, min(14, (last.accuracy + fix.accuracy) * 0.65))
                if fix.kmh < 3 {
                    guard distance >= max(10, noise) else { return false }
                    if last.kmh < 3 {
                        guard distance > last.accuracy + fix.accuracy else { return false }
                        if fix.time.timeIntervalSince(last.time) > 15 {
                            guard let candidate, fix.time.timeIntervalSince(candidate.time) <= 3.5,
                                  fix.metres(from: candidate) <= noise else {
                                parkedCandidate = fix
                                return false
                            }
                        }
                    }
                }
                if let heading, distance > 0.5, abs(CarMount.delta(heading, bearing(last, fix))) > 115 {
                    guard distance >= noise else { return false }
                    if !backwards { backwards = true; return false }
                }
            }
            steps = StepCheck()
            backwards = false
            last = fix
            return true
        }
    }
}
