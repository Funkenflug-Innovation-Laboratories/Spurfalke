import Foundation

/// Decisions use monotonic time. The adapter owns the BLE objects and is the
/// only caller allowed to start or close the physical link.
struct CarOBDSession: Equatable {
    struct Power {
        var gps = false
        var plugged = false
        var recording = false
        var guided = false
        var fixAge: TimeInterval?
        var rpm: Double?

        var automatic: Bool {
            let recent = fixAge.map { $0 >= 0 && $0 < 15 } == true
            let running = rpm.map { $0.isFinite && $0 > 0 } == true
            return gps && (plugged || running || recording && (guided || recent))
        }
    }

    enum Phase: Equatable {
        case idle, waitingForPower, opening, live, retry(TimeInterval), stopped
    }
    enum Action: Equatable { case none, open(UUID), close }
    private(set) var phase: Phase = .idle
    private(set) var target: UUID?
    private(set) var testUntil: TimeInterval?
    private var failures = 0

    var engaged: Bool {
        switch phase {
        case .opening, .live, .retry: return true
        default: return false
        }
    }

    mutating func test(_ id: UUID, at now: TimeInterval) {
        if target != id || !engaged { self = Self() }
        target = id
        testUntil = now + 300
        if case .retry = phase { phase = .idle; failures = 0 }
    }

    mutating func stop() {
        self = Self()
        phase = .stopped
    }

    mutating func suspend() {
        if phase != .stopped { self = Self() }
    }

    mutating func tick(at now: TimeInterval, saved: UUID?, power: Power) -> Action {
        if phase == .stopped {
            if !power.gps { phase = .idle }
            return .none
        }
        let wasEngaged = engaged
        if let end = testUntil, now >= end { testUntil = nil }
        if testUntil == nil {
            if target != saved {
                self = Self()
                target = saved
                if wasEngaged { return .close }
            }
            guard saved != nil, power.automatic else {
                failures = 0
                phase = saved != nil && power.gps ? .waitingForPower : .idle
                return wasEngaged ? .close : .none
            }
        }
        guard let target else { return .none }
        switch phase {
        case .opening, .live: return .none
        case .retry(let due) where now < due: return .none
        default: phase = .opening; return .open(target)
        }
    }

    /// Reset the delay only when the ECU delivers an actual sample.
    mutating func received(from id: UUID) {
        guard target == id, phase == .opening || phase == .live else { return }
        failures = 0
        phase = .live
    }

    @discardableResult
    mutating func failed(_ id: UUID, at now: TimeInterval) -> Int? {
        guard target == id, phase == .opening || phase == .live else { return nil }
        let seconds = 2 << failures
        failures = min(failures + 1, 3)
        phase = .retry(now + Double(seconds))
        return seconds
    }
}
