import Foundation

/// CAR's speed and manoeuvre thresholds are independent of the map renderer.
/// Levels increase towards street detail. All timers use monotonic seconds.
struct CarMapZoom {
    static let delays = [5, 10, 15, 30, 60]
    static func delay(_ seconds: Int) -> Int { delays.contains(seconds) ? seconds : 15 }

    struct Change: Equatable {
        let level: Int
        let duration: Double
        var distance: Double { 950 * pow(2, Double(16 - level)) }
        // The local preview loads a bounded square of road segments.
        var previewSpan: Double { min(1050, max(120, 420 * pow(2, Double(16 - level)))) }
    }

    private(set) var level: Int?
    private var changedAt: TimeInterval?
    private var manualAt: TimeInterval?

    static func desired(speed: Double, turn: Int) -> Int {
        let mps = min(160, max(0, speed)) / 3.6
        if turn >= 0 {
            if turn < 55 && speed < 45 { return 18 }
            if Double(turn) < max(130, 7 * mps) { return 17 }
            if Double(turn) < max(370, 15 * mps) { return 16 }
            if Double(turn) < 28 * mps && speed >= 95 { return 15 }
        }
        return speed >= 95 ? 14 : speed >= 58 ? 15 : 16
    }

    static func stable(current: Int, speed: Double, turn: Int) -> Int {
        let next = desired(speed: speed, turn: turn)
        guard abs(current - next) == 1 else { return next }
        let metres = Double(turn), mps = speed / 3.6
        if turn < 0 || turn >= 370 {
            if current == 14 && next == 15 && (90..<95).contains(speed) { return current }
            if current == 15 && next == 16 && (53..<58).contains(speed) { return current }
        }
        if current == 18 && next == 17 && (0..<65).contains(turn) && speed < 50 { return current }
        if current == 17 && next == 16 && turn >= 130 && metres < max(155, 8 * mps) { return current }
        if current == 16 && next == 15 && turn >= 370 && metres < max(410, 16 * mps) { return current }
        if current == 15 && next == 14 && turn >= 0 && metres < 30 * mps { return current }
        return next
    }

    mutating func manual(at now: TimeInterval) {
        level = nil
        changedAt = nil
        manualAt = now
    }

    mutating func update(speed: Double?, metres: Double?, at now: TimeInterval) -> Change? {
        guard let speed, (0...250).contains(speed), now.isFinite else { return nil }
        if let manualAt, (0..<30).contains(now - manualAt) { return nil }
        let returning = manualAt != nil
        manualAt = nil
        var turn = -1
        if let metres, (0...100_000_000).contains(metres) { turn = Int(metres.rounded()) }
        let next = level.map { Self.stable(current: $0, speed: speed, turn: turn) }
            ?? Self.desired(speed: speed, turn: turn)
        if let level {
            guard next != level else { return nil }
            if let changedAt, (0..<3.5).contains(now - changedAt), !(turn >= 0 && next > level) { return nil }
        }
        let duration = level.map { next > $0 ? 0.85 : 1.05 } ?? (returning ? 0.85 : 0)
        changedAt = now
        level = next
        return Change(level: next, duration: duration)
    }
}
