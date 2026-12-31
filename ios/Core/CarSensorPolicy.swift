import Foundation

struct CarSensorLimits: Equatable {
    let coolant: Int
    let decivolts: Int

    init(coolant: Int, decivolts: Int) {
        self.coolant = coolant
        self.decivolts = decivolts
    }

    init?(temperature: String, voltage: String) {
        let t = temperature.trimmingCharacters(in: .whitespacesAndNewlines)
        let v = voltage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.allSatisfy({ $0.isASCII && $0.isNumber }),
              let high = Int(t.isEmpty ? "0" : t), (0...215).contains(high),
              let low = Tank.number(v.isEmpty ? "0" : v), (0...60).contains(low) else { return nil }
        self.init(coolant: high, decivolts: Int((low * 10).rounded()))
    }

    enum Warning: Equatable {
        case coolant(Double, Int)
        case voltage(Double, Double)
    }

    func warning(_ values: [Int: Double]) -> Warning? {
        if coolant > 0, let t = values[0x05], t.isFinite, t >= Double(coolant) {
            return .coolant(t, coolant)
        }
        if decivolts > 0, let v = values[0x42], v.isFinite, v >= 0, v * 10 < Double(decivolts) {
            return .voltage(v, Double(decivolts) / 10)
        }
        return nil
    }
}

struct CarSensorWarnings {
    private var last: TimeInterval?

    mutating func next(limits: CarSensorLimits, values: [Int: Double], at now: TimeInterval) -> CarSensorLimits.Warning? {
        if let last, now - last < 15 { return nil }
        guard let warning = limits.warning(values) else { return nil }
        last = now
        return warning
    }
}

/// Keep regular readings ahead of a rotating group of at most three extras.
/// An unsuccessful read delays retries without renewing the sample timestamp.
struct CarSensorPlan {
    private let regular: [Int]
    private let extras: [Int]
    private let regeneration: Bool
    private var cursor = 0
    private var cycle = [Int]()
    private var due = [Int: TimeInterval]()
    private var misses = [Int: Int]()
    private var extended = false
    private let advertised: Set<Int>
    private var roundReceived: Bool?
    private var emptyRounds = 0
    var lostContact: Bool { emptyRounds >= 2 }

    init?(supported: Set<Int>) {
        guard supported.contains(where: { OBDCodec.signals[$0] != nil }) else { return nil }
        advertised = supported
        let probes: Set<Int> = [0x2F, 0x5C, 0x5E, 0x9D]
        let main = [0x0D, 0xA2, 0x0C, 0x05, 0x42, 0x2F, 0x5C, 0x5E, 0x04, 0x0F, 0x11,
                    0xA6, 0x0B, 0x33, 0x51, 0x01, 0x9D, 0x10, 0x24, 0x34]
        regular = main.filter { supported.contains($0) || probes.contains($0) }
        extras = supported.filter { OBDCodec.signals[$0] != nil && !main.contains($0) }.sorted()
        regeneration = supported.contains(0x8B)
    }

    mutating func next(at now: TimeInterval, includeExtras: Bool) -> Int? {
        if extended != includeExtras {
            extended = includeExtras
            cycle.removeAll(keepingCapacity: true)
            roundReceived = nil
        }
        if cycle.isEmpty {
            // A timer wake-up with no due requests or an unsupported probe
            // does not constitute a failed round of ECU readings.
            if roundReceived == false { emptyRounds += 1 }
            roundReceived = nil
            cycle = regular
            if extended {
                if regeneration { cycle.append(0x8B) }
                for _ in 0..<min(3, extras.count) {
                    cycle.append(extras[cursor])
                    cursor = (cursor + 1) % extras.count
                }
            }
        }
        while !cycle.isEmpty {
            let pid = cycle.removeFirst()
            if now >= due[pid, default: 0] { return pid }
        }
        return nil
    }

    mutating func finished(_ pid: Int, received: Bool, at now: TimeInterval) {
        if received {
            roundReceived = true
            emptyRounds = 0
        } else if advertised.contains(pid), roundReceived == nil {
            roundReceived = false
        }
        if !received {
            misses[pid, default: 0] += 1
            due[pid] = now + (misses[pid, default: 0] <= 2 ? 2.5 : 30)
            return
        }
        misses[pid] = nil
        let interval: TimeInterval
        switch pid {
        case 0x05, 0x42, 0x8B: interval = 1.8
        case 0x01, 0x2F, 0x5C, 0x0F, 0xA6, 0x33, 0x51: interval = 3
        default: interval = 0.15
        }
        due[pid] = now + interval
    }
}
