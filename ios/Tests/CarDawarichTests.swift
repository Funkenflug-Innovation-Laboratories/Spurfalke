import XCTest
@testable import SpurfalkeKit

final class CarDawarichTests: XCTestCase {
    private let service = CarDawarich(address: CarHTTPSAddress("https://example.invalid/track/")!)
    private let tracker = "md-123456789012-abcdefghijkl"
    private let start = Date(timeIntervalSince1970: 1234)
    private var directory: URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    private func sample(_ second: Int) -> CarSample {
        CarSample(Fix(time: start.addingTimeInterval(Double(second)), latitude: 47.1, longitude: 15.2,
                      kmh: 72, accuracy: 5), readings: [12: 2500])
    }

    private func route(_ count: Int, directory: URL) throws -> CarDawarich.Route {
        let store = CarJournalStore(file: directory.appendingPathComponent("CAR.json"))
        var trip = Trip(id: UUID(), start: start, end: start.addingTimeInterval(Double(count)),
                        metres: Double(count) * 20, vehicle: "Nicht übertragen")
        trip.note = "Geheime Notiz"
        trip.samples = (0..<count).map { sample($0) }
        return try CarDawarich.Route(trip: store.archived(trip), store: store, tracker: tracker, account: "A")
    }

    private func count(_ body: Data) throws -> Int {
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        return try XCTUnwrap(json["locations"] as? [[String: Any]]).count
    }

    private func reply(_ n: Int) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["data": (1...n).map { ["id": $0] }])
    }

    func testTourLocationsMatchAndroidAndExcludePrivateFields() throws {
        let point = try XCTUnwrap(CarDawarich.Point(sample(0)))
        let data = try CarDawarich.payload([point][...], tracker: tracker)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["locations"])
        let rows = try XCTUnwrap(json["locations"] as? [[String: Any]])
        XCTAssertEqual(rows.count, 1)
        let feature = try XCTUnwrap(rows.first)
        XCTAssertEqual(Set(feature.keys), ["geometry", "type", "properties"])
        XCTAssertEqual(feature["type"] as? String, "Feature")
        let geometry = try XCTUnwrap(feature["geometry"] as? [String: Any])
        XCTAssertEqual(geometry["coordinates"] as? [Double], [15.2, 47.1])
        XCTAssertEqual(geometry["type"] as? String, "Point")
        let props = try XCTUnwrap(feature["properties"] as? [String: Any])
        XCTAssertEqual(Set(props.keys), ["timestamp", "speed", "horizontal_accuracy", "device_id"])
        XCTAssertEqual(props["speed"] as? Double, 20)
        XCTAssertEqual(props["horizontal_accuracy"] as? Double, 5)
        XCTAssertEqual(props["timestamp"] as? String, "1970-01-01T00:20:34Z")
        XCTAssertEqual(props["device_id"] as? String, tracker)
    }

    func testHTTPSAndResponseIdentityScope() throws {
        XCTAssertNil(CarHTTPSAddress("http://example.invalid"))
        XCTAssertNil(CarHTTPSAddress("https://example.invalid/../"))
        XCTAssertEqual(service.userURL.absoluteString, "https://example.invalid/track/api/v1/users/me")
        XCTAssertEqual(service.pointsURL.absoluteString, "https://example.invalid/track/api/v1/points")
        let id = try service.account(Data(#"{"id":123}"#.utf8))
        XCTAssertEqual(id, try service.account(Data(#"{"user":{"id":123}}"#.utf8)))
        XCTAssertNotEqual(id, try service.account(Data(#"{"id":124}"#.utf8)))
        let other = CarDawarich(address: CarHTTPSAddress("https://other.invalid")!)
        XCTAssertNotEqual(id, try other.account(Data(#"{"id":123}"#.utf8)))
        XCTAssertThrowsError(try service.account(Data("{}".utf8)))
        XCTAssertThrowsError(try service.account(Data("<html>login</html>".utf8)))
        let tracker = CarDawarich.tracker(device: UUID(uuidString: "12345678-9012-ABCD-ABCD-9876543210EF")!,
                                         vehicle: UUID(uuidString: "ABCDEF00-1234-ABCD-ABCD-9876543210EF")!)
        XCTAssertEqual(tracker, "md-123456789012-abcdef001234")
    }

    func testLegacyAccuracyIsOmittedAndSensorOnlyCaptureHasNoGPS() throws {
        var item = sample(0)
        item.horizontalAccuracy = nil
        let restored = try JSONDecoder().decode(CarSample.self, from: JSONEncoder().encode(item))
        let point = try XCTUnwrap(CarDawarich.Point(restored))
        let wire = try CarDawarich.payload([point][...], tracker: tracker)
        XCTAssertFalse(String(decoding: wire, as: UTF8.self).contains("accuracy"))
        item.latitude = nil
        XCTAssertNil(CarDawarich.Point(item))
        item.latitude = 91
        XCTAssertNil(CarDawarich.Point(item))
        item.latitude = 47
        item.longitude = .nan
        XCTAssertNil(CarDawarich.Point(item))
        XCTAssertThrowsError(try CarDawarich.payload(ArraySlice<CarDawarich.Point>(), tracker: tracker))
        XCTAssertThrowsError(try CarDawarich.payload(Array(repeating: point, count: 101)[...], tracker: tracker))
    }

    func testOnlyOriginalArchivedGPSPointsWithinTheTrip() throws {
        let dir = directory
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CarJournalStore(file: dir.appendingPathComponent("CAR.json"))
        var trip = Trip(id: UUID(), start: start, end: start.addingTimeInterval(2), metres: 30, vehicle: "")
        var noGPS = sample(1)
        noGPS.longitude = nil
        trip.samples = [sample(-1), sample(0), noGPS, sample(2), sample(3)]
        XCTAssertThrowsError(try CarDawarich.Route(trip: trip, store: store, tracker: tracker, account: "A"))
        let archived = try store.archived(trip)
        let result = try CarDawarich.Route(trip: archived, store: store, tracker: tracker, account: "A")
        XCTAssertTrue(result.matches(archived))
        XCTAssertFalse(result.matches(trip))
        XCTAssertEqual(result.points.map(\.date), [start, start.addingTimeInterval(2)])
        let other = try CarDawarich.Route(trip: archived, store: store, tracker: tracker, account: "B")
        XCTAssertNotEqual(other.scope, result.scope)
        trip.samples = [noGPS]
        XCTAssertThrowsError(try CarDawarich.Route(trip: store.archived(trip), store: store, tracker: tracker, account: "A"))
    }

    func testOnlyDistinctPositiveIDsConfirmAnEntireBatch() throws {
        for text in ["{}", "<html/>", #"{"data":[]}"#, #"{"data":[{"id":73}]}"#,
                     #"{"data":[{"id":73},{"id":73}]}"#, #"{"data":[{"id":73},{"id":0}]}"#,
                     #"{"success":false,"data":[{"id":1},{"id":2}]}"#] {
            XCTAssertFalse(CarDawarich.confirmed(Data(text.utf8), count: 2), text)
        }
        XCTAssertFalse(CarDawarich.confirmed(Data(#"{"data":[]}"#.utf8), count: 0))
        XCTAssertTrue(CarDawarich.confirmed(Data(#"{"data":[{"id":73}]}"#.utf8), count: 1))
        XCTAssertTrue(CarDawarich.confirmed(try reply(100), count: 100))
    }

    func testProgressOnlyAdvancesOnConfirmationAndDoesNotRepeat() async throws {
        let root = directory
        defer { try? FileManager.default.removeItem(at: root) }
        let item = try route(205, directory: root)
        let file = CarDawarich.Checkpoint(directory: root, route: item)
        let empty = try file.load()
        var batches = [Int](), confirmations = [Int]()
        let result = try await CarDawarich.deliver(item, from: empty, directory: root, active: { true }, send: { payload in
            let n = try self.count(payload)
            batches.append(n)
            XCTAssertEqual(try file.load().uncertain, n)
            return try self.reply(n)
        }, updated: { cursor in confirmations.append(cursor.count) })
        XCTAssertEqual(batches, [100, 100, 5])
        XCTAssertEqual(confirmations, [100, 200, 205])
        XCTAssertEqual(try file.load(), result)
        XCTAssertEqual(result.uncertain, 0)
        let prior = try await CarDawarich.deliver(item, from: result, directory: root, active: { true },
                                                 send: { _ in XCTFail(); return Data() }, updated: { _ in XCTFail() })
        XCTAssertEqual(prior, result)
        let state = try String(contentsOf: root.appendingPathComponent("Dawarich/" + item.scope + ".json"), encoding: .utf8)
        for word in [tracker, "Geheime Notiz", "Nicht übertragen", "latitude", "longitude", "speed", "device_id"] {
            XCTAssertFalse(state.contains(word))
        }
    }

    func testNetworkErrorKeepsUnconfirmedBatchAndRejectsAnOldCursor() async throws {
        let root = directory
        defer { try? FileManager.default.removeItem(at: root) }
        let item = try route(103, directory: root)
        let file = CarDawarich.Checkpoint(directory: root, route: item)
        let initial = try file.load()
        do {
            _ = try await CarDawarich.deliver(item, from: initial, directory: root, active: { true }, send: { data in
                if try self.count(data) == 3 { throw URLError(.networkConnectionLost) }
                return try self.reply(100)
            }, updated: { _ in })
            XCTFail()
        } catch { XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost) }
        let partial = try file.load()
        XCTAssertEqual(partial.count, 100)
        XCTAssertEqual(partial.uncertain, 3)
        do {
            _ = try await CarDawarich.deliver(item, from: initial, directory: root, active: { true },
                                              send: { _ in XCTFail(); return Data() }, updated: { _ in XCTFail() })
            XCTFail()
        } catch { XCTAssertEqual(error as? CarDawarichError, .changed) }
        let final = try await CarDawarich.deliver(item, from: partial, directory: root, active: { true }, send: { data in
            XCTAssertEqual(try self.count(data), 3)
            return try self.reply(3)
        }, updated: { _ in })
        XCTAssertEqual(final.count, 103)
        XCTAssertEqual(final.uncertain, 0)
    }

    func testAmbiguousResponseStopsBeforeNextBatchAndInactiveScopeCannotStart() async throws {
        let root = directory
        defer { try? FileManager.default.removeItem(at: root) }
        let item = try route(101, directory: root)
        let file = CarDawarich.Checkpoint(directory: root, route: item)
        let initial = try file.load()
        do {
            _ = try await CarDawarich.deliver(item, from: initial, directory: root, active: { false },
                                              send: { _ in XCTFail(); return Data() }, updated: { _ in XCTFail() })
            XCTFail()
        } catch { XCTAssertEqual(error as? CarDawarichError, .changed) }
        XCTAssertEqual(try file.load(), initial)
        do {
            _ = try await CarDawarich.deliver(item, from: initial, directory: root, active: { true },
                                              send: { _ in Data("{}".utf8) }, updated: { _ in XCTFail() })
            XCTFail()
        } catch { XCTAssertEqual(error as? CarDawarichError, .answer) }
        let stored = try file.load()
        XCTAssertEqual(stored.count, 0)
        XCTAssertEqual(stored.uncertain, 100)
    }
}
