import Foundation
import XCTest
@testable import SpurfalkeKit

final class CarTests: XCTestCase {
    func testOpenPurposeAndLegacyPrivateClassification() throws {
        var recorder = TripRecorder()
        for i in 0...12 {
            let point = fix(Double(i), Double(i * 10))
            _ = recorder.record(point, now: point.time, vehicle: "CAR")
        }
        var trip = try XCTUnwrap(recorder.finish())
        XCTAssertEqual(trip.purpose, .open)
        trip.purpose = .business
        XCTAssertNil(trip.unassigned)
        trip.purpose = .open
        XCTAssertFalse(trip.business)
        XCTAssertTrue(String(decoding: JournalCSV.trips([trip], notes: false).encoded(), as: UTF8.self).contains(";Offen;"))
        var legacy = trip
        legacy.unassigned = nil
        XCTAssertEqual(try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(legacy)).purpose, .personal)
        recorder.guided = true
        _ = recorder.record(fix(0,0), now: epoch, vehicle: "CAR")
        XCTAssertEqual(recorder.current?.purpose, .open)
    }

    func testReceiptBelongsToOneTripAndSurvivesJoin() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CarJournalStore(file: root.appendingPathComponent("CAR.json"))
        let first = leg(0,0), next = leg(10,100)
        var journal = Journal()
        journal.finish(first)
        journal.finish(next)
        let a = try XCTUnwrap(Fill(date: epoch, odometer: 100, litres: 16, cost: 15, full: true))
        let b = try XCTUnwrap(Fill(date: epoch, odometer: 200, litres: 8, cost: 10, full: true))
        XCTAssertTrue(journal.append(a))
        XCTAssertTrue(journal.append(b))
        journal.setReceipts([a.id], for: UUID())
        XCTAssertTrue(journal.fills.allSatisfy { $0.assignedTrip == nil })
        journal.setReceipts([a.id], for: first.id)
        XCTAssertEqual(journal.availableReceipts(for: next.id).map(\.id), [b.id])
        journal.setReceipts([a.id,b.id], for: next.id)
        XCTAssertEqual(journal.fills.map(\.assignedTrip), [next.id, first.id])
        journal.setReceipts([], for: first.id)
        XCTAssertNil(journal.fills[1].assignedTrip)
        journal = try store.write(journal, removing: [])
        let pair = try XCTUnwrap(CarTripJoin(journal: journal, startingAt: first.id))
        let ready = try pair.prepare(using: store, purpose: .personal, note: "")
        journal = try ready.commit(in: journal, receipts: [a.id])
        XCTAssertEqual(try store.load().fills.map(\.assignedTrip), [first.id, first.id])
        XCTAssertEqual(journal.lastConsumption, 8)
        journal.undoLastFill()
        journal.reassignReceipts(from: first.id, to: nil)
        XCTAssertEqual(journal.fills, [a])
    }

    func testJournalPeriodComparisonNewYearInVienna() throws {
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2025-12-31T23:00:00Z"))
        func drive(_ days: Double, _ kilometres: Double, _ purpose: CarPurpose) -> Trip {
            let date = start.addingTimeInterval(days * 86400)
            var trip = Trip(id: UUID(), start: date, end: date, metres: kilometres * 1000, vehicle: "CAR")
            trip.purpose = purpose
            return trip
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Vienna"))
        let trips = [drive(-500,90,.open), drive(-50,8,.business), drive(-1,4,.personal),
                     drive(0,1,.open), drive(2,2,.personal), drive(4,3,.business), drive(5,4,.commute),
                     drive(31,20,.open)]
        let result = CarPeriodComparison(trips, at: start, calendar: cal)
        XCTAssertEqual(result.byPurpose, [.open:1,.personal:2,.business:3,.commute:4])
        XCTAssertEqual(result.month, 10)
        XCTAssertEqual(result.previousMonth, 4)
        XCTAssertEqual(result.year, 30)
        XCTAssertEqual(result.previousYear, 12)
    }

    func testLocalDestinationsCountSavedArrivalsWithoutRetainingHistory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CarJournalStore(file: root.appendingPathComponent("CAR.json"))
        var journal = Journal()
        for x in [0.0,119,-119,121,450,460,470,445] { journal.trips.append(leg(0,x)) }
        var partial = leg(0,0)
        partial.interrupted = true
        journal.trips.append(partial)
        var noPosition = leg(0,0)
        noPosition.samples?[1].latitude = nil
        journal.trips.append(noPosition)
        var missing = leg(0,0)
        missing.samples = nil
        missing.sampleArchive = UUID()
        journal.trips.append(missing)
        journal = try store.write(journal, removing: [])
        let result = try FrequentDestinations(trips: journal.trips, store: store)
        XCTAssertEqual(result.matches.map(\.visits), [4,3])
        XCTAssertEqual(result.unreadable, 1)
        XCTAssertNil(journal.places)
        let arrival = try XCTUnwrap(result.matches.last)
        XCTAssertFalse(journal.addFavorite(named: " ", at: arrival.point))
        XCTAssertTrue(journal.addFavorite(named: "  Büro ", at: arrival.point))
        XCTAssertFalse(journal.addFavorite(named: "büro", at: arrival.point))
        XCTAssertFalse(journal.addFavorite(named: "Radar", at: arrival.point))
        XCTAssertFalse(journal.addFavorite(named: "gefahr", at: arrival.point))
        XCTAssertFalse(journal.addFavorite(named: " PARKEN ", at: arrival.point))
        XCTAssertEqual(journal.places?.map(\.title), ["Büro"])
        let old = Array(repeating: partial, count: 300) + journal.trips
        XCTAssertTrue(try FrequentDestinations(trips: old, store: store).matches.isEmpty)
    }

    private func leg(_ time: Double, _ offset: Double, flow: Double = 2) -> Trip {
        let start = fix(time, offset), end = fix(time + 1, offset + 10)
        var trip = Trip(id: UUID(), start: start.time, end: end.time, metres: 10, vehicle: "CAR")
        let a = CarSample(start, readings: [0x5E:flow, 0x9D:1], diesel: true)
        let b = CarSample(end, readings: [0x5E:flow, 0x9D:1], diesel: true)
        trip.samples = [a,b]
        var data = FuelMeasurement()
        data.accept(a, after: nil)
        data.accept(b, after: a)
        trip.measurement = data
        return trip
    }

    func testJoinCombinesArchivesWithoutInventingDistanceOrFuel() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CarJournalStore(file: root.appendingPathComponent("CAR.json"))
        var journal = Journal()
        let first = leg(0,0)
        var second = leg(3,30, flow: 4)
        second.note = "  Rückfahrt  "
        journal.finish(first)
        journal.finish(second)
        journal = try store.write(journal, removing: [])
        let pair = try XCTUnwrap(CarTripJoin(journal: journal, startingAt: first.id))
        XCTAssertEqual(pair.gap, 2)
        let ready = try pair.prepare(using: store, purpose: .business, note: "Termin ")
        XCTAssertEqual(try store.samples(for: pair.first), first.samples)
        XCTAssertEqual(try store.samples(for: pair.next), second.samples)
        // A separate change while the samples load must survive the join.
        journal.recognizeCommute = true
        let saved = try ready.commit(in: journal)
        XCTAssertEqual(try store.load(), saved)
        XCTAssertEqual(saved.recognizeCommute, true)
        XCTAssertEqual(saved.trips.count, 1)
        let joined = try XCTUnwrap(saved.trips.first)
        XCTAssertEqual(joined.id, first.id)
        XCTAssertEqual(joined.seconds, 4)
        XCTAssertEqual(joined.joinedPause, 2)
        XCTAssertEqual(joined.metres, 20)
        XCTAssertEqual(joined.note, "Termin Rückfahrt")
        XCTAssertEqual(joined.purpose, .business)
        let stats = try XCTUnwrap(joined.measurement)
        XCTAssertEqual(stats.moving, 2)
        XCTAssertEqual(stats.covered, 2)
        XCTAssertEqual(stats.points, 4)
        XCTAssertEqual(stats.withOBD, 4)
        XCTAssertEqual(stats.litres, 6 / 3600.0, accuracy: 1e-10)
        XCTAssertEqual(stats.sources[0].points, 4)
        XCTAssertEqual(stats.differences[0].metres, 20, accuracy: 0.001)
        let samples = try store.samples(for: joined)
        XCTAssertEqual(samples.compactMap { $0.readings?[0x5E] }, [2,2,4,4])
        XCTAssertEqual(CarSample.routeSegments(samples).map(\.count), [2,2])
        XCTAssertThrowsError(try store.samples(for: pair.first))
        XCTAssertThrowsError(try store.samples(for: pair.next))
        XCTAssertThrowsError(try ready.commit(in: saved))
        XCTAssertEqual(try store.load(), saved)
    }

    func testJoinRejectsStaleSelectionAndOverlap() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CarJournalStore(file: root.appendingPathComponent("CAR.json"))
        var journal = Journal()
        let first = leg(0,0), next = leg(3,30)
        journal.finish(first)
        journal.checkpoint(next)
        XCTAssertNil(CarTripJoin(journal: journal, startingAt: first.id))
        journal.finish(next)
        journal = try store.write(journal, removing: [])
        XCTAssertNil(CarTripJoin(journal: journal, startingAt: next.id))
        let pair = try XCTUnwrap(CarTripJoin(journal: journal, startingAt: first.id))
        let ready = try pair.prepare(using: store, purpose: .commute, note: "")
        var changed = journal
        changed.trips[0].note = "Spätere Änderung"
        XCTAssertThrowsError(try ready.commit(in: changed))
        changed.trips.insert(leg(1.5,15), at: 1)
        XCTAssertThrowsError(try ready.commit(in: changed))
        changed.trips[2].end = epoch.addingTimeInterval(2)
        XCTAssertNil(CarTripJoin(journal: changed, startingAt: first.id))
        XCTAssertEqual(try store.load(), journal)
        XCTAssertEqual(try store.samples(for: pair.first), first.samples)
        XCTAssertEqual(try store.samples(for: pair.next), next.samples)
    }

    func testJoinRejectsMissingSamplesBeforePublishing() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CarJournalStore(file: root.appendingPathComponent("CAR.json"))
        var journal = Journal()
        let first = leg(0,0)
        var next = leg(3,30)
        next.samples = nil
        next.sampleArchive = UUID()
        journal.finish(first)
        journal.finish(next)
        journal = try store.write(journal, removing: [])
        let pair = try XCTUnwrap(CarTripJoin(journal: journal, startingAt: first.id))
        XCTAssertThrowsError(try pair.prepare(using: store, purpose: .personal, note: ""))
        XCTAssertEqual(try store.load(), journal)
        XCTAssertEqual(try store.samples(for: pair.first), first.samples)
    }

    func testRepeatedJoinRespectsPrivacyAndRecoveredStatus() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CarJournalStore(file: root.appendingPathComponent("CAR.json"))
        var journal = Journal()
        var first = leg(0,0)
        first.samples = nil
        first.measurement = nil
        var next = leg(5,50)
        next.samples = next.samples?.map { item in
            var row = item
            row.latitude = nil
            row.longitude = nil
            return row
        }
        journal.finish(first)
        journal.finish(next)
        journal.checkpoint(leg(13,130))
        journal.recoverInterruptedTrip()
        journal = try store.write(journal, removing: [])
        for _ in 1...2 {
            let pair = try XCTUnwrap(CarTripJoin(journal: journal, startingAt: first.id))
            journal = try pair.prepare(using: store, purpose: .personal, note: "").commit(in: journal)
        }
        let result = try XCTUnwrap(store.load().trips.first)
        XCTAssertEqual(result.joinedPause, 11)
        XCTAssertEqual(result.interrupted, true)
        XCTAssertEqual(result.metres, 30)
        XCTAssertEqual(result.seconds, 14)
        let saved = try store.samples(for: result)
        XCTAssertEqual(saved.count, 4)
        XCTAssertNil(saved.first?.fix)
        XCTAssertEqual(CarSample.routeSegments(saved).map(\.count), [2])
        XCTAssertEqual(FuelAnalysis(trips: [result]).accepted, 0)
    }

    func testGarageServiceByEitherLimit() throws {
        let tomorrow = epoch.addingTimeInterval(86_400)
        let row = try XCTUnwrap(CarReminder(kind: "Pickerl", day: tomorrow, km: 1000))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        XCTAssertFalse(row.due(at: epoch, odometer: nil, calendar: calendar))
        XCTAssertFalse(row.due(at: epoch, odometer: 999.9, calendar: calendar))
        XCTAssertTrue(row.due(at: epoch, odometer: 1000, calendar: calendar))
        XCTAssertTrue(row.due(at: calendar.startOfDay(for: tomorrow), odometer: nil, calendar: calendar))
        let only = try XCTUnwrap(CarReminder(kind: "Service", day: nil, km: 10))
        XCTAssertFalse(only.due(at: tomorrow, odometer: nil))
        XCTAssertTrue(only.due(at: epoch, odometer: 11))
        XCTAssertNil(CarReminder(kind: "Reifen", day: nil, km: nil))
        XCTAssertNil(CarReminder(kind: "Reifen", day: nil, km: 0))
        XCTAssertNil(CarReminder(kind: "Reifen", day: epoch, km: .nan))
    }

    func testGarageAmountsAndLocalYearBoundary() throws {
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2025-12-31T23:00:00Z"))
        let earlier = start.addingTimeInterval(-1)
        var journal = Journal()
        func row(_ euros: String, on day: Date) -> CarExpense? {
            CarExpense(kind: "Reifen", day: day, euros: euros, note: "  Winter ")
        }
        for bad in ["-1", "", "1,23,4","NaN","0","0,004","10000000.01"] { XCTAssertNil(row(bad, on: start)) }
        let expense = try XCTUnwrap(row("1,005", on: start))
        XCTAssertEqual(expense.cents, 101)
        XCTAssertEqual(expense.note, "Winter")
        journal.expenses = [expense, try XCTUnwrap(row("12.34", on: earlier))]
        for price in [12.5, nil] {
            XCTAssertTrue(journal.append(try XCTUnwrap(Fill(date: start, odometer: 145, litres: 4, cost: price, full: true))))
        }
        journal.finish(Trip(id: UUID(), start: earlier, end: start, metres: 75, vehicle: "CAR"))
        journal.finish(Trip(id: UUID(), start: start, end: start.addingTimeInterval(50), metres: 510, vehicle: "CAR"))
        let tz = try XCTUnwrap(TimeZone(identifier: "Europe/Vienna"))
        let overview = CarYear(2026, journal: journal, timeZone: tz)
        XCTAssertEqual(overview.km, 0.51)
        XCTAssertEqual(overview.fuel, 12.5)
        XCTAssertEqual(overview.other, 1.01)
        XCTAssertEqual(overview.months[0].total, 13.51, accuracy: 1e-8)
        let older = CarYear(2025, journal: journal, timeZone: tz)
        XCTAssertEqual(older.months[11].total, 12.34)
        XCTAssertEqual(older.km, 0.075)
        XCTAssertEqual(try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal)), journal)
    }

    func testCommuteBothWaysRespectsOptInAndExport() throws {
        var journal = Journal()
        func places(_ offset: Double) -> [CarPlace] {
            [CarPlace(title: "Zuhause", latitude: 0, longitude: 0),
             CarPlace(title: "Arbeit", latitude: 0, longitude: fix(0,offset).longitude)]
        }
        func run(_ a: Double, _ b: Double) -> Trip {
            var trip = Trip(id: UUID(), start: epoch, end: epoch.addingTimeInterval(100), metres: abs(b-a), vehicle: "Auto")
            trip.samples = [CarSample(fix(0,a)), CarSample(fix(100,b))]
            return trip
        }
        journal.places = places(1000)
        XCTAssertFalse(journal.isCommute(run(0,1000)))
        journal.recognizeCommute = true
        XCTAssertTrue(journal.isCommute(run(199,1199)))
        XCTAssertTrue(journal.isCommute(run(999,-199)))
        XCTAssertFalse(journal.isCommute(run(201,1000)))
        XCTAssertFalse(journal.isCommute(run(0,500)))
        var partial = run(0,1000)
        partial.interrupted = true
        XCTAssertFalse(journal.isCommute(partial))
        var noGPS = run(0,1000)
        noGPS.samples?[0].latitude = nil
        XCTAssertFalse(journal.isCommute(noGPS))
        journal.places = places(399)
        XCTAssertFalse(journal.isCommute(run(0,399)))
        journal.places = places(1000)
        journal.finish(run(1000,0))
        XCTAssertEqual(journal.trips.first?.purpose, .commute)
        XCTAssertTrue(String(decoding: journal.exportTrips().encoded(), as: UTF8.self).contains("Arbeitsweg"))
        XCTAssertEqual(journal.exportTrips(businessOnly: true).count, 0)
        journal.trips[0].purpose = .business
        XCTAssertEqual(journal.exportTrips(businessOnly: true).count, 1)
        journal.trips[0].purpose = .personal
        XCTAssertEqual(journal.trips[0].purposeTitle, "Privat")
    }

    func testAddressBucketsAndUmlauts() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("app/src/main/assets/austria.addr")
        XCTAssertEqual(CarAddresses.fold("  Straße, Brücke"), "strasse bruecke")
        XCTAssertTrue(CarAddresses.similar("hauptplazt", "hauptplatz"))
        let hits = CarAddresses.lookup("Graz Hauptplatz 1", near: nil, url: url)
        XCTAssertEqual(hits.first?.title, "Hauptplatz 1 · 8010 Graz")
        XCTAssertEqual(hits.map(\.title), ["Hauptplatz 1 · 8010 Graz", "Hauptplatz 1 · 8401 Kalsdorf bei Graz"])
        XCTAssertTrue(CarAddresses.lookup("Hauptplatz", near: nil, url: url).isEmpty)
    }
    func testAustrianOfflineIndex() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("app/src/main/assets/austria.limits")
        let limits = try XCTUnwrap(CarLimits(url: url))
        let point = Fix(time: Date(), latitude: 47.073878, longitude: 15.421767, kmh: 50, accuracy: 3)
        XCTAssertEqual(limits.lookup(point, course: 68), 50)
        XCTAssertEqual(limits.lookup(point, course: 248), 50)
        let links = limits.roads(around: point)
        XCTAssertTrue(links.contains { $0.major && $0.x < 0 && $0.endX > 0 && $0.y > 0 && $0.endY < 0 })
        let uncertain = Fix(time: Date(), latitude: point.latitude, longitude: point.longitude, kmh: 50, accuracy: 19)
        XCTAssertNil(limits.lookup(uncertain, course: 68))
        XCTAssertNil(limits.lookup(fix(0,0), course: nil))
        XCTAssertTrue(limits.roads(around: fix(0,0)).isEmpty)
    }
    let epoch = Date(timeIntervalSince1970: 1_700_000_000)
    func testArchivedTrackSurvivesEditsAndIsRemovedWithTrip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CarJournalStore(file: root.appendingPathComponent("CAR.json"))
        var old = Journal()
        var trip = Trip(id: UUID(), start: epoch, end: epoch.addingTimeInterval(30), metres: 300, vehicle: "CAR")
        trip.samples = [CarSample(fix(0,0), readings: [13:36]), CarSample(fix(30,300))]
        old.finish(trip)
        try old.write(to: store.file)
        var journal = try store.write(store.load(), removing: [])
        let key = try XCTUnwrap(journal.trips.first?.sampleArchive)
        XCTAssertNil(journal.trips.first?.samples)
        let index = String(decoding: try Data(contentsOf: store.file), as: UTF8.self)
        XCTAssertFalse(index.contains("latitude"))
        XCTAssertFalse(index.contains("readings"))
        journal.trips[0].note = "Test"
        _ = try store.write(journal, removing: [])
        var loaded = try store.load()
        XCTAssertEqual(loaded.trips.first?.sampleArchive, key)
        XCTAssertEqual(try store.samples(for: loaded.trips[0]), trip.samples)
        let second = CarJournalStore(file: root.appendingPathComponent("CAR2.json"))
        XCTAssertThrowsError(try second.samples(for: loaded.trips[0]))
        let removed = loaded.trips.removeFirst()
        _ = try store.write(loaded, removing: [key])
        XCTAssertThrowsError(try store.samples(for: removed))
        XCTAssertTrue(try store.load().trips.isEmpty)
    }

    func testRecoveredCheckpointRetainsMatchingSamples() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CarJournalStore(file: root.appendingPathComponent("CAR.json"))
        var journal = Journal()
        var trip = Trip(id: UUID(), start: epoch, end: epoch.addingTimeInterval(30), metres: 300, vehicle: "CAR")
        trip.samples = [CarSample(fix(0,0)), CarSample(fix(30,300))]
        journal.checkpoint(trip)
        _ = try store.write(journal, removing: [])
        var restored = try store.load()
        XCTAssertEqual(restored.pendingTrip, trip)
        XCTAssertTrue(restored.recoverInterruptedTrip())
        _ = try store.write(restored, removing: [])
        let closed = try XCTUnwrap(store.load().trips.first)
        XCTAssertEqual(closed.interrupted, true)
        XCTAssertEqual(try store.samples(for: closed), trip.samples)
    }
    func testTankOdometerGapsManualAndOBD() throws {
        var book = Journal()
        func add(_ t: Double, _ km: Double?, _ litres: Double, _ full: Bool) throws {
            var fill = try XCTUnwrap(Fill(date: epoch.addingTimeInterval(t), odometer: km ?? book.fills.first?.odometer ?? 0,
                                          litres: litres, cost: nil, full: full))
            fill.withoutOdometer = km == nil
            XCTAssertTrue(book.append(fill))
        }
        try add(0, 1000, 50, true)
        try add(1, nil, 15, true)
        XCTAssertNil(book.lastFuelPeriod)
        let latest = try XCTUnwrap(book.fills.first)
        XCTAssertNil(FuelProfileProposal(latest: latest, period: nil, odometer: "", rate: "", distance: "").odometer)
        try add(2, 1500, 15, true)
        XCTAssertEqual(book.lastConsumption, 6)
        try add(3, nil, 2, false)
        let text = String(decoding: JournalCSV.fills(book.fills).encoded(), as: UTF8.self)
        XCTAssertTrue(text.contains(";;15,000;;Voll"))
        func estimate(_ manual: Double?, _ sensor: Double?) -> CarTank {
            CarTank(book: book, live: nil, capacity: 50, rate: 6, odometer: 1600,
                    manualPercent: manual, distance: 100, manualDate: manual == nil ? nil : epoch.addingTimeInterval(4), sensor: sensor)
        }
        XCTAssertEqual(estimate(nil, nil).litres, 46)
        XCTAssertEqual(estimate(80, nil).litres, 34)
        XCTAssertEqual(estimate(80, 60).litres, 30)
        XCTAssertEqual(estimate(80, 60).range, 500)
    }
    func fix(_ t: Double, _ x: Double, _ kmh: Double = 36) -> Fix {
        Fix(time: epoch.addingTimeInterval(t), latitude: 0, longitude: x / 111194.92664, kmh: kmh, accuracy: 3)
    }

    func testPriceAndCompleteIntervals() throws {
        var journal = Journal()
        func fill(_ day: Double, _ km: Double, _ amount: Double, _ cost: Double?, _ grade: FuelGrade, _ full: Bool) throws {
            var f = try XCTUnwrap(Fill(date: epoch.addingTimeInterval(-day * 86400), odometer: km, litres: amount, cost: cost, full: full))
            f.grade = grade
            XCTAssertTrue(journal.append(f))
        }
        try fill(370, 0, 40, 80, .diesel, true)
        try fill(33, 100, 10, 13, .premium, false)
        try fill(29, 500, 20, 32, .diesel, true)
        try fill(12, 1000, 25, nil, .diesel, true)
        try fill(0, 1100, 10, 15, .petrol95, false)
        let s = FuelStats(journal.fills, selection: .regular, now: epoch)
        XCTAssertEqual(s.rate, 5.5)
        XCTAssertEqual(s.all.perLitre, 112.0 / 60)
        XCTAssertEqual(s.month.perLitre, 1.6)
        XCTAssertEqual(s.year.count, 1)
        XCTAssertEqual(FuelStats(journal.fills, selection: .diesel, now: epoch).all.count, 3)
        XCTAssertTrue(String(decoding: JournalCSV.fills(journal.fills).encoded(), as: UTF8.self).contains(";Diesel Plus"))
    }

    func testFullCostAndOpenItems() throws {
        var inputs = CostInputs()
        func calculate() -> CarCosts { CarCosts(inputs, journal: Journal(), odometer: 25_000, selection: .all) }
        XCTAssertNil(calculate().total)
        inputs.values = [.price: "15.000", .value: "18000", .start: "5000", .rate: "6,0", .litrePrice: "1.649"]
        XCTAssertEqual(calculate().loss, 0)
        XCTAssertTrue(calculate().partial)
        XCTAssertEqual(try XCTUnwrap(calculate().total), 0.09894, accuracy: 1e-8)
        inputs.values.merge([.value:"13000", .repairs:"400", .oil:"150", .oilKm:"15.000", .service:"200",
                             .serviceKm:"20000", .fixed:"900", .annualKm:"15000"]) { _, b in b }
        XCTAssertFalse(calculate().partial)
        XCTAssertEqual(try XCTUnwrap(calculate().total), 0.29894, accuracy: 1e-8)
        XCTAssertNil(inputs.issue(odometer: 25_000))
        inputs.values[.oilKm] = "0"
        XCTAssertNotNil(inputs.issue(odometer: 25_000))
        XCTAssertNil(CostField.rate.number("1,2.1"))
        XCTAssertNil(CostField.rate.number("201"))
    }

    func testAnnualThreshold() {
        var trip = Trip(id: UUID(), start: epoch, end: epoch.addingTimeInterval(60), metres: 300_000, vehicle: "CAR")
        XCTAssertNil(CarCosts.projection([trip], now: epoch.addingTimeInterval(30 * 86400 - 1)))
        XCTAssertEqual(CarCosts.projection([trip], now: epoch.addingTimeInterval(30 * 86400)), 3650)
        trip.interrupted = true
        XCTAssertNil(CarCosts.projection([trip], now: epoch.addingTimeInterval(30 * 86400)))
    }

    func testFlowCoverageAndComparison() throws {
        var measurement = FuelMeasurement()
        var last: CarSample?
        for t in 0...30 {
            let item = CarSample(fix(Double(t), Double(t * 10)), readings: [0x5E:3.6, 0x9D:0.832 * 2], diesel: true)
            measurement.accept(item, after: last)
            last = item
        }
        XCTAssertEqual(try XCTUnwrap(measurement.rate(metres: 300)), 10, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(measurement.differences[0].rate), 10, accuracy: 0.0001)
        XCTAssertNil(measurement.rate(metres: 376))
        measurement.accept(CarSample(fix(40,400), readings:[0x5E:20]), after: last)
        XCTAssertNil(measurement.rate(metres: 300))
        XCTAssertEqual(measurement.litres, 0.03, accuracy: 0.000001)
    }

    func testZeroFlowInjectionAndClipping() throws {
        let v = [0x5E:0.0, 0xA2:15, 0x0C:2000, 0x10:18, 0x24:1.9999]
        let sample = CarSample(fix(0,0), readings: v, diesel: true, golf: true)
        XCTAssertEqual(sample.flows[0], 0)
        XCTAssertEqual(try XCTUnwrap(sample.flows[2]), 3.6 / 0.832, accuracy: 1e-6)
        XCTAssertNil(sample.flows[3])
        XCTAssertNil(CarSample(fix(0,0), readings: v, diesel: true).flows[2])
    }

    func testCodecSupportsAndConfiguredRanges() throws {
        var codec = OBDCodec()
        XCTAssertEqual(OBDCodec.signals.count, 88)
        XCTAssertEqual(OBDCodec.supported("41 00 80 00 00 01", base: 0), [1,32])
        XCTAssertEqual(codec.decode("7E8 03 41 0D 40 00 00 00 00", pid: 13), 64)
        XCTAssertEqual(codec.decode("010C\rSEARCHING...\r41 0C 1A F8\r>", pid: 12), 1726)
        XCTAssertNil(codec.decode("41 0C 01", pid: 12))
        XCTAssertEqual(codec.decode("41 24 80 00 00 00", pid: 36), 1)
        codec.expect([0x4F, 0x50])
        XCTAssertNil(codec.decode("41 24 80 00 00 00", pid: 36))
        _ = codec.decode("41 4F 20 00 00 00\r41 4F 01 00 00 00", pid: 0x4F)
        XCTAssertNil(codec.decode("41 24 80 00 00 00", pid: 36))
        _ = codec.decode("41 4F 20 00 00 00", pid: 0x4F)
        XCTAssertEqual(try XCTUnwrap(codec.decode("41 24 80 00 00 00", pid: 36)), 16, accuracy: 0.001)
        XCTAssertNil(codec.decode("41 10 01 01", pid: 16))
        _ = codec.decode("41 50 00 00 00 00", pid: 0x50)
        XCTAssertEqual(codec.decode("41 10 01 01", pid: 16), 2.57)
    }

    func testNoFutureValuesOrStaleSpeed() {
        var readings = SensorHistory()
        readings.add(35, pid: 13, time: epoch)
        readings.add(47, pid: 13, time: epoch.addingTimeInterval(8))
        XCTAssertEqual(readings.snapshot(at: epoch.addingTimeInterval(5))[13], 35)
        XCTAssertNil(readings.snapshot(at: epoch.addingTimeInterval(5), live: true)[13])
        XCTAssertNil(readings.snapshot(at: epoch.addingTimeInterval(6))[13])
    }

    func testBufferAndPrivacyAndTimeout() throws {
        var recorder = TripRecorder()
        for i in 0...30 {
            let point = fix(Double(i), Double(10 * i))
            _ = recorder.record(point, now: point.time, vehicle: "X")
            recorder.attach(CarSample(point, readings: [0x5E: 3.6]), history: false, sensors: true)
        }
        XCTAssertNil(recorder.expire(at: epoch.addingTimeInterval(329)))
        let trip = try XCTUnwrap(recorder.expire(at: epoch.addingTimeInterval(330)))
        XCTAssertEqual(trip.samples?.count, 31)
        XCTAssertEqual(try XCTUnwrap(trip.measurement?.rate(metres: trip.metres)), 10, accuracy: 0.001)
        let json = try JSONEncoder().encode(trip)
        XCTAssertFalse(String(decoding: json, as: UTF8.self).contains("latitude"))
        XCTAssertEqual(try JSONDecoder().decode(Trip.self, from: json), trip)
        XCTAssertFalse(String(decoding: CarSample.csv(trip.samples!), as: UTF8.self).contains("longitude"))
        XCTAssertNil(recorder.finish())
    }

    func testFullTrailAndGuidance() throws {
        var recorder = TripRecorder()
        recorder.guided = true
        var live = LiveTrace()
        live.trackingTrip = true
        for i in 0...3010 {
            let point = fix(Double(i), Double(i * 10))
            _ = recorder.record(point, now: point.time, vehicle: "Test")
            recorder.attach(CarSample(point), history: true, sensors: false)
            live.update(point, course: nil, now: point.time)
        }
        XCTAssertEqual(live.points.count, 3000)
        XCTAssertNil(live.nextExpiry)
        XCTAssertNil(recorder.expire(at: epoch.addingTimeInterval(4000)))
        XCTAssertEqual(recorder.finish()?.samples?.count, 3011)
    }
}
