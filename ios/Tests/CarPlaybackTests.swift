import Foundation
import XCTest
@testable import SpurfalkeKit

final class CarPlaybackTests: XCTestCase {
    let epoch = Date(timeIntervalSince1970: 1_700_000_000)
    private var directory: URL!
    private var store: CarJournalStore { CarJournalStore(file: directory.appendingPathComponent("CAR.json")) }

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func sample(_ time: Double, _ x: Double, _ flow: Double = 2) -> CarSample {
        let fix = Fix(time: epoch.addingTimeInterval(time), latitude: 0, longitude: x/111194.92664, kmh: 36, accuracy: 3)
        return CarSample(fix, readings: [0x5E:flow,0x9D:1,0x42:13], diesel:true)
    }

    private func recorded(_ samples: [CarSample], metres: Double = 400) -> Trip {
        var t = Trip(id: UUID(), start: samples.first!.time, end: samples.last!.time, metres: metres, vehicle: "CAR")
        t.samples = samples
        t.purpose = .business
        t.note = "Büro"
        var fuel = FuelMeasurement()
        for (i,s) in samples.enumerated() {
            fuel.accept(s, after: i == 0 || s.newLeg == true ? nil : samples[i-1])
        }
        t.measurement = fuel
        return t
    }

    func testPacingAtFiveTimesAndGapLimits() throws {
        let model = CarPlayback([sample(0,0), sample(0.1,2), sample(1.1,10), sample(21.1,22)])
        XCTAssertNil(model.delay(after: -1))
        XCTAssertEqual(model.delay(after: 0), 0.06)
        XCTAssertEqual(try XCTUnwrap(model.delay(after: 1)), 0.2, accuracy: 0.00001)
        XCTAssertEqual(model.delay(after: 2), 1)
        XCTAssertNil(model.delay(after: 3))
        XCTAssertNil(CarPlayback([]).delay(after: 0))
        XCTAssertNil(CarPlayback([sample(0,0)]).delay(after: 0))
    }

    func testCutRequiresValidTimestampAndGPSTrack() throws {
        var rows = [sample(0,0),sample(1,10),sample(2,20)]
        let trip = recorded(rows)
        let model = CarPlayback(rows)
        for i in [-1,0,2,3,200] { XCTAssertNil(model.cut(trip, at:i)) }
        XCTAssertEqual(model.cut(trip, at:1)?.date, rows[1].time)
        rows[1].longitude = nil
        XCTAssertNil(CarPlayback(rows).cut(trip, at:1))
        rows[1] = sample(0,10)
        XCTAssertNil(CarPlayback(rows).cut(trip, at:1))
        rows[1] = sample(3,10)
        XCTAssertNil(CarPlayback(rows).cut(trip, at:1))
        var incomplete = trip
        incomplete.measurement?.points = 1
        XCTAssertNil(model.cut(incomplete, at:1))
    }

    func testDistanceWeightSuppressesJumpsAndFallsBackToPointCount() throws {
        let rows = [sample(0,0), sample(1,10), sample(2,1100), sample(32,1400), sample(33,1430)]
        let cut = try XCTUnwrap(CarPlayback(rows).cut(recorded(rows), at: 2))
        XCTAssertEqual(cut.firstMetres, 100, accuracy: 0.001)
        XCTAssertEqual(cut.secondMetres, 300, accuracy: 0.001)
        let still = (0...4).map { sample(Double($0),0) }
        XCTAssertEqual(CarPlayback(still).cut(recorded(still), at:1)?.firstMetres, 100)
    }

    func testSplitReopenAndJoinConserveDistancesReadingsAndFuel() throws {
        let rows = (0...40).map { sample(Double($0),Double($0*10),$0 < 20 ? 2 : 5) }
        let source = recorded(rows)
        var journal = Journal()
        journal.finish(source)
        let receipt = try XCTUnwrap(Fill(date: epoch, odometer: 120, litres: 4, cost: 8, full: true))
        XCTAssertTrue(journal.append(receipt))
        journal = try store.write(journal, removing: [])
        let original = try XCTUnwrap(journal.trips.first)
        let cut = try XCTUnwrap(CarPlayback(rows).cut(original, at: 20))
        let ready = try CarTripSplit(original: original, cut: cut).prepare(using: store, purpose: .commute, note: "Termin")
        XCTAssertEqual(try store.samples(for: original), rows)
        let written = try ready.commit(in: journal, receipts: [receipt.id])
        let saved = try store.load()
        XCTAssertEqual(written, saved)
        XCTAssertEqual(saved.trips.count, 2)
        XCTAssertThrowsError(try store.samples(for: original))
        let a = saved.trips[1], b = saved.trips[0]
        XCTAssertEqual(a.id, original.id)
        XCTAssertNotEqual(a.id,b.id)
        XCTAssertEqual(a.end, cut.date)
        XCTAssertEqual(b.start, cut.date)
        XCTAssertEqual(b.end, original.end)
        XCTAssertEqual(a.metres + b.metres, original.metres, accuracy: 1e-8)
        XCTAssertEqual(saved.fills[0].assignedTrip, a.id)
        XCTAssertEqual(a.note,"Termin")
        XCTAssertEqual(b.note,"")
        XCTAssertEqual([a.purpose,b.purpose],[.commute,.commute])
        let left = try store.samples(for:a), right = try store.samples(for:b)
        XCTAssertEqual(left + right,rows)
        XCTAssertEqual(right.first?.time,cut.date)
        XCTAssertEqual(a.measurement?.points,20)
        XCTAssertEqual(b.measurement?.points,21)
        let pair = try XCTUnwrap(CarTripJoin(journal:saved, startingAt:a.id))
        let merged = try pair.prepare(using:store, purpose:a.purpose, note:a.note).commit(in:saved)
        let result = try XCTUnwrap(merged.trips.first)
        let fuel = try XCTUnwrap(result.measurement)
        let reference = try XCTUnwrap(original.measurement)
        XCTAssertEqual(fuel.litres,reference.litres,accuracy:1e-10)
        XCTAssertEqual(fuel.matched,reference.matched,accuracy:1e-8)
        XCTAssertEqual(fuel.sources[0].points,reference.points)
        XCTAssertEqual(fuel.differences[0].litres,reference.differences[0].litres,accuracy:1e-10)
        XCTAssertEqual(try store.samples(for:result).map(\.time),rows.map(\.time))
    }

    func testSplitAcrossJoinedPauseDoesNotAddDistanceOrFuel() throws {
        var rows = [sample(0,0),sample(1,10),sample(4,70),sample(5,100)]
        rows[2].newLeg = true
        var trip = recorded(rows)
        trip.joinedPause = 3
        trip.interrupted = true
        let cut = try XCTUnwrap(CarPlayback(rows).cut(trip, at:2))
        XCTAssertEqual(cut.firstMetres,100,accuracy:0.001)
        XCTAssertEqual(cut.pauseBefore,3)
        var journal = Journal()
        journal.finish(trip)
        let ready = try CarTripSplit(original: trip, cut: cut).prepare(using: store, purpose:.personal, note:"")
        let updated = try ready.commit(in: journal)
        XCTAssertEqual(updated.trips.last?.joinedPause,3)
        XCTAssertNil(updated.trips.first?.joinedPause)
        XCTAssertTrue(updated.trips.allSatisfy { $0.interrupted == true })
        for row in updated.trips {
            XCTAssertEqual(try XCTUnwrap(row.measurement).litres,2/3600.0,accuracy:1e-10)
        }
    }

    func testFailedOrStaleSplitNeverReplacesOriginal() throws {
        let rows = [sample(0,0),sample(1,10),sample(2,20)]
        var journal = Journal()
        journal.finish(recorded(rows))
        journal = try store.write(journal, removing: [])
        let trip = try XCTUnwrap(journal.trips.first)
        let cut = try XCTUnwrap(CarPlayback(rows).cut(trip,at:1))
        let split = CarTripSplit(original:trip,cut:cut)
        let other = CarJournalStore(file:directory.appendingPathComponent("other.json"))
        XCTAssertThrowsError(try split.prepare(using: other, purpose:.personal, note:""))
        let ready = try split.prepare(using: store, purpose:.personal, note:"")
        var changed = journal
        changed.trips[0].note = "Später bearbeitet"
        XCTAssertThrowsError(try ready.commit(in: changed))
        XCTAssertEqual(try store.load(),journal)
        XCTAssertEqual(try store.samples(for:trip),rows)
    }

    func testGPSOnlySplitMakesNoSensorHistory() throws {
        let rows = (0...6).map { i in CarSample(sample(Double(i), Double(i * 5)).fix!) }
        var trip = recorded(rows, metres: 30)
        trip.measurement = nil
        var journal = Journal()
        journal.finish(trip)
        let cut = try XCTUnwrap(CarPlayback(rows).cut(trip, at: 1))
        let ready = try CarTripSplit(original: trip, cut: cut).prepare(using: store, purpose: .open, note: "A")
        let result = try ready.commit(in: journal)
        XCTAssertTrue(result.trips.allSatisfy { $0.purpose == .open && $0.measurement == nil })
        XCTAssertEqual(try store.samples(for:result.trips[1]).count,1)
        XCTAssertEqual(try store.samples(for:result.trips[0]).count,6)
        XCTAssertEqual(result.trips[1].metres,5,accuracy:0.001)
        XCTAssertEqual(try store.load(),result)
    }

    func testRepeatedCutsPreserveTotalsAndOrderWithMissingReadings() throws {
        var rows = (0...50).map { sample(Double($0),Double($0*10),3) }
        rows[9].readings = nil
        rows[33].readings = nil
        let original = recorded(rows,metres:500)
        var journal = Journal()
        journal.finish(original)
        journal = try store.write(journal,removing:[])
        for i in [35,17,9] {
            let first = try XCTUnwrap(journal.trips.last)
            let model = CarPlayback(try store.samples(for:first))
            let cut = try XCTUnwrap(model.cut(first,at:i))
            let ready = try CarTripSplit(original:first,cut:cut).prepare(using:store,purpose:first.purpose,note:first.note)
            journal = try ready.commit(in:journal)
        }
        let final = try store.load()
        XCTAssertEqual(final.trips.count,4)
        XCTAssertEqual(final.trips.reduce(0) { $0 + $1.metres },500,accuracy:1e-8)
        XCTAssertEqual(try final.trips.reversed().flatMap { try store.samples(for:$0) },rows)
        var stats = FuelMeasurement()
        for trip in final.trips { try stats.addLeg(XCTUnwrap(trip.measurement)) }
        let expected = try XCTUnwrap(original.measurement)
        XCTAssertEqual(stats.moving,expected.moving)
        XCTAssertEqual(stats.covered,expected.covered)
        XCTAssertEqual(stats.litres,expected.litres,accuracy:1e-9)
        XCTAssertEqual(stats.points,expected.points)
        XCTAssertEqual(stats.withOBD,expected.withOBD)
        XCTAssertEqual(stats.sources[0].points,expected.sources[0].points)
    }
}
