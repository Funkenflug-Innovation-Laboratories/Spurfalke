import SwiftUI
import CoreLocation

final class Logbook: ObservableObject {
    #if CAR
    private(set) var closedMetres = 0.0
    @Published private(set) var data = Journal() {
        didSet { closedMetres = data.trips.reduce(0) { $0 + $1.metres } }
    }
    #else
    @Published private(set) var data = Journal()
    #endif
    @Published var warning: String?
    @Published private(set) var loaded = false
    @Published private(set) var unsaved = false
    #if CAR
    private let file: URL
    @Published private(set) var lambda = CarLambdaIndex()
    @Published private(set) var checkingLambda = false
    @Published private(set) var archiveVersion = 0
    private var savedArchives = Set<UUID>() {
        didSet {
            if oldValue != savedArchives {
                lambda.invalidate()
                archiveVersion += 1
            }
        }
    }
    var store: CarJournalStore { CarJournalStore(file: file) }
    @Published private(set) var priceArchive: CarPriceArchive? {
        didSet {
            cachedLedger = nil
            priceRevision &+= 1
        }
    }
    @Published private(set) var priceLoadFailed = false
    @Published private(set) var loadingPrices = false
    private(set) var priceRevision = 0
    private var priceStore: CarPriceStore { CarPriceStore(journal: file) }
    private var cachedLedger: (selection: FuelSelection, day: Date, zone: TimeZone,
                               fills: [Fill], heating: [CarHeatingReceipt]?, expenses: [CarExpense]?, ledger: CarPriceLedger)?

    func priceLedger(_ selection: FuelSelection) -> CarPriceLedger {
        let calendar = Calendar.current, now = Date()
        let day = calendar.startOfDay(for: now)
        if let prior = cachedLedger, prior.selection == selection, prior.day == day,
           prior.zone == calendar.timeZone, prior.fills == data.fills, prior.heating == data.heating,
           prior.expenses == data.expenses {
            return prior.ledger
        }
        let ledger = CarPriceLedger(data, archive: priceArchive, selection: selection, now: now, calendar: calendar)
        cachedLedger = (selection, day, calendar.timeZone, data.fills, data.heating, data.expenses, ledger)
        return ledger
    }

    @MainActor
    func saveService(_ draft: CarServiceDraft, profile: String, assignments: CarPaperTags,
                     foreign: Set<CarPaperRef>) throws {
        guard loaded, !unsaved, UIApplication.shared.isProtectedDataAvailable else { throw CarPaperError.profiles }
        var next = data
        guard next.recordService(draft, profile: profile, assignments: assignments, foreign: foreign) else {
            throw CarPaperError.changed
        }
        // The expense and its reference must commit together, including on disk.
        data = try store.write(next, removing: [])
        savedArchives = Set(data.trips.compactMap(\.sampleArchive))
    }

    @MainActor
    func loadPrices(profile: String, vehicles: String, tags: Data) async {
        guard loaded else { return }
        loadingPrices = true
        priceArchive = nil
        let storage = priceStore, version = priceRevision
        defer { if !Task.isCancelled { loadingPrices = false } }
        do {
            let worker = Task.detached(priority: .utility) { () throws -> CarPriceArchive? in
                guard let archive = try storage.load() else { return nil }
                var map = CarPaperTags()
                if !tags.isEmpty { map = try JSONDecoder().decode(CarPaperTags.self, from: tags) }
                let foreign = try CarPaperIndex.otherIDs(directory: storage.file.deletingLastPathComponent(),
                                                         profile: profile, registered: vehicles)
                return archive.visible(to: profile, using: map, excluding: foreign)
            }
            let result = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled, priceRevision == version else { return }
            priceArchive = result
            priceLoadFailed = false
        } catch {
            if !Task.isCancelled && priceRevision == version { priceLoadFailed = true }
        }
    }

    @MainActor
    func updatePrices(_ snapshot: CarPriceArchive?, version: Int) throws {
        guard loaded, !unsaved, !loadingPrices, priceRevision == version else { throw CarPaperError.stale }
        guard UIApplication.shared.isProtectedDataAvailable else { throw CarPaperError.write }
        do {
            if let snapshot {
                guard !priceLoadFailed else { throw CarPaperError.profiles }
                try priceStore.save(snapshot)
            } else { try priceStore.clear() }
        } catch { throw CarPaperError.write }
        priceArchive = snapshot
        priceLoadFailed = false
    }

    init(profile: UUID? = nil) {
        let name = profile.map { "CAR-" + $0.uuidString + ".json" } ?? "Fahrtenbuch.json"
        file = URL.applicationSupportDirectory.appendingPathComponent(name)
        load()
    }

    @MainActor
    func prepareLambda(version: Int?) async {
        guard !Task.isCancelled else { return }
        guard let version else {
            checkingLambda = false
            lambda = CarLambdaIndex()
            return
        }
        let prior = lambda, storage = store, trips = data.trips
        checkingLambda = true
        let worker = Task.detached(priority: .utility) { try prior.scanned(trips, store: storage) }
        let result = await withTaskCancellationHandler {
            try? await worker.value
        } onCancel: { worker.cancel() }
        guard !Task.isCancelled, version == archiveVersion else { return }
        if let result { lambda = result }
        checkingLambda = false
    }

    func retryMissingSamples() {
        if lambda.unreadable > 0 { archiveVersion += 1 }
    }

    @MainActor
    func split(_ draft: Trip, at cut: CarPlayback.Cut, receipts: Set<UUID>?) async throws {
        guard let source = data.trips.first(where: { $0.id == draft.id }),
              source.sampleArchive == draft.sampleArchive, source.start == draft.start, source.end == draft.end
        else { throw CocoaError(.fileReadCorruptFile) }
        let storage = store
        let ready = try await Task.detached(priority: .userInitiated) {
            try CarTripSplit(original: source, cut: cut).prepare(using: storage, purpose: draft.purpose, note: draft.note)
        }.value
        try Task.checkCancellation()
        guard loaded, !unsaved, UIApplication.shared.isProtectedDataAvailable else {
            throw CocoaError(.fileWriteNoPermission)
        }
        data = try ready.commit(in: data, receipts: receipts)
        savedArchives = Set(data.trips.compactMap(\.sampleArchive))
    }

    @MainActor
    func join(_ pair: CarTripJoin, purpose: CarPurpose, note: String, receipts: Set<UUID>?) async throws {
        let storage = store
        let ready = try await Task.detached(priority: .userInitiated) {
            try pair.prepare(using: storage, purpose: purpose, note: note)
        }.value
        try Task.checkCancellation()
        guard loaded, !unsaved, UIApplication.shared.isProtectedDataAvailable else {
            throw CocoaError(.fileWriteNoPermission)
        }
        // Publish only after the new journal has been saved successfully.
        data = try ready.commit(in: data, receipts: receipts)
        savedArchives = Set(data.trips.compactMap(\.sampleArchive))
    }
    #else
    private let file = URL.applicationSupportDirectory.appendingPathComponent("Fahrtenbuch.json")
    init() { load() }
    #endif

    func load() {
        guard !loaded else { return }
        do {
            #if CAR
            data = try store.load()
            savedArchives = Set(data.trips.compactMap(\.sampleArchive))
            #else
            data = try Journal.read(from: file)
            #endif
            loaded = true
            warning = nil
            if data.recoverInterruptedTrip() { retry() }
        } catch {
            warning = "Das Fahrtenbuch konnte nicht gelesen werden. Die Datei bleibt unverändert."
        }
    }

    func save(_ changes: (inout Journal) -> Void) {
        guard loaded else { return }
        changes(&data)
        retry()
    }

    func retry() {
        guard loaded else { load(); return }
        #if CAR
        // Never lower file protection when the user locks the phone.
        if !UIApplication.shared.isProtectedDataAvailable {
            unsaved = true
            return
        }
        #endif
        do {
            #if CAR
            let current = Set(data.trips.compactMap(\.sampleArchive))
            data = try store.write(data, removing: savedArchives.subtracting(current))
            savedArchives = Set(data.trips.compactMap(\.sampleArchive))
            #else
            try data.write(to: file)
            #endif
            warning = nil
            unsaved = false
        } catch {
            unsaved = true
            warning = "Änderungen sind nur im Arbeitsspeicher. Bitte erneut speichern, bevor du die App schließt."
        }
    }
}

final class Speed: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var recorder = TripRecorder()
    private var expiry: DispatchWorkItem?
    private var traceExpiry: DispatchWorkItem?
    private var newest: Date?
    private var started: Date?
    private var logbook: Logbook?
    private var vehicle = ""
    @Published private(set) var value: Double?
    @Published private(set) var status = "GPS aus"
    @Published private(set) var active = false
    @Published private(set) var current: Trip?
    @Published private(set) var detecting = false
    @Published private(set) var mapEnabled = false
    @Published private(set) var trace = LiveTrace()
    var position: Fix? { trace.latest }
    #if CAR
    private var idleStop: DispatchWorkItem?
    private(set) var mapMotion = CarMapMotion()
    private let limitQueue = DispatchQueue(label: "at.mlautner.spurfalke.car.limits", qos: .userInitiated)
    private lazy var limits = Bundle.main.url(forResource: "austria", withExtension: "limits").flatMap(CarLimits.init)
    private lazy var names: CarRoadNames? = {
        guard let limits, let url = Bundle.main.url(forResource: "austria.roads", withExtension: "bin") else { return nil }
        return CarRoadNames(url: url, limits: limits)
    }()
    @Published private var sign: (Fix, Int)?
    @Published private var street: (Fix, String)?
    var streetName: String? {
        guard value != nil, let street, let position, position.accuracy <= 25,
              position.time == street.0.time, street.0.usable(at: Date()),
              let marker = mapMotion.position, marker.metres(from: position) <= 12 else { return nil }
        return street.1
    }
    @Published private(set) var roadPreview: (origin: Fix, roads: [CarLimits.Road])?
    private var requestedArea: Fix?
    var speedLimit: Int? {
        guard let sign, let position, value != nil, position.accuracy <= 18,
              (0...2.5).contains(Date().timeIntervalSince(sign.0.time)),
              position.metres(from: sign.0) <= 12 else { return nil }
        return sign.1
    }
    private var candidateTrace = LiveTrace()
    var history = false, sensors = false
    var backgroundDrive = false
    var readSample: ((Fix) -> CarSample)?
    var obdStopped: ((Date) -> Bool)?
    var guided: Bool {
        get { recorder.guided }
        set {
            recorder.guided = newValue
            scheduleStop()
        }
    }

    private func scheduleStop() {
        idleStop?.cancel()
        guard let deadline = recorder.idleDeadline else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.active else { return }
            if let trip = self.recorder.expire(at: Date()) {
                self.store(trip)
                self.current = nil
                self.detecting = false
            } else { self.scheduleStop() }
        }
        idleStop = work
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(0.01, deadline.timeIntervalSinceNow), execute: work)
    }

    func receiveOBD(_ kmh: Double, at time: Date) {
        guard active, let started, time >= started, let logbook else { return }
        let previous = recorder.pending?.start
        let wasRecording = recorder.current != nil
        if let completed = recorder.obdSpeed(kmh, at: time, now: Date(), vehicle: vehicle) {
            store(completed)
            current = nil
            detecting = false
            scheduleStop()
            return
        }
        guard let trip = recorder.current else { return }
        if !wasRecording {
            if previous != trip.start { candidateTrace = LiveTrace(trackingTrip: true) }
            if candidateTrace.latest != nil { trace = candidateTrace }
            traceExpiry?.cancel()
            traceExpiry = nil
            detecting = false
            scheduleStop()
        }
        if !wasRecording || trip.end.timeIntervalSince(current?.end ?? .distantPast) >= 1 { current = trip }
        if logbook.data.needsCheckpoint(for: trip) {
            logbook.save { $0.checkpoint(trip) }
        }
    }

    private func updateCar(_ point: Fix, course: Double?, now: Date) {
        mapMotion.update(point, course: course, now: now)
        if !mapEnabled && mapMotion.position?.time == point.time &&
            (requestedArea.map { $0.metres(from: point) > 150 } ?? true) {
            requestedArea = point
            limitQueue.async { [weak self] in
                let roads = self?.limits?.roads(around: point) ?? []
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.active, self.requestedArea?.time == point.time else { return }
                    self.roadPreview = (point, roads)
                }
            }
        }
        limitQueue.async { [weak self] in
            let limit = self?.limits?.lookup(point, course: course)
            let street = self?.names?.street(point)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active, self.newest == point.time else { return }
                self.sign = limit.map { (point, $0) }
                self.street = street.map { (point, $0) }
            }
        }
        if let logbook {
            let start = recorder.pending?.start
            let stopped = obdStopped?(now) == true
            if let completed = recorder.recordCar(point, now: now, vehicle: vehicle, stopped: stopped) { store(completed) }
            if let pending = recorder.pending, point.time >= pending.start {
                if start != pending.start { candidateTrace = LiveTrace(trackingTrip: true) }
                candidateTrace.update(point, course: course, now: now)
                var sample = sensors ? readSample?(point) ?? CarSample(point) : CarSample(point)
                if stopped && point.kmh >= 3 { sample.excludedStep = true }
                recorder.attach(sample, history: history, sensors: sensors)
            } else { candidateTrace = LiveTrace() }
            current = recorder.current
            detecting = recorder.detecting
            scheduleStop()
            if let current, logbook.data.needsCheckpoint(for: current) {
                logbook.save { $0.checkpoint(current) }
            }
        }
        if current != nil {
            traceExpiry?.cancel()
            traceExpiry = nil
            trace = candidateTrace
        } else {
            if trace.trackingTrip { trace = LiveTrace() }
            trace.update(point, course: course, now: now)
            scheduleTraceExpiry()
        }
    }
    #endif

    func enableMap() {
        guard active else { return }
        mapEnabled = true
    }

    func disableMap() {
        mapEnabled = false
        #if CAR
        if active { return }
        #endif
        traceExpiry?.cancel()
        traceExpiry = nil
        trace = LiveTrace()
    }

    // Expire the trace even when Core Location stops delivering new fixes.
    private func scheduleTraceExpiry() {
        #if CAR
        guard active, traceExpiry == nil, let next = trace.nextExpiry else { return }
        #else
        guard mapEnabled, traceExpiry == nil, let next = trace.nextExpiry else { return }
        #endif
        let task = DispatchWorkItem { [weak self] in
            #if CAR
            guard let self, self.active else { return }
            #else
            guard let self, self.mapEnabled else { return }
            #endif
            self.traceExpiry = nil
            self.trace.expire(at: Date())
            self.scheduleTraceExpiry()
        }
        traceExpiry = task
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(0.01, next.timeIntervalSinceNow),
                                      execute: task)
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
    }

    func start(vehicle: String, logbook: Logbook?) {
        guard !active, logbook?.loaded != false else { return }
        self.vehicle = vehicle
        self.logbook = logbook
        active = true
        started = Date()
        authorize()
    }

    private func authorize() {
        switch manager.authorizationStatus {
        case .notDetermined:
            status = "Standort freigeben"
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            status = "Suche GPS …"
            #if CAR
            manager.allowsBackgroundLocationUpdates = backgroundDrive
            manager.showsBackgroundLocationIndicator = backgroundDrive
            manager.pausesLocationUpdatesAutomatically = !backgroundDrive
            #endif
            manager.startUpdatingLocation()
        default:
            stop()
            status = "Standortzugriff fehlt"
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
        #if CAR
        active = false
        manager.allowsBackgroundLocationUpdates = false
        backgroundDrive = false
        idleStop?.cancel()
        idleStop = nil
        sign = nil
        street = nil
        mapMotion = CarMapMotion()
        roadPreview = nil
        requestedArea = nil
        candidateTrace = LiveTrace()
        readSample = nil
        obdStopped = nil
        #endif
        expiry?.cancel()
        expiry = nil
        disableMap()
        if let trip = recorder.finish() { store(trip) }
        active = false
        current = nil
        detecting = false
        newest = nil
        started = nil
        logbook = nil
        value = nil
        status = "GPS aus"
    }

    private func store(_ trip: Trip) {
        #if CAR
        candidateTrace = LiveTrace()
        if trace.trackingTrip { trace = LiveTrace() }
        #endif
        logbook?.save { $0.finish(trip) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if active && manager.authorizationStatus != .notDetermined { authorize() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations fixes: [CLLocation]) {
        guard active, let started else { return }
        let now = Date()
        for f in fixes {
            guard f.timestamp >= started, f.timestamp > (newest ?? .distantPast) else { continue }
            let point = Fix(time: f.timestamp, latitude: f.coordinate.latitude,
                            longitude: f.coordinate.longitude, kmh: f.speed * 3.6,
                            accuracy: f.horizontalAccuracy)
            guard point.usable(at: now) else {
                value = nil
                status = "Warte auf genaues GPS"
                continue
            }
            newest = point.time
            value = point.kmh
            status = "GPS ±\(Int(ceil(point.accuracy))) m"
            #if CAR
            updateCar(point, course: (0...35).contains(f.courseAccuracy) ? f.course : nil, now: now)
            #else
            if mapEnabled {
                let course = (0...35).contains(f.courseAccuracy) ? f.course : nil
                trace.update(point, course: course, now: now)
                scheduleTraceExpiry()
            }
            if let logbook {
                if let completed = recorder.record(point, now: now, vehicle: vehicle) { store(completed) }
                current = recorder.current
                detecting = recorder.detecting
                if let current, logbook.data.needsCheckpoint(for: current) {
                    logbook.save { $0.checkpoint(current) }
                }
            }
            #endif
            expiry?.cancel()
            let stamp = point.time
            let timeout = DispatchWorkItem { [weak self] in
                guard let self, self.active, self.newest == stamp else { return }
                self.value = nil
                self.status = "Warte auf GPS"
            }
            expiry = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, 5 + point.time.timeIntervalSinceNow),
                                          execute: timeout)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard active else { return }
        if (error as? CLError)?.code == .denied { stop() }
        value = nil
        status = "GPS nicht verfügbar"
    }
}
