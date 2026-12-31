import Foundation

enum CarMark: String, CaseIterable {
    case radar = "Radar", hazard = "Gefahr", parking = "Parken"
}

extension CarPlace {
    var mark: CarMark? { CarMark(rawValue: title) }
    var validLocation: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }
    var fix: Fix { Fix(time: date, latitude: latitude, longitude: longitude, kmh: 0, accuracy: 1) }
}

extension Journal {
    mutating func mark(_ kind: CarMark, at fix: Fix, now: Date) {
        guard fix.usable(at: now) else { return }
        if places == nil { places = [] }
        places?.append(CarPlace(title: kind.rawValue, latitude: fix.latitude, longitude: fix.longitude, date: fix.time))
    }

    @discardableResult
    mutating func removeMark(_ mark: CarPlace) -> Bool {
        guard mark.mark != nil, let index = places?.firstIndex(of: mark) else { return false }
        places?.remove(at: index)
        return true
    }

    func marks(_ kind: CarMark) -> [CarPlace] {
        (places ?? []).reversed().filter { $0.mark == kind }.sorted { $0.date > $1.date }
    }
}

struct CarMarkers {
    static let week: TimeInterval = 7 * 24 * 60 * 60
    let visible: [CarPlace]
    let expiry: Date?
    private let warnings: [CarPlace]

    init(_ places: [CarPlace] = [], now: Date = Date()) {
        let start = now.addingTimeInterval(-Self.week)
        let valid = places.filter(\.validLocation)
        let recent = valid.reversed().filter {
            $0.mark != nil && ($0.mark == .parking || $0.date > start)
        }.sorted { $0.date > $1.date }
        visible = valid.filter { $0.mark == nil } + Array(recent.prefix(1_000))
        warnings = recent.filter { $0.mark != .parking }
        expiry = warnings.last?.date.addingTimeInterval(Self.week)
    }

    /// The Android list's display cap does not limit the separate proximity query.
    func nearby(_ fix: Fix?, now: Date) -> String? {
        guard let fix, fix.usable(at: fix.time), (0...10).contains(now.timeIntervalSince(fix.time)) else { return nil }
        var best = 501.0
        var closest: CarPlace?
        for place in warnings {
            guard (0..<Self.week).contains(now.timeIntervalSince(place.date)),
                  abs(fix.latitude - place.latitude) <= 0.01,
                  abs(fix.longitude - place.longitude) <= 0.03 else { continue }
            let metres = fix.metres(from: place.fix)
            if metres < best { best = metres; closest = place }
        }
        guard let closest else { return nil }
        return "\(closest.title)-Markierung ca. \(Int((best / 10).rounded()) * 10) m (ungeprüft)"
    }
}
