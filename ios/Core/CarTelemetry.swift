import Foundation

struct CarPlace: Identifiable, Codable, Equatable {
    var id = UUID()
    let title: String
    let latitude, longitude: Double
    var date = Date()
}

/// One private directory per profile. Publish new data before referring to it
/// in the journal and retire old files only after its atomic replacement.
struct CarJournalStore {
    let file: URL
    private var directory: URL { file.deletingPathExtension().appendingPathExtension("samples") }
    private func archive(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    func hasReadableArchive(_ id: UUID) -> Bool {
        FileManager.default.isReadableFile(atPath: archive(id).path)
    }

    func samples(for trip: Trip) throws -> [CarSample] {
        if let samples = trip.samples { return samples }
        guard let id = trip.sampleArchive else { return [] }
        return try JSONDecoder().decode([CarSample].self, from: Data(contentsOf: archive(id)))
    }

    func load() throws -> Journal {
        let journal = try Journal.read(from: file)
        // A crash between publishing the archive and replacing the journal
        // may leave an unreferenced archive. Never sweep a missing journal.
        if FileManager.default.fileExists(atPath: file.path) { prune(journal) }
        return journal
    }

    private func prune(_ journal: Journal) {
        let live = Set(journal.trips.compactMap(\.sampleArchive))
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names {
            guard name.hasSuffix(".json"), let id = UUID(uuidString: String(name.dropLast(5))),
                  name == id.uuidString + ".json", !live.contains(id) else { continue }
            try? FileManager.default.removeItem(at: archive(id))
        }
    }

    func archived(_ source: Trip) throws -> Trip {
        guard let samples = source.samples, !samples.isEmpty else { return source }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let id = UUID()
        let data = try JSONEncoder().encode(samples)
        #if os(iOS)
        try data.write(to: archive(id), options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: archive(id), options: .atomic)
        #endif
        var saved = source
        saved.sampleArchive = id
        saved.samples = nil
        return saved
    }

    func write(_ source: Journal, removing retired: Set<UUID>) throws -> Journal {
        var saved = source
        for i in saved.trips.indices where saved.trips[i].samples != nil {
            saved.trips[i] = try archived(saved.trips[i])
        }
        try saved.write(to: file)
        if !retired.isEmpty {
            let active = Set(saved.trips.compactMap(\.sampleArchive))
            for id in retired.subtracting(active) { try? FileManager.default.removeItem(at: archive(id)) }
        }
        return saved
    }
}

struct CarSample: Codable, Equatable {
    let time: Date
    var latitude, longitude: Double?
    var horizontalAccuracy: Double?
    let kmh: Double
    var readings: [Int: Double]?
    let diesel: Bool?
    let golf: Bool
    var newLeg: Bool?
    // Keep original GPS speed for playback and export. A fresh, stationary
    // wheel-speed reading excludes the step from distance calculations.
    var excludedStep: Bool?
    var moving: Bool { kmh >= 3 && excludedStep != true }

    init(_ fix: Fix, readings: [Int: Double] = [:], diesel: Bool? = nil, golf: Bool = false) {
        time = fix.time
        latitude = fix.latitude
        longitude = fix.longitude
        horizontalAccuracy = fix.accuracy.isFinite && fix.accuracy > 0 ? fix.accuracy : nil
        kmh = fix.kmh
        self.readings = readings.isEmpty ? nil : readings
        if let code = readings[0x51] { self.diesel = code == 4 ? true : code == 1 ? false : nil }
        else { self.diesel = diesel }
        self.golf = golf
    }

    var fix: Fix? {
        guard let latitude, let longitude else { return nil }
        return Fix(time: time, latitude: latitude, longitude: longitude, kmh: kmh, accuracy: 1)
    }

    static func routeSegments(_ samples: [CarSample]) -> [[Fix]] {
        var result = [[Fix]](), previous: Fix?
        for sample in samples {
            guard let point = sample.fix else { previous = nil; continue }
            if let last = previous, sample.newLeg != true {
                let elapsed = point.time.timeIntervalSince(last.time)
                if elapsed > 0, elapsed <= 5, point.metres(from: last) <= max(35, elapsed * 85) {
                    result[result.count - 1].append(point)
                    previous = point
                    continue
                }
            }
            result.append([point])
            previous = point
        }
        return result.filter { $0.count > 1 }
    }

    // Same priority as Android CAR 1.0.3. Zero is a valid flow during overrun.
    var flows: [Double?] {
        let v = readings ?? [:]
        func valid(_ value: Double?) -> Double? {
            guard let value, (0...60).contains(value) else { return nil }
            return value
        }
        let direct = valid(v[0x5E])
        guard let diesel else { return [direct, nil, nil, nil] }
        let density = diesel ? 832.0 : 745.0
        let mass = v[0x9D].map { $0 * 3600 / density }
        var injection: Double?, air: Double?
        if diesel && golf, let mg = v[0xA2], let rpm = v[0x0C],
           (0...150).contains(mg), rpm > 0 && rpm <= 6000 {
            injection = mg * rpm * 4 * 60 / (2 * 1000 * density)
        }
        if let maf = v[0x10], maf > 0 && maf <= 200 {
            for pid in [0x24, 0x34] {
                guard let lambda = v[pid], lambda >= (diesel ? 0.9 : 0.5),
                      lambda < 31.984, abs(lambda - 2) >= 0.001 else { continue }
                air = maf * 3600 / (density * (diesel ? 14.5 : 14.7) * lambda)
                break
            }
        }
        return [direct, valid(mass), valid(injection), valid(air)]
    }

    static func csv(_ samples: [CarSample], recoverLambda: Bool = false) -> Data {
        let keys = Set(samples.flatMap { Array(($0.readings ?? [:]).keys) }).sorted()
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var result = "\u{FEFF}Zeitpunkt (UTC);GPS km/h"
        for key in keys { result += ";" + OBDCodec.label(key) }
        if recoverLambda { result += ";Lambdasonde 1 [λ] (Messbereich 32 nachgerechnet)" }
        result += "\r\n"
        func decimal(_ value: Double) -> String { String(value).replacingOccurrences(of: ".", with: ",") }
        for sample in samples {
            result += iso.string(from: sample.time) + ";" + decimal(sample.kmh)
            for key in keys { result += ";" + (sample.readings?[key].map(decimal) ?? "") }
            if recoverLambda {
                result += ";" + (sample.readings?[0x24].map { decimal(CarLambdaScale.converted($0)) } ?? "")
            }
            result += "\r\n"
        }
        return Data(result.utf8)
    }
}

/// Sample-based statistics. A missing reading contributes neither a zero
/// nor a denominator, even when other sensors reported at the same time.
struct CarSensorReport {
    struct Statistic {
        private(set) var count = 0
        private(set) var mean = 0.0
        private(set) var minimum = Double.infinity
        private(set) var maximum = -Double.infinity

        mutating func add(_ value: Double) {
            count += 1
            mean += (value - mean) / Double(count)
            minimum = min(minimum, value)
            maximum = max(maximum, value)
        }
    }

    let points: Int
    private(set) var withData = 0, moving = 0, movingWithData = 0
    private(set) var stats = [Int: Statistic]()

    init(_ samples: [CarSample], recoverLambda: Bool = false) {
        points = samples.count
        for sample in samples {
            let inMotion = sample.kmh >= 3
            if inMotion { moving += 1 }
            guard let readings = sample.readings else { continue }
            var found = false
            for (pid, value) in readings where value.isFinite {
                let reading = recoverLambda && pid == 0x24 ? CarLambdaScale.converted(value) : value
                stats[pid, default: Statistic()].add(reading)
                found = true
            }
            if found {
                withData += 1
                if inMotion { movingWithData += 1 }
            }
        }
    }
}

struct FlowTotal: Codable, Equatable {
    var litres = 0.0, metres = 0.0
    var points = 0
    var rate: Double? { metres >= 250 ? litres * 100_000 / metres : nil }
    mutating func add(_ value: FlowTotal) {
        litres += value.litres
        metres += value.metres
        points += value.points
    }
}

struct FuelMeasurement: Codable, Equatable {
    static let sources = ["Direkt", "Kraftstoffmasse", "Einspritzmenge + Drehzahl", "Luftmasse + Lambda"]
    static let pairs = [(0,1), (0,2), (0,3), (1,2), (1,3), (2,3)]
    var sources = Array(repeating: FlowTotal(), count: 4)
    var differences = Array(repeating: FlowTotal(), count: 6)
    var matched = 0.0, litres = 0.0, idle = 0.0, moving = 0.0, covered = 0.0
    var points = 0, withOBD = 0
    // Older journals do not distinguish missing air mass from missing lambda.
    var airPoints: Int? = 0, lambdaPoints: Int? = 0

    // Combine already integrated sections. No artificial flow or distance
    // is attributed to the gap, even if it is shorter than five seconds.
    mutating func addLeg(_ other: FuelMeasurement) throws {
        guard sources.count == Self.sources.count, differences.count == Self.pairs.count,
              sources.count == other.sources.count, differences.count == other.differences.count
        else { throw CocoaError(.fileReadCorruptFile) }
        for i in sources.indices { sources[i].add(other.sources[i]) }
        for i in differences.indices { differences[i].add(other.differences[i]) }
        matched += other.matched
        litres += other.litres
        idle += other.idle
        moving += other.moving
        covered += other.covered
        points += other.points
        withOBD += other.withOBD
        if let more = other.airPoints { airPoints? += more } else { airPoints = nil }
        if let more = other.lambdaPoints { lambdaPoints? += more } else { lambdaPoints = nil }
    }

    mutating func countSensors(_ sample: CarSample) {
        guard let values = sample.readings else { return }
        withOBD += 1
        if values[0x10]?.isFinite == true { airPoints? += 1 }
        if values[0x24]?.isFinite == true || values[0x34]?.isFinite == true { lambdaPoints? += 1 }
    }

    mutating func accept(_ sample: CarSample, after previous: CarSample?, countPoint: Bool = true) {
        let flows = sample.flows
        if countPoint {
            points += 1
            countSensors(sample)
            for i in flows.indices where flows[i] != nil { sources[i].points += 1 }
        }
        guard let previous else { return }
        let dt = sample.time.timeIntervalSince(previous.time)
        guard dt > 0 else { return }
        let driving = sample.moving
        if driving { moving += dt }
        let before = previous.flows
        guard dt <= 5, let first = before.compactMap({$0}).first, let last = flows.compactMap({$0}).first,
              let a = previous.fix, let b = sample.fix else { return }
        let step = b.metres(from: a)
        guard step <= max(35, dt * 85) else { return }
        let distance = driving && step >= 2 ? step : 0
        if driving { covered += dt }
        matched += distance
        let volume = (first + last) * dt / 7200
        litres += volume
        if !driving && !previous.moving { idle += volume }
        var volumes = [Int: Double]()
        for i in flows.indices {
            guard let f = before[i], let g = flows[i] else { continue }
            let amount = (f + g) * dt / 7200
            volumes[i] = amount
            sources[i].metres += distance
            sources[i].litres += amount
        }
        for (index, pair) in Self.pairs.enumerated() {
            if let x = volumes[pair.0], let y = volumes[pair.1] {
                differences[index].metres += distance
                differences[index].litres += y - x
            }
        }
    }

    func rate(metres: Double) -> Double? {
        guard matched.rounded() >= 250, metres > 0, matched + 0.001 >= metres * 0.8,
              matched <= metres * 1.1, moving > 0, covered >= moving * 0.8 else { return nil }
        let value = litres * 100_000 / matched
        return value > 0 && value <= 100 ? value : nil
    }

    func reason(metres: Double) -> String {
        if rate(metres: metres) != nil { return "Gewertet" }
        if withOBD == 0 { return "Keine OBD-Messpunkte" }
        if sources.allSatisfy({ $0.points == 0 }) {
            guard let airPoints, let lambdaPoints else { return "Kein gültiger Durchfluss" }
            if airPoints == 0 && lambdaPoints == 0 { return "OBD ohne Durchfluss, Luftmasse oder Lambda" }
            if airPoints == 0 { return "Luftmasse fehlt" }
            if lambdaPoints == 0 { return "Lambda fehlt" }
            return "Kein gültiges Wertepaar aus Luftmasse und Lambda"
        }
        if matched.rounded() < 250 { return "Weniger als 250 m Messstrecke" }
        if matched + 0.001 < metres * 0.8 || moving <= 0 || covered < moving * 0.8 { return "Weniger als 80 % Abdeckung" }
        return "Strecke oder Verbrauch unplausibel"
    }
}

struct FuelAnalysis {
    private let lambda: CarLambdaIndex
    private(set) var recoveredTrips = 0, recoveredMetres = 0.0
    var accepted = 0, count = 0
    var total = 0.0, metres = 0.0, litres = 0.0, idle = 0.0
    var sources = Array(repeating: FlowTotal(), count: 4)
    var differences = Array(repeating: FlowTotal(), count: 6)
    var excluded: [String: Double] = [:]
    private(set) var excludedTrips = [String: Int]()
    var gapMetres: Double { max(0, total - metres - excluded.values.reduce(0, +)) }
    var rate: Double? { metres > 0 ? litres * 100_000 / metres : nil }

    func measurement(for trip: Trip) -> FuelMeasurement? { lambda.measurement(for: trip) }

    init(trips: [Trip], lambda: CarLambdaIndex = CarLambdaIndex()) {
        self.lambda = lambda
        for trip in trips where trip.metres > 0 {
            count += 1
            total += trip.metres
            let data = lambda.measurement(for: trip) ?? FuelMeasurement()
            if trip.interrupted == true {
                excluded["Unterbrochen", default: 0] += trip.metres
                excludedTrips["Unterbrochen", default: 0] += 1
                continue
            }
            for i in sources.indices { sources[i].add(data.sources[i]) }
            for i in differences.indices { differences[i].add(data.differences[i]) }
            if data.rate(metres: trip.metres) != nil {
                accepted += 1
                if lambda.correction(for: trip)?.usedAir == true {
                    recoveredTrips += 1
                    recoveredMetres += data.matched
                }
                metres += data.matched
                litres += data.litres
                idle += data.idle
            } else {
                let reason = data.reason(metres: trip.metres)
                excluded[reason, default: 0] += trip.metres
                excludedTrips[reason, default: 0] += 1
            }
        }
    }
}
