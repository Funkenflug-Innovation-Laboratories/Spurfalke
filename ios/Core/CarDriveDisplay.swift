import Foundation

/// A manual return to the cockpit must last until a different trip begins.
struct CarFullScreen {
    struct Input: Equatable {
        let trip: UUID?
        let enabled, visible, hasMap: Bool
    }

    private var opened: UUID?

    mutating func update(_ input: Input, expanded: Bool) -> Bool {
        if input.trip == nil { opened = nil }
        guard input.hasMap else { return false }
        guard let trip = input.trip, trip != opened, input.enabled, input.visible else { return expanded }
        opened = trip
        return true
    }
}

struct CarDriveDisplay {
    var compareSpeed = false
    var coolant = false
    var voltage = false

    /// The caller supplies live values after SensorHistory applied its per-PID expiry.
    func readings(gps: Double?, values: [Int: Double], dual: Bool) -> [String] {
        func number(_ value: Double?, places: Int = 0) -> String {
            guard let value, value.isFinite else { return "–" }
            return value.formatted(.number.locale(Locale(identifier: "de_AT"))
                .grouping(.never).precision(.fractionLength(places)))
        }
        var result = [String]()
        if compareSpeed && !dual {
            result.append("GPS \(number(gps))")
            result.append("OBD \(number(values[13])) km/h")
        }
        if coolant { result.append("Kühlmittel \(number(values[5])) °C") }
        if voltage { result.append("Bordnetz \(number(values[66], places: 1)) V") }
        return result
    }

    /// The driving view may hide a trail without affecting recording or GPS heading.
    static func lines(_ trace: LiveTrace, visible: Bool) -> [[Fix]] {
        guard visible else { return [] }
        var lines = [[Fix]]()
        var id: Int?
        for point in trace.points {
            if point.segment != id { id = point.segment; lines.append([]) }
            lines[lines.count - 1].append(point.fix)
        }
        return lines.filter { $0.count > 1 }
    }
}
