import Foundation

/// A calibration anchors the displayed kilometres to the recorded distance.
/// Reading a different total never rewrites the anchor or any trip.
enum CarOdometer {
    static func text(_ entered: String, baseline: Double, travelled: Double?) -> String {
        guard let travelled, travelled.isFinite, travelled >= 0, baseline.isFinite, baseline >= 0,
              let value = Tank.number(entered), value <= 99_999_999,
              abs(travelled - baseline) >= 0.000_001 else { return entered }
        return decimal(max(0, value + (travelled - baseline)))
    }

    static func decimal(_ km: Double) -> String {
        String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), km)
            .replacingOccurrences(of: ".", with: ",")
    }

    struct Reading: Equatable {
        let profile: String
        let device: UUID
        let km: Double

        init?(profile: String, selected: UUID?, connected: UUID?, history: SensorHistory, now: Date) {
            guard let selected, selected == connected,
                  let value = history.snapshot(at: now, live: true)[0xA6],
                  value > 0, value < 10_000_000 else { return nil }
            self.profile = profile
            device = selected
            km = value
        }
    }

    static func locked(_ enabled: Bool, obd: Double?, gps: Fix?, now: Date) -> Bool {
        guard enabled else { return false }
        if let obd, obd.isFinite { return obd > 0 }
        guard let gps, (0...10).contains(now.timeIntervalSince(gps.time)) else { return false }
        return gps.kmh >= 3
    }
}
