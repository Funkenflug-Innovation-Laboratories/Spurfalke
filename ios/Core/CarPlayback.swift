import Foundation

/// A replay is read only until an interior sample is explicitly confirmed.
struct CarPlayback {
    let samples: [CarSample]
    private let distance: [Double]
    private let pauses: [Double]
    let hasCompleteGPS: Bool

    init(_ samples: [CarSample]) {
        self.samples = samples
        var distance = [Double](), pauses = [Double]()
        var metres = 0.0, gap = 0.0, valid = !samples.isEmpty
        var previous: Fix?
        for sample in samples {
            let current = sample.fix
            if let point = current, point.usable(at: point.time) {
                if let before = previous {
                    let dt = point.time.timeIntervalSince(before.time)
                    if dt <= 0 { valid = false }
                    if sample.newLeg == true {
                        gap += max(0, dt)
                    } else if dt > 0 && dt <= 15 && sample.excludedStep != true {
                        let step = point.metres(from: before)
                        if step <= max(35, dt * 85) { metres += step }
                    }
                }
            } else { valid = false }
            previous = current
            distance.append(metres)
            pauses.append(gap)
        }
        self.distance = distance
        self.pauses = pauses
        hasCompleteGPS = valid
    }

    // Android Journey99 runs at 5x, with short, bounded gaps between samples.
    func delay(after index: Int) -> TimeInterval? {
        guard samples.indices.contains(index), index + 1 < samples.count else { return nil }
        return max(0.06, min(1, samples[index + 1].time.timeIntervalSince(samples[index].time) / 5))
    }

    struct Cut: Equatable {
        let index: Int
        let date: Date
        let firstMetres: Double
        let secondMetres: Double
        let pauseBefore: TimeInterval
    }

    func cut(_ trip: Trip, at i: Int) -> Cut? {
        guard hasCompleteGPS, i > 0, i < samples.count - 1, let length = distance.last,
              samples[i].time > trip.start, samples[i].time < trip.end,
              trip.metres.isFinite, trip.metres >= 0 else { return nil }
        if let m = trip.measurement, m.points != samples.count { return nil }
        let fraction = length > 0 ? distance[i] / length : Double(i) / Double(samples.count - 1)
        let first = trip.metres * fraction
        return Cut(index: i, date: samples[i].time, firstMetres: first, secondMetres: trip.metres - first,
                   pauseBefore: min(trip.joinedPause ?? 0, pauses[i]))
    }
}

struct CarTripSplit {
    let original: Trip
    let cut: CarPlayback.Cut

    func prepare(using store: CarJournalStore, purpose: CarPurpose, note: String) throws -> Prepared {
        let samples = try store.samples(for: original)
        guard CarPlayback(samples).cut(original, at: cut.index) == cut else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var first = original
        first.end = cut.date
        first.metres = cut.firstMetres
        first.samples = Array(samples[..<cut.index])
        first.sampleArchive = nil
        first.purpose = purpose
        first.note = note
        var second = Trip(id: UUID(), start: cut.date, end: original.end, metres: cut.secondMetres,
                          vehicle: original.vehicle)
        second.samples = Array(samples[cut.index...])
        second.samples?[0].newLeg = nil
        second.purpose = purpose
        second.interrupted = original.interrupted
        if let pause = original.joinedPause {
            first.joinedPause = cut.pauseBefore > 0 ? cut.pauseBefore : nil
            second.joinedPause = pause > cut.pauseBefore ? pause - cut.pauseBefore : nil
        }
        if let total = original.measurement {
            var before = FuelMeasurement()
            // The interval ending at the cut belongs to the first leg. Its
            // endpoint and matching sensor row belong to the second leg only.
            for i in 0...cut.index {
                before.accept(samples[i], after: i == 0 || samples[i].newLeg == true ? nil : samples[i - 1],
                              countPoint: i < cut.index)
            }
            first.measurement = before
            second.measurement = try total.remainder(after: before)
        }
        return Prepared(original: original, earlier: try store.archived(first),
                        later: try store.archived(second), store: store)
    }

    struct Prepared {
        fileprivate let original, earlier, later: Trip
        fileprivate let store: CarJournalStore

        func commit(in current: Journal, receipts: Set<UUID>? = nil) throws -> Journal {
            guard current.pendingTrip?.id != original.id,
                  let i = current.trips.firstIndex(where: { $0.id == original.id }),
                  current.trips[i] == original else { throw CocoaError(.fileWriteFileExists) }
            var updated = current
            if let receipts { updated.setReceipts(receipts, for: original.id) }
            updated.trips.replaceSubrange(i...i, with: [later, earlier])
            return try store.write(updated, removing: Set([original.sampleArchive].compactMap { $0 }))
        }
    }
}

private extension FuelMeasurement {
    // Preserve the full recorded total, including the final interval of a leg
    // that was already split once. Pairwise litre differences may be negative.
    func remainder(after first: Self) throws -> Self {
        guard sources.count == first.sources.count, differences.count == first.differences.count,
              points >= first.points, withOBD >= first.withOBD else { throw CocoaError(.fileReadCorruptFile) }
        var value = self
        value.points -= first.points
        value.withOBD -= first.withOBD
        if let count = first.airPoints { value.airPoints? -= count }
        if let count = first.lambdaPoints { value.lambdaPoints? -= count }
        value.moving = max(0, moving - first.moving)
        value.covered = max(0, covered - first.covered)
        value.matched = max(0, matched - first.matched)
        value.litres = max(0, litres - first.litres)
        value.idle = max(0, idle - first.idle)
        for i in sources.indices {
            value.sources[i].points -= first.sources[i].points
            value.sources[i].metres = max(0, sources[i].metres - first.sources[i].metres)
            value.sources[i].litres = max(0, sources[i].litres - first.sources[i].litres)
        }
        for i in differences.indices {
            value.differences[i].metres = max(0, differences[i].metres - first.differences[i].metres)
            value.differences[i].litres -= first.differences[i].litres
        }
        return value
    }
}
