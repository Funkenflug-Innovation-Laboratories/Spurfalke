import Foundation

/// The Android address file starts with offsets into 1024 independent gzip members.
enum CarAddresses {
    static func fold(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "ä", with: "ae").replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue")
            .split(whereSeparator: { $0.isWhitespace || ",.-".contains($0) }).joined(separator: " ")
    }

    static func similar(_ query: String, _ target: String) -> Bool {
        let a = Array(query), b = Array(target)
        guard a.count >= 5, abs(a.count - b.count) <= 1 else { return false }
        let length = min(a.count, b.count)
        var i = 0
        while i < length && a[i] == b[i] { i += 1 }
        if i == length { return true }
        if a.count != b.count {
            return a.dropFirst(i + (a.count > b.count ? 1 : 0)) == b.dropFirst(i + (b.count > a.count ? 1 : 0))
        }
        if a.dropFirst(i + 1) == b.dropFirst(i + 1) { return true }
        return i + 1 < length && a[i] == b[i+1] && b[i] == a[i+1] && a.dropFirst(i+2) == b.dropFirst(i+2)
    }

    private static func unpack(_ file: Data, bucket: Int) -> [UInt8]? {
        guard file.count >= 4100 else { return nil }
        func offset(_ index: Int) -> Int { file[(index * 4)..<(index * 4 + 4)].reduce(0) { $0 * 256 + Int($1) } }
        let a = offset(bucket), b = offset(bucket + 1)
        guard a >= 4100 else { return nil }
        return CarGzip.member(in: file, from: a, to: b, limit: 32 * 1024 * 1024)
    }

    static func lookup(_ query: String, near: Fix?, url: URL) -> [CarPlace] {
        let term = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: " ")
        guard let regex = try? NSRegularExpression(pattern: #"^(.+?)\s+([0-9]{1,6})\s*([a-z]?|[/\-][0-9]+[a-z]?)$"#),
              let match = regex.firstMatch(in: term, range: NSRange(term.startIndex..., in: term)) else { return [] }
        let street = fold((term as NSString).substring(with: match.range(at: 1)))
        let digits = (term as NSString).substring(with: match.range(at: 2))
        let number = digits + (term as NSString).substring(with: match.range(at: 3))
        guard street.count >= 2, let n = Int(digits), let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let bytes = unpack(data, bucket: n % 1024) else { return [] }
        let parts = street.split(separator: " ")
        var seen = Set<String>(), found = [(Int, Double, CarPlace)]()
        for row in bytes.split(separator: 10) {
            guard let first = row.firstIndex(of: 9), let end = row[(first + 1)...].firstIndex(of: 9),
                  String(decoding: row[(first + 1)..<end], as: UTF8.self).lowercased().filter({ $0 != " " }) == number else { continue }
            let fields = String(decoding: row, as: UTF8.self).components(separatedBy: "\t")
            guard fields.count == 6 else { continue }
            let road = fold(fields[0]), city = fold(fields[3])
            let candidates = [road, city + " " + road, road + " " + city, fields[2] + " " + road]
            let rank: Int
            if candidates.contains(street) { rank = 0 }
            else if parts.allSatisfy({ (road + " " + city + " " + fields[2]).contains($0) }) { rank = 1 }
            else if (candidates + [city]).contains(where: { similar(street, $0) }) { rank = 2 }
            else { continue }
            let town = (fields[2] + " " + fields[3]).trimmingCharacters(in: .whitespaces)
            let label = fields[0] + " " + fields[1] + (town.isEmpty ? "" : " · " + town)
            guard seen.insert(label).inserted, let lat = Double(fields[4]), let lon = Double(fields[5]) else { continue }
            let place = CarPlace(title: label, latitude: lat / 1e6, longitude: lon / 1e6)
            let distance = near?.metres(from: Fix(time: Date(), latitude: place.latitude, longitude: place.longitude, kmh: 0, accuracy: 1)) ?? 0
            found.append((rank, distance, place))
        }
        return found.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.prefix(24).map { $0.2 }
    }
}
