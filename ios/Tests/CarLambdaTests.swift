import Foundation
import XCTest
@testable import SpurfalkeKit

final class CarLambdaTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
    private var directory: URL!
    private var store: CarJournalStore { CarJournalStore(file: directory.appendingPathComponent("CAR.json")) }

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }
    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// The Golf VII example from Android CAR's LegacyLambdaTest.
    private func recorded(_ seconds: Double, old: Bool, peak: Int = 20479, direct: Bool = false) -> Trip {
        let start = epoch.addingTimeInterval(seconds)
        var samples = [CarSample](), fuel = FuelMeasurement()
        for i in 0...30 {
            let code = Double(i < 2 ? peak : 3072)
            let lambda = old ? code / 32768 : code * 32 / 65535
            let point = Fix(time: start.addingTimeInterval(Double(i)),
                            latitude: Double(i) * 10 / 6371000 * 180 / .pi, longitude: 0, kmh: 36, accuracy: 3)
            var readings: [Int: Double] = [16: 18.096, 36: lambda]
            if direct { readings[0x5E] = 2.4 }
            let sample = CarSample(point, readings: readings, diesel: true, golf: true)
            fuel.accept(sample, after: samples.last)
            samples.append(sample)
        }
        var trip = Trip(id: UUID(), start: start, end: start.addingTimeInterval(30), metres: 300, vehicle: "Golf")
        trip.samples = samples
        trip.measurement = fuel
        return trip
    }

    func testOnlyForGolfVIIAndDieselSelection() {
        for model in ["VW Golf VII", "VW Golf VII Variant", "VW Golf VII GTD"] {
            for grade in FuelSelection.allCases {
                XCTAssertEqual(CarLambdaScale.eligible(model: model, selection: grade), grade.dieselFuel == true)
            }
        }
        for other in ["","VW Golf VIII","VW Golf VII GTI","Testwagen"] {
            XCTAssertFalse(CarLambdaScale.eligible(model: other, selection: .diesel))
        }
    }

    func testRequireLaterReferenceAndDoNotModifyArchives() throws {
        var journal = Journal()
        journal.trips = [recorded(1, old: true), recorded(50, old: false), recorded(90, old: true)]
        journal = try store.write(journal, removing: [])
        let early = journal.trips[0], reference = journal.trips[1], later = journal.trips[2]
        let saved = try Data(contentsOf: store.file)
        let points = try store.samples(for: early)
        let first = try CarLambdaIndex().scanned([early], store: store)
        XCTAssertNil(first.correction(for: early))
        XCTAssertNil(first.measurement(for: early)?.rate(metres: 300))
        let index = try first.scanned(journal.trips, store: store)
        XCTAssertNotNil(index.correction(for: early))
        XCTAssertNil(index.correction(for: reference))
        XCTAssertNil(index.correction(for: later))
        let rate = try XCTUnwrap(index.measurement(for: early)?.rate(metres: 300))
        XCTAssertEqual(rate, try XCTUnwrap(reference.measurement?.rate(metres: 300)), accuracy: 1e-8)
        let all = FuelAnalysis(trips: journal.trips, lambda: index)
        XCTAssertEqual(all.accepted, 2)
        XCTAssertEqual(all.recoveredTrips, 1)
        XCTAssertEqual(all.recoveredMetres, 300, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(all.rate), rate, accuracy: 1e-8)
        let next = try index.scanned(journal.trips.reversed(), store: store)
        XCTAssertEqual(next.measurement(for: early), index.measurement(for: early))
        XCTAssertEqual(try Data(contentsOf: store.file), saved)
        XCTAssertEqual(try store.samples(for: early), points)
        XCTAssertEqual(points.first?.readings?[0x24], 20479.0 / 32768)
    }

    func testRejectIncompleteMixedAndAmbiguousGrids() throws {
        var samples = try XCTUnwrap(recorded(0, old: true).samples)
        XCTAssertEqual(CarLambdaScale.detect(samples), .standard)
        XCTAssertEqual(CarLambdaScale.detect(Array(samples.prefix(9))), .unknown)
        XCTAssertEqual(CarLambdaScale.detect(Array(samples.dropFirst(1))), .unknown)
        XCTAssertEqual(CarLambdaScale.detect(Array(repeating: samples[0], count: 15)), .unknown)
        XCTAssertEqual(CarLambdaScale.detect(try XCTUnwrap(recorded(0, old: true, peak: 20478).samples)), .unknown)
        for value in [0.1051, 0, -0.5, .nan, .infinity, 20480.0 / 32768, 3072.0 * 32 / 65535] {
            samples[5].readings?[0x24] = value
            XCTAssertEqual(CarLambdaScale.detect(samples), .unknown)
        }
        samples[5].readings?[0x24] = nil
        XCTAssertEqual(CarLambdaScale.detect(samples), .standard)
        samples[0].readings?[0x51] = 1
        XCTAssertEqual(CarLambdaScale.detect(samples), .unknown)
        samples[0].readings?[0x51] = 4
        XCTAssertEqual(CarLambdaScale.detect(samples), .standard)
    }

    func testNoOverlappingInterruptedOrRemovedReference() throws {
        let early = try store.archived(recorded(0, old: true))
        let reference = try store.archived(recorded(31, old: false))
        let index = try CarLambdaIndex().scanned([early,reference], store: store)
        XCTAssertNotNil(index.correction(for: early))
        var partial = reference, empty = reference
        partial.interrupted = true
        empty.metres = 0
        for others in [[], [partial], [empty], [recorded(15,old:false)], [recorded(30,old:false)]] {
            let updated = try index.scanned([early] + others, store: store)
            XCTAssertNil(updated.correction(for: early))
        }
        var replacement = early
        replacement.sampleArchive = UUID()
        XCTAssertNil(index.correction(for: replacement))
        let missing = try index.scanned([replacement, reference], store: store)
        XCTAssertEqual(missing.unreadable, 1)
        XCTAssertNil(missing.correction(for: replacement))
    }

    func testProfileIsolationAndUnavailableArchives() throws {
        let early = try store.archived(recorded(0, old: true))
        let reference = try store.archived(recorded(31, old: false))
        let cached = try CarLambdaIndex().scanned([early,reference], store: store)
        let other = CarJournalStore(file: directory.appendingPathComponent("Other.json"))
        let second = try cached.scanned([early,reference], store: other)
        XCTAssertEqual(second.unreadable, 2)
        XCTAssertNil(second.correction(for: early))
        XCTAssertNil(try second.scanned([early], store: store).correction(for: early))
    }

    func testMissingCachedReferenceLosesItsEffect() throws {
        let early = try store.archived(recorded(0, old: true))
        let reference = try store.archived(recorded(31, old: false))
        let index = try CarLambdaIndex().scanned([early,reference], store: store)
        XCTAssertNotNil(index.correction(for: early))
        var saved = Journal()
        saved.trips = [early]
        _ = try store.write(saved, removing: [XCTUnwrap(reference.sampleArchive)])
        let rechecked = try index.scanned([early,reference], store: store)
        XCTAssertEqual(rechecked.unreadable, 1)
        XCTAssertNil(rechecked.correction(for: early))
    }

    func testReportAndCSVKeepBothReadingsAndGaps() throws {
        var samples = try XCTUnwrap(recorded(0, old: true).samples)
        samples[4].readings?[0x24] = nil
        for i in samples.indices { samples[i].readings?[0x34] = 2.3 }
        let original = CarSensorReport(samples)
        let corrected = CarSensorReport(samples, recoverLambda: true)
        XCTAssertEqual(corrected.stats[36]?.count, 30)
        XCTAssertEqual(corrected.stats[52]?.mean, original.stats[52]?.mean)
        XCTAssertEqual(try XCTUnwrap(corrected.stats[36]?.maximum), 9.999664301518273, accuracy: 1e-12)
        let raw = String(decoding: CarSample.csv(samples), as: UTF8.self)
        let csv = String(decoding: CarSample.csv(samples, recoverLambda: true), as: UTF8.self)
        XCTAssertFalse(raw.contains("nachgerechnet"))
        XCTAssertTrue(csv.contains("Messbereich 32 nachgerechnet"))
        XCTAssertTrue(csv.contains("0,624969482421875;"))
        XCTAssertTrue(csv.contains("9,999664301518273"))
        let rows = csv.components(separatedBy: "\r\n")
        XCTAssertTrue(rows[5].hasSuffix(";"))
        for (i, row) in raw.components(separatedBy: "\r\n").dropLast().enumerated() {
            XCTAssertTrue(rows[i].hasPrefix(row + ";"))
        }
    }

    func testNoFabricatedFuelForSensorOnlyOrPartialTracks() throws {
        let reference = recorded(40, old: false)
        var trip = recorded(0, old: true)
        trip.samples?[5].longitude = nil
        let sensorOnly = try CarLambdaIndex().scanned([trip,reference], store: store)
        XCTAssertNotNil(sensorOnly.correction(for: trip))
        XCTAssertNil(sensorOnly.correction(for: trip)?.fuel)
        XCTAssertEqual(sensorOnly.measurement(for: trip), trip.measurement)
        var split = recorded(0, old: true)
        split.measurement?.moving += 1
        let partial = try CarLambdaIndex().scanned([split,reference], store: store)
        XCTAssertNil(partial.correction(for: split)?.fuel)
    }

    func testDirectFlowKeepsPriorityAndCostUsesCorrectedTrip() throws {
        let direct = recorded(0, old: true, direct: true)
        let early = recorded(40, old: true)
        let reference = recorded(80, old: false)
        var journal = Journal()
        journal.trips = [early,direct,reference]
        let index = try CarLambdaIndex().scanned(journal.trips, store: store)
        XCTAssertEqual(index.measurement(for: direct)?.litres, direct.measurement?.litres)
        XCTAssertEqual(index.correction(for: direct)?.usedAir, false)
        let input = CostInputs(values: [.litrePrice:"1,80"])
        let costs = CarCosts(input, journal: journal, odometer: nil, selection: .premium, lambda: index)
        XCTAssertEqual(costs.obd.accepted, 3)
        XCTAssertEqual(costs.obd.recoveredTrips, 1)
        let own = try XCTUnwrap(index.measurement(for: early)?.rate(metres: 300))
        XCTAssertEqual(try XCTUnwrap(costs.amount(early)), own * 1.8 * 0.3 / 100, accuracy: 1e-10)
        let petrol = CarCosts(input, journal: journal, odometer: nil, selection: .petrol95, lambda: index)
        XCTAssertEqual(petrol.obd.recoveredTrips, 0)
        XCTAssertEqual(petrol.obd.accepted, 2)
    }

    func testCoverageGroupsUnavailableSignalsWithoutInventingValues() throws {
        let point = Fix(time: epoch, latitude: 47, longitude: 15, kmh: 50, accuracy: 3)
        func measured(_ values: [Int: Double]) -> FuelMeasurement {
            var report = FuelMeasurement()
            report.accept(CarSample(point, readings: values, diesel: true), after: nil)
            return report
        }
        XCTAssertEqual(measured([:]).reason(metres: 300), "Keine OBD-Messpunkte")
        XCTAssertEqual(measured([5: 73]).reason(metres: 300), "OBD ohne Durchfluss, Luftmasse oder Lambda")
        XCTAssertEqual(measured([0x34: 1.2]).reason(metres: 300), "Luftmasse fehlt")
        XCTAssertEqual(measured([16: 22]).reason(metres: 300), "Lambda fehlt")
        XCTAssertEqual(measured([16: 22, 36: 0.1]).reason(metres: 300), "Kein gültiges Wertepaar aus Luftmasse und Lambda")
        var old = measured([16: 22])
        old.airPoints = nil
        old.lambdaPoints = nil
        var restored = try JSONDecoder().decode(FuelMeasurement.self, from: JSONEncoder().encode(old))
        try restored.addLeg(measured([5: 70]))
        XCTAssertEqual(restored.reason(metres: 300), "Kein gültiger Durchfluss")
        let series = [recorded(0,old:true),recorded(40,old:true),recorded(80,old:false)]
        var fourth = recorded(120, old:false)
        fourth.interrupted = true
        var fifth = recorded(160, old:false)
        fifth.metres = 330
        let coverage = FuelAnalysis(trips: series + [fourth,fifth])
        XCTAssertEqual(coverage.accepted, 2)
        XCTAssertEqual(coverage.excludedTrips["Unterbrochen"], 1)
        XCTAssertEqual(coverage.excludedTrips["Kein gültiges Wertepaar aus Luftmasse und Lambda"], 2)
        XCTAssertEqual(coverage.gapMetres, 30, accuracy: 0.01)
    }

    func testRestoreLegacyCoverageFromArchiveWithoutWriting() throws {
        var early = recorded(0, old: true)
        early.measurement?.airPoints = nil
        early.measurement?.lambdaPoints = nil
        let archived = try store.archived(early)
        let index = try CarLambdaIndex().scanned([archived], store: store)
        XCTAssertNil(index.correction(for: archived))
        let restored = try XCTUnwrap(index.measurement(for: archived))
        XCTAssertEqual(restored.airPoints, 31)
        XCTAssertEqual(restored.lambdaPoints, 31)
        XCTAssertEqual(restored.reason(metres: 300), "Kein gültiges Wertepaar aus Luftmasse und Lambda")
        XCTAssertNil(archived.measurement?.airPoints)
        XCTAssertNil(archived.measurement?.lambdaPoints)
    }

    func testCountsSurviveSplittingAndRejoining() throws {
        let original = recorded(0, old: true)
        let samples = try XCTUnwrap(original.samples)
        let cut = try XCTUnwrap(CarPlayback(samples).cut(original, at: 15))
        let prepared = try CarTripSplit(original: original, cut: cut).prepare(using: store, purpose: .personal, note: "")
        var journal = Journal()
        journal.trips = [original]
        let updated = try prepared.commit(in: journal)
        var total = try XCTUnwrap(updated.trips.last?.measurement)
        let second = try XCTUnwrap(updated.trips.first?.measurement)
        XCTAssertEqual(total.airPoints, 15)
        XCTAssertEqual(second.lambdaPoints, 16)
        try total.addLeg(second)
        XCTAssertEqual(total.airPoints, 31)
        XCTAssertEqual(total.lambdaPoints, 31)
    }

    func testPauseIsNotIntegratedAsAContinuousDrive() throws {
        var first = recorded(0, old: true)
        var second = recorded(33, old: true)
        second.samples?[0].newLeg = true
        first.samples?.append(contentsOf: try XCTUnwrap(second.samples))
        first.end = second.end
        first.metres += second.metres
        try first.measurement?.addLeg(XCTUnwrap(second.measurement))
        let corrected = CarLambdaCorrection(trip: first, samples: try XCTUnwrap(first.samples))
        let fuel = try XCTUnwrap(corrected.fuel)
        XCTAssertEqual(fuel.moving, 60)
        XCTAssertEqual(fuel.covered, 60)
        XCTAssertEqual(fuel.matched, 600, accuracy: 0.01)
    }
}
