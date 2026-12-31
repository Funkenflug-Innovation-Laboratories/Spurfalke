import Foundation

/// A measured point in memory only. Distance never bridges a missing segment.
struct Fix {
    let time: Date
    let latitude, longitude, kmh, accuracy: Double

    func usable(at now: Date) -> Bool {
        let age = now.timeIntervalSince(time)
        return (0..<5).contains(age) && (-90...90).contains(latitude)
            && (-180...180).contains(longitude) && (0...250).contains(kmh)
            && accuracy > 0 && accuracy <= 35
    }

    func metres(from other: Fix) -> Double {
        let rad = Double.pi / 180
        let lat = sin((latitude - other.latitude) * rad / 2)
        let lon = sin((longitude - other.longitude) * rad / 2)
        let h = lat * lat + cos(latitude * rad) * cos(other.latitude * rad) * lon * lon
        return 12_742_000 * asin(sqrt(min(1, h)))
    }
}

struct Trip: Identifiable, Codable, Equatable {
    let id: UUID
    let start: Date
    var end: Date
    var metres: Double
    var vehicle: String
    var business = false
    var note = ""
    // Optional so existing journals without this field decode unchanged.
    var interrupted: Bool?
    #if CAR
    var measurement: FuelMeasurement?
    var commute: Bool?
    // Missing in older journals, where business == false meant "Privat".
    var unassigned: Bool?
    // Recorded gaps between joined legs count towards elapsed time only.
    var joinedPause: TimeInterval?
    var samples: [CarSample]?
    // Closed trips keep immutable samples next to the journal. Drafts remain
    // self-contained so a recovered checkpoint always has matching samples.
    var sampleArchive: UUID?
    #endif
    var seconds: TimeInterval { max(0, end.timeIntervalSince(start)) }
    var purposeTitle: String {
        #if CAR
        return purpose.rawValue
        #else
        return business ? "Dienstlich" : "Privat"
        #endif
    }
}

/// GPS remains the only source of coordinates and distance.
struct TripRecorder {
    private var previous: Fix?
    private var candidate: Trip?
    private var lastMoving: Date?
    private(set) var current: Trip?
    var detecting: Bool { candidate != nil }
    #if CAR
    var pending: Trip? { current ?? candidate }
    private var lastSample: CarSample?
    var guided = false
    var idleDeadline: Date? { guided ? nil : lastMoving?.addingTimeInterval(300) }
    mutating func expire(at now: Date) -> Trip? {
        guard let deadline = idleDeadline, now >= deadline else { return nil }
        return finish()
    }

    /// OBD speed can start or extend a trip between GPS fixes. A pending
    /// GPS segment is eligible only if it still connects to this event.
    mutating func obdSpeed(_ kmh: Double, at time: Date, now: Date, vehicle: String) -> Trip? {
        guard (0...250).contains(kmh), (0...3).contains(now.timeIntervalSince(time)),
              time >= (lastMoving ?? .distantPast) else { return nil }
        guard kmh > 0 else {
            guard let deadline = idleDeadline, time >= deadline else { return nil }
            if let end = current?.end, time > end { current?.end = time }
            return finish()
        }
        if current == nil {
            if let candidate, let previous, (0...15).contains(time.timeIntervalSince(previous.time)) {
                current = candidate
            } else {
                previous = nil
                lastSample = nil
                current = Trip(id: UUID(), start: time, end: time, metres: 0, vehicle: vehicle)
                current?.purpose = .open
            }
            candidate = nil
        }
        if let end = current?.end, time > end { current?.end = time }
        lastMoving = time
        return nil
    }

    mutating func recordCar(_ fix: Fix, now: Date, vehicle: String, stopped: Bool) -> Trip? {
        guard fix.usable(at: now), fix.time >= (current?.start ?? .distantPast) else { return nil }
        let lastMotion = lastMoving
        let end = current?.end
        let observed = stopped ? Fix(time: fix.time, latitude: fix.latitude, longitude: fix.longitude,
                                     kmh: 0, accuracy: fix.accuracy) : fix
        let completed = record(observed, now: now, vehicle: vehicle)
        // A batched location can be slightly older than a fresh OBD reading.
        if let latest = current?.end, let end, latest < end { current?.end = end }
        if let lastMotion, let moving = lastMoving, moving < lastMotion { lastMoving = lastMotion }
        return completed
    }

    mutating func attach(_ sample: CarSample, history: Bool, sensors: Bool) {
        guard let start = pending?.start, previous?.time == sample.time, start <= sample.time else { return }
        if sensors {
            var measured = pending?.measurement ?? FuelMeasurement()
            measured.accept(sample, after: start == sample.time ? nil : lastSample)
            lastSample = sample
            if current != nil { current?.measurement = measured }
            else { candidate?.measurement = measured }
        }
        if history || sensors {
            var saved = sample
            if !history { saved.latitude = nil; saved.longitude = nil; saved.horizontalAccuracy = nil }
            if !sensors { saved.readings = nil }
            if current != nil {
                if current?.samples == nil { current?.samples = [] }
                current?.samples?.append(saved)
            } else {
                if candidate?.samples == nil { candidate?.samples = [] }
                candidate?.samples?.append(saved)
            }
        }
    }
    #endif

    mutating func record(_ fix: Fix, now: Date, vehicle: String) -> Trip? {
        guard fix.usable(at: now) else { return nil }
        let dt = previous.map { fix.time.timeIntervalSince($0.time) }
        if let dt, dt <= 0 { return nil }
        let step = previous.map { fix.metres(from: $0) } ?? 0
        let connected = dt.map { $0 <= 15 && step <= max(35, $0 * 85) } ?? false
        let distance = connected && step >= 2 && fix.kmh >= 3 ? step : 0
        previous = fix

        #if CAR
        if guided {
            if current == nil, connected, let candidate { current = candidate }
            if current == nil {
                current = Trip(id: UUID(), start: fix.time, end: fix.time, metres: 0, vehicle: vehicle)
                current?.purpose = .open
            } else {
                current?.metres += distance
                current?.end = fix.time
            }
            candidate = nil
            if lastMoving == nil || fix.kmh >= 3 { lastMoving = fix.time }
            return nil
        }
        #endif
        if current == nil {
            guard fix.kmh >= 8 else { candidate = nil; return nil }
            if candidate == nil || !connected {
                candidate = Trip(id: UUID(), start: fix.time, end: fix.time,
                                 metres: 0, vehicle: vehicle)
                #if CAR
                candidate?.purpose = .open
                #endif
            } else {
                candidate?.metres += distance
                candidate?.end = fix.time
            }
            if let trip = candidate, trip.seconds >= 10 {
                current = trip
                candidate = nil
                lastMoving = fix.time
            }
        } else {
            if fix.kmh >= 3 { lastMoving = fix.time }
            current?.metres += distance
            current?.end = fix.time
            if let lastMoving, fix.time.timeIntervalSince(lastMoving) >= 300 {
                return finish()
            }
        }
        return nil
    }

    mutating func finish() -> Trip? {
        let completed = current
        self = TripRecorder()
        return completed
    }
}
