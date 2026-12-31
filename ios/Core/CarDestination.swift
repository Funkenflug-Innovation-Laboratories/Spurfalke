import Foundation

enum CarDestination: Equatable {
    case search, invalidCoordinates, coordinate(Double, Double)

    static func parse(_ text: String) -> Self {
        let parts = text.components(separatedBy: ",")
        guard parts.count == 2, let lat = Double(parts[0].trimmingCharacters(in: .whitespacesAndNewlines)),
              let lon = Double(parts[1].trimmingCharacters(in: .whitespacesAndNewlines)) else { return .search }
        guard (-85...85).contains(lat), (-180...180).contains(lon) else { return .invalidCoordinates }
        return .coordinate(lat, lon)
    }

    static func place(_ latitude: Double, _ longitude: Double) -> CarPlace {
        let title = String(format: "%.5f, %.5f", locale: Locale(identifier: "en_US_POSIX"), latitude, longitude)
        return CarPlace(title: title, latitude: latitude, longitude: longitude)
    }
}

/// Do not replace a different place if the list changed while a dialog was open.
extension Journal {
    enum PlaceResult: Equatable {
        case saved, missingName, reservedName, invalidPoint, changed
        case confirm(CarPlace)
    }

    mutating func storePlace(_ point: CarPlace, name: String, replacing previous: CarPlace? = nil,
                             now: Date = Date()) -> PlaceResult {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .missingName }
        guard point.validLocation else { return .invalidPoint }
        func matches(_ title: String) -> Bool { title.caseInsensitiveCompare(name) == .orderedSame }
        // Quick actions may have multiple independent markers with the same title.
        guard !CarMark.allCases.contains(where: { matches($0.rawValue) }) else { return .reservedName }
        let title = ["Zuhause", "Arbeit"].first(where: matches) ?? name
        var saved = places ?? []
        let indices = saved.indices.filter { matches(saved[$0].title) }
        guard indices.count <= 1 else { return .changed }
        var target = CarPlace(title: title, latitude: point.latitude, longitude: point.longitude, date: now)
        if let index = indices.first {
            guard let previous else { return .confirm(saved[index]) }
            guard saved[index] == previous else { return .changed }
            target.id = previous.id
            saved[index] = target
        } else {
            guard previous == nil else { return .changed }
            saved.append(target)
        }
        places = saved
        return .saved
    }
}
