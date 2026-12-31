import Foundation
import CryptoKit

enum CarDawarichError: String, Error {
    case route = "Für diese Fahrt liegt keine lesbare GPS-Spur vor."
    case access = "Zugriff verweigert. Bitte API-Schlüssel und Server prüfen."
    case account = "Der Server hat kein eindeutiges Konto bestätigt."
    case answer = "Der Server hat den letzten Abschnitt nicht eindeutig bestätigt. Vor einem erneuten Versand in Dawarich prüfen."
    case transport = "Übertragung unterbrochen. Bitte vor einem erneuten Versand in Dawarich prüfen."
    case changed = "Die Fahrt oder die Verbindung hat sich geändert. Bitte erneut auswählen."
    case storage = "Der Versandstand konnte nicht gelesen oder gesichert werden. Bitte vor einem erneuten Versand in Dawarich prüfen."
}

struct CarDawarich {
    let address: CarHTTPSAddress

    var userURL: URL { address.url.appendingPathComponent("api/v1/users/me") }
    var pointsURL: URL { address.url.appendingPathComponent("api/v1/points") }

    static func tracker(device: UUID, vehicle: UUID) -> String {
        func part(_ id: UUID) -> String {
            String(id.uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(12))
        }
        return "md-" + part(device) + "-" + part(vehicle)
    }

    private static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Keep a fingerprint only. A changed API key must be checked before use.
    func account(_ data: Data) throws -> String {
        struct Identity: Decodable {
            let id: Int64?
            let email: String?
        }
        struct Response: Decodable {
            let id: Int64?
            let email: String?
            let user: Identity?
        }
        guard let result = try? JSONDecoder().decode(Response.self, from: data) else { throw CarDawarichError.account }
        if let id = result.id ?? result.user?.id, id > 0 {
            return Self.digest(address.id + "|id|" + String(id))
        }
        if let email = result.email ?? result.user?.email, email.contains("@") {
            return Self.digest(address.id + "|email|" + email.lowercased())
        }
        throw CarDawarichError.account
    }

    struct Point: Equatable {
        let latitude, longitude, speed: Double
        let date: Date
        let accuracy: Double?

        init?(_ sample: CarSample) {
            guard let lat = sample.latitude, let lon = sample.longitude,
                  (-90...90).contains(lat), (-180...180).contains(lon), (0...250).contains(sample.kmh),
                  sample.time.timeIntervalSince1970.isFinite, sample.time.timeIntervalSince1970 > 0 else { return nil }
            latitude = lat
            longitude = lon
            speed = sample.kmh / 3.6
            date = sample.time
            accuracy = sample.horizontalAccuracy.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        }
    }

    /// Whitelist fields for the batch API. No profile name, VIN, sensor data,
    /// purpose, notes or local identifiers are serialised.
    static func payload(_ points: ArraySlice<Point>, tracker: String) throws -> Data {
        guard (1...100).contains(points.count),
              tracker.range(of: #"^md-[0-9a-z]{12}-[0-9a-z]{12}$"#, options: .regularExpression) != nil
        else { throw CarDawarichError.route }
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let rows: [[String: Any]] = points.map { point in
            var properties: [String: Any] = [
                "timestamp": formatter.string(from: point.date), "device_id": tracker, "speed": point.speed
            ]
            if let accuracy = point.accuracy { properties["horizontal_accuracy"] = accuracy }
            let geometry: [String: Any] = ["type": "Point", "coordinates": [point.longitude, point.latitude]]
            return ["type": "Feature", "geometry": geometry, "properties": properties]
        }
        return try JSONSerialization.data(withJSONObject: ["locations": rows])
    }

    static func confirmed(_ data: Data, count: Int) -> Bool {
        struct Receipt: Decodable {
            struct Entry: Decodable { let id: Int64 }
            let data: [Entry]
            let success: Bool?
        }
        guard (1...100).contains(count), let answer = try? JSONDecoder().decode(Receipt.self, from: data),
              answer.success != false, answer.data.count == count else { return false }
        let ids = answer.data.map(\.id)
        return ids.allSatisfy { $0 > 0 } && Set(ids).count == count
    }

    /// A selected trip is a fixed, immutable sample archive. Split/join creates
    /// new archives, which must be reviewed separately by the person sending.
    struct Route {
        let trip: UUID
        let archive: UUID
        let tracker: String
        let points: [Point]
        let scope: String

        init(trip: Trip, store: CarJournalStore, tracker: String, account: String) throws {
            guard let archive = trip.sampleArchive, !account.isEmpty else { throw CarDawarichError.route }
            let samples = try store.samples(for: trip)
            var points = [Point]()
            for sample in samples {
                try Task.checkCancellation()
                if let point = Point(sample), point.date >= trip.start, point.date <= trip.end { points.append(point) }
            }
            guard !points.isEmpty else { throw CarDawarichError.route }
            self.trip = trip.id
            self.archive = archive
            self.tracker = tracker
            self.points = points
            scope = CarDawarich.digest([account, tracker, trip.id.uuidString, archive.uuidString].joined(separator: "|"))
        }

        func matches(_ item: Trip) -> Bool { item.id == trip && item.sampleArchive == archive }
    }

    struct Progress: Equatable, Codable {
        var count = 0
        var uncertain = 0
        var last: Date?
    }

    struct Checkpoint {
        private let file: URL
        private let total: Int

        init(directory: URL, route: Route) {
            file = directory.appendingPathComponent("Dawarich", isDirectory: true)
                .appendingPathComponent(route.scope + ".json")
            total = route.points.count
        }

        func load() throws -> Progress {
            do {
                let progress = try JSONDecoder().decode(Progress.self, from: Data(contentsOf: file))
                guard (0...total).contains(progress.count),
                      (0...min(100, total - progress.count)).contains(progress.uncertain) else {
                    throw CarDawarichError.storage
                }
                return progress
            } catch CocoaError.fileReadNoSuchFile { return Progress() }
            catch { throw CarDawarichError.storage }
        }

        func save(_ value: Progress) throws {
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                let bytes = try JSONEncoder().encode(value)
                #if os(iOS)
                try bytes.write(to: file, options: [.atomic, .completeFileProtection])
                #else
                try bytes.write(to: file, options: .atomic)
                #endif
            } catch { throw CarDawarichError.storage }
        }
    }

    /// Called only after explicit confirmation for this exact route and offset.
    /// Mark a request as in flight before sending. Even a process exit cannot
    /// turn an ambiguous response into a silent retry or an acknowledgement.
    static func deliver(_ route: Route, from expected: Progress, directory: URL,
                        active: () async -> Bool, send: (Data) async throws -> Data,
                        updated: (Progress) async -> Void) async throws -> Progress {
        let checkpoint = Checkpoint(directory: directory, route: route)
        var progress = try checkpoint.load()
        guard progress == expected else { throw CarDawarichError.changed }
        while progress.count < route.points.count {
            try Task.checkCancellation()
            guard await active() else { throw CarDawarichError.changed }
            let end = min(progress.count + 100, route.points.count)
            let payload = try Self.payload(route.points[progress.count..<end], tracker: route.tracker)
            progress.uncertain = end - progress.count
            try checkpoint.save(progress)
            try Task.checkCancellation()
            let reply = try await send(payload)
            guard Self.confirmed(reply, count: progress.uncertain) else { throw CarDawarichError.answer }
            progress.count = end
            progress.uncertain = 0
            progress.last = Date()
            try checkpoint.save(progress)
            await updated(progress)
        }
        return progress
    }
}
