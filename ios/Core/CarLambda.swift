import Foundation

/// Detect the two grids used for the front oxygen sensor by CAR.
/// A low reading alone is never evidence for changing the scale.
enum CarLambdaScale {
    case unknown, standard, range32

    static func eligible(model: String, selection: FuelSelection) -> Bool {
        selection.dieselFuel == true && ["VW Golf VII", "VW Golf VII Variant", "VW Golf VII GTD"].contains(model)
    }

    static func converted(_ value: Double) -> Double { value * 32768 * 32 / 65535 }

    static func detect(_ samples: [CarSample]) -> Self {
        var grid = Self.unknown, count = 0, hits = 0, low = false
        for row in samples {
            guard let value = row.readings?[0x24] else { continue }
            if let fuel = row.readings?[0x51], fuel != 4 { return .unknown }
            guard value.isFinite, row.diesel != false else { return .unknown }
            let candidate: Self = value < 0.9 ? .standard : .range32
            if grid != .unknown && candidate != grid { return .unknown }
            grid = candidate
            let raw = grid == .standard ? value * 32768 : value * 65535 / 32
            let code = raw.rounded()
            guard abs(raw - code) <= 1e-6, code > 0, code <= 20479 else { return .unknown }
            if code == 20479 { hits += 1 }
            if (0.9..<4).contains(code * 32 / 65535) { low = true }
            count += 1
        }
        return count >= 10 && hits >= 2 && low ? grid : .unknown
    }
}

/// A correction is an in-memory view over an immutable recording. Fuel can
/// only be reintegrated if the recorded points still include the GPS track.
struct CarLambdaCorrection {
    let archive: UUID?
    let fuel: FuelMeasurement?
    let usedAir: Bool

    init(trip: Trip, samples: [CarSample]) {
        archive = trip.sampleArchive
        var result = FuelMeasurement(), previous: CarSample?
        var selected = false
        for row in samples {
            guard let fix = row.fix else { fuel = nil; usedAir = false; return }
            var values = row.readings ?? [:]
            if let value = values[0x24] { values[0x24] = CarLambdaScale.converted(value) }
            var sample = CarSample(fix, readings: values, diesel: row.diesel ?? true, golf: row.golf)
            sample.excludedStep = row.excludedStep
            if !selected, values[0x24] != nil,
               sample.flows.firstIndex(where: { $0 != nil }) == 3 { selected = true }
            result.accept(sample, after: row.newLeg == true ? nil : previous)
            previous = sample
        }
        // A split may retain an integrated interval beyond the last point.
        // Never replace a more complete measurement with a partial one.
        if let original = trip.measurement,
           original.points != samples.count || original.moving > result.moving + 0.001 ||
           original.matched > result.matched + 0.001 || original.covered > result.covered + 0.001 {
            fuel = nil
            usedAir = false
        } else {
            fuel = result
            usedAir = selected
        }
    }
}

/// One index per profile. No coordinates or raw sample arrays are cached.
/// A replacement archive gets a fresh UUID on split, merge or re-recording.
struct CarLambdaIndex {
    private struct Entry {
        let scale: CarLambdaScale
        let correction: CarLambdaCorrection?
        let legacyCounts: (air: Int, lambda: Int)?

        init(trip: Trip, samples: [CarSample]) {
            scale = CarLambdaScale.detect(samples)
            correction = scale == .standard ? CarLambdaCorrection(trip: trip, samples: samples) : nil
            // Older versions saved totals but not the two per-sensor counts.
            if let original = trip.measurement, original.points == samples.count,
               original.airPoints == nil || original.lambdaPoints == nil {
                var totals = FuelMeasurement()
                for sample in samples { totals.countSensors(sample) }
                legacyCounts = (totals.airPoints ?? 0, totals.lambdaPoints ?? 0)
            } else { legacyCounts = nil }
        }
    }

    private var file: URL?
    private var cache = [UUID: Entry]()
    private var corrections = [UUID: CarLambdaCorrection]()
    private(set) var unreadable = 0

    func correction(for trip: Trip) -> CarLambdaCorrection? {
        guard let value = corrections[trip.id], value.archive == trip.sampleArchive else { return nil }
        return value
    }

    func measurement(for trip: Trip) -> FuelMeasurement? {
        if let updated = correction(for: trip)?.fuel { return updated }
        var saved = trip.measurement
        if let id = trip.sampleArchive, let counts = cache[id]?.legacyCounts {
            saved?.airPoints = counts.air
            saved?.lambdaPoints = counts.lambda
        }
        return saved
    }

    mutating func invalidate() {
        corrections.removeAll()
        unreadable = 0
    }

    func scanned(_ trips: [Trip], store: CarJournalStore) throws -> Self {
        var result = Self()
        result.file = store.file
        var reference: Date?
        for trip in trips.sorted(by: { $0.start > $1.start }) {
            try Task.checkCancellation()
            guard trip.interrupted != true, trip.end >= trip.start, trip.metres > 0,
                  (trip.measurement?.withOBD ?? 0) > 0,
                  trip.sampleArchive != nil || trip.samples != nil else { continue }
            let entry: Entry
            if file == store.file, let id = trip.sampleArchive, trip.samples == nil,
               let saved = cache[id], store.hasReadableArchive(id) {
                entry = saved
            } else {
                let samples: [CarSample]
                do { samples = try store.samples(for: trip) }
                catch { result.unreadable += 1; continue }
                try Task.checkCancellation()
                entry = Entry(trip: trip, samples: samples)
            }
            if let id = trip.sampleArchive, trip.samples == nil { result.cache[id] = entry }
            if entry.scale == .range32 && reference == nil { reference = trip.start }
            if let reference, trip.end < reference, let correction = entry.correction {
                result.corrections[trip.id] = correction
            }
        }
        return result
    }
}
