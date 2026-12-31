import SwiftUI
import MapKit
import AVFoundation

extension Fix {
    var location: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
extension CarPlace {
    var location: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
extension CarRouteMotion.Point {
    var location: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

private actor NavigationRoads {
    private lazy var limits = Bundle.main.url(forResource: "austria", withExtension: "limits").flatMap(CarLimits.init)
    private lazy var tunnels = Bundle.main.url(forResource: "austria.tunnels", withExtension: "json").flatMap(CarTunnelIndex.init)
    private lazy var lanes = Bundle.main.url(forResource: "austria.lanes", withExtension: "bin")
        .flatMap { CarLaneIndex(url: $0) }

    func index() -> CarTunnelIndex? { tunnels }
    func laneIndex() -> CarLaneIndex? { lanes }
    func speedLimit(_ estimate: CarRouteMotion.Estimate) -> Int? { limits?.lookup(estimate) }
}

@MainActor final class CarNavigation: ObservableObject {
    struct Leg {
        let route: MKRoute
        let plan: CarGuidance
    }

    private(set) var tour: CarTour<Leg>?
    private(set) var template: MKPolyline?
    private(set) var laterLegs = [MKPolyline]()
    @Published var destination: CarPlace?
    @Published var routes = [MKRoute]()
    @Published var active = false
    @Published var error: String?
    @Published var busy = false
    @Published var instruction = ""
    @Published var remaining = [CLLocationCoordinate2D]()
    @Published private(set) var estimate: CarRouteMotion.Estimate?
    @Published private(set) var signalLost = false
    @Published private(set) var laneStatus = "Spurdaten werden geladen …"
    private let roads = NavigationRoads()
    private var tunnels: CarTunnelIndex?
    private var lanes: CarLaneIndex?
    private var loadingLanes = false
    private var junction = CarLaneAdvice.empty
    private var measuredAccuracy = Double.infinity
    private var motion: CarRouteMotion?
    private var estimatedLimit: Int?
    private var routePlan: CarGuidance?
    private var measured: CarGuidance.Match?
    private var measuredAt: Date?

    func projectedMarker(for fix: Fix, heading: Double?) -> CarRouteMotion.Point? {
        guard active, !signalLost, measuredAt == fix.time, let measured else { return nil }
        return routePlan?.mapProjection(measured, fix: fix, heading: heading)
    }
    private var following = [CLLocationCoordinate2D]()
    private var estimatedLine = [CLLocationCoordinate2D]()
    var assist = true {
        didSet { if !assist { discardEstimate() } }
    }
    var displayLine: [CLLocationCoordinate2D] { estimate == nil ? remaining : estimatedLine }
    var guidance: String {
        if let estimate { return hint(estimate.remaining) }
        return error ?? instruction
    }
    var progress: Double? {
        guard active, !signalLost || estimate != nil else { return nil }
        guard let fraction = measured?.progress(estimatedMetres: estimate?.remaining) else { return nil }
        return tour?.progress(fraction) ?? fraction
    }
    var distanceToTurn: Double? {
        guard active, !signalLost || estimate != nil else { return nil }
        return estimate?.remaining ?? measured?.metres
    }
    var signs: CarLaneAdvice {
        guard active, let measured, !signalLost || estimate != nil else { return .empty }
        return junction.visible(metres: estimate?.remaining ?? measured.metres, gap: measured.gap,
                                accuracy: measuredAccuracy, estimated: estimate != nil)
    }
    func loadLanes() async {
        guard lanes == nil, !loadingLanes else { return }
        loadingLanes = true
        defer { loadingLanes = false }
        lanes = await roads.laneIndex()
        if let plan = routePlan, let measured {
            junction = plan.signs(for: measured, using: lanes)
        }
        laneStatus = lanes.map { "Österreich · Spuren und Ausfahrten · \($0.date)" } ?? "Spurdaten derzeit nicht verfügbar"
    }
    private var request: MKDirections?
    private let speech = AVSpeechSynthesizer()
    private var misses = 0
    private var lastRequest = Date.distantPast
    private var announcements = CarDirectionsVoice()
    var voice = true {
        didSet { if !voice { speech.stopSpeaking(at: .immediate) } }
    }

    func calculate(from fix: Fix, to target: CarPlace, reroute: Bool = false) {
        request?.cancel()
        let plan = MKDirections.Request()
        plan.source = MKMapItem(placemark: MKPlacemark(coordinate: fix.location))
        plan.destination = MKMapItem(placemark: MKPlacemark(coordinate: target.location))
        plan.transportType = .automobile
        plan.requestsAlternateRoutes = !reroute
        let query = MKDirections(request: plan)
        request = query
        if !reroute {
            routes = []
            remaining = []
            destination = target
        }
        busy = true
        error = nil
        lastRequest = Date()
        Task { @MainActor [weak self] in
            let result = try? await query.calculate()
            guard let self, self.request === query else { return }
            self.busy = false
            self.request = nil
            guard let result, !result.routes.isEmpty else {
                self.error = "Keine Route verfügbar. Verbindung und Ziel prüfen."
                return
            }
            if reroute { self.start(result.routes[0]) }
            else { self.routes = result.routes }
        }
    }

    func leg(_ route: MKRoute) -> Leg? {
        let steps = route.steps.map { step in
            CarGuidance.Step(points: coordinates(step.polyline).map {
                CarRouteMotion.Point(latitude: $0.latitude, longitude: $0.longitude)
            }, instructions: step.instructions)
        }
        guard let plan = CarGuidance(steps: steps), route.distance > 0 else { return nil }
        return Leg(route: route, plan: plan)
    }

    @discardableResult func start(_ route: MKRoute) -> Bool {
        guard let leg = leg(route) else {
            error = "Die Route enthält keine durchgängige Wegbeschreibung. Bitte eine andere Route wählen."
            return false
        }
        // A recalculation replaces only the road to the next GPX waypoint.
        tour?.replaceCurrent(leg, length: route.distance)
        activate(leg)
        return true
    }

    func startTour(_ journey: CarTour<Leg>, original: MKPolyline) {
        clear()
        template = original
        startSection(journey)
    }

    private func startSection(_ journey: CarTour<Leg>) {
        tour = journey
        laterLegs = journey.next.map { $0.route.polyline }
        destination = CarPlace(title: journey.status, latitude: journey.target.latitude, longitude: journey.target.longitude)
        activate(journey.current)
    }

    private func activate(_ leg: Leg) {
        routePlan = leg.plan
        measured = nil
        measuredAt = nil
        junction = .empty
        if lanes == nil { Task { [weak self] in await self?.loadLanes() } }
        speech.stopSpeaking(at: .immediate)
        discardEstimate()
        signalLost = false
        if tunnels == nil {
            Task { [weak self, roads] in
                let index = await roads.index()
                self?.tunnels = index
            }
        }
        routes = [leg.route]
        active = true
        misses = 0
        error = nil
        announcements = CarDirectionsVoice()
        instruction = destination?.title ?? ""
        remaining = coordinates(leg.route.polyline)
    }

    func clear() {
        tour = nil
        template = nil
        laterLegs = []
        routePlan = nil
        measured = nil
        measuredAt = nil
        junction = .empty
        discardEstimate()
        signalLost = false
        request?.cancel()
        request = nil
        speech.stopSpeaking(at: .immediate)
        instruction = ""
        active = false
        busy = false
        routes = []
        remaining = []
        destination = nil
        error = nil
    }

    func discardEstimate() {
        motion = nil
        following = []
        estimatedLine = []
        estimatedLimit = nil
        if estimate != nil { estimate = nil }
    }

    func tick(last: Date?, obd: Double?, speedLimit: Int?, now: Date) {
        guard active else { return }
        let stale = last.map { !(0..<3).contains(now.timeIntervalSince($0)) } ?? true
        if stale != signalLost { signalLost = stale }
        guard let last, now >= last else { discardEstimate(); return }
        guard assist, motion != nil else { return }
        let value = motion?.advance(at: ProcessInfo.processInfo.systemUptime, obd: obd,
                                    speedLimit: estimatedLimit ?? speedLimit, tunnels: tunnels)
        if motion?.valid != true { discardEstimate(); return }
        guard let value, stale, let motion else {
            if estimate != nil { estimate = nil }
            return
        }
        guard value != estimate else { return }
        estimatedLine = [value.point.location] + motion.path.points[value.segment...].map(\.location) + following
        estimate = value
        Task { [weak self, roads] in
            let limit = await roads.speedLimit(value)
            if self?.estimate == value, let limit { self?.estimatedLimit = limit }
        }
    }

    private func hint(_ metres: Double) -> String {
        let length = metres >= 1000 ? quantity(metres / 1000, 1, " km") : quantity(metres, 0, " m")
        guard let measured else { return instruction }
        return "In \(length) · \(measured.action)"
    }

    var followingInstruction: String? {
        guard let measured, !signalLost || estimate != nil else { return nil }
        return measured.then(at: estimate?.remaining ?? measured.metres)
    }
    private func coordinates(_ line: MKPolyline) -> [CLLocationCoordinate2D] {
        (0..<line.pointCount).map { line.points()[$0].coordinate }
    }
    func say(_ text: String) {
        let line = AVSpeechUtterance(string: text)
        line.voice = AVSpeechSynthesisVoice(language: "de-AT") ?? AVSpeechSynthesisVoice(language: "de-DE")
        speech.speak(line)
    }
    func update(_ fix: Fix) {
        guard active, let routePlan, let destination else { return }
        discardEstimate()
        let now = Date()
        let intermediate = tour?.final == false
        guard let match = routePlan.match(fix, now: now, intermediate: intermediate) else {
            measured = nil
            junction = .empty
            signalLost = true
            return
        }
        signalLost = false
        if match.offRoute(accuracy: fix.accuracy) {
            measured = nil
            junction = .empty
            instruction = "Abseits der Route"
            misses += 1
            if misses >= 2 && !busy && now.timeIntervalSince(lastRequest) >= 5 {
                calculate(from: fix, to: destination, reroute: true)
            }
            return
        }
        misses = 0
        if request != nil {
            request?.cancel()
            request = nil
            busy = false
        }
        error = nil
        guard match.gap <= 30 else {
            measured = nil
            junction = .empty
            instruction = match.gap > 65 ? "Abseits der Route" : "Position ungenau"
            return
        }
        measured = match
        measuredAt = fix.time
        measuredAccuracy = fix.accuracy
        junction = routePlan.signs(for: match, using: lanes)
        let phrase = voice ? announcements.phrase(for: match, fix: fix, now: now, exit: junction.exit,
                                                 intermediate: intermediate) : nil
        if match.arrived, fix.accuracy <= 25 {
            if var journey = tour, journey.advance() {
                startSection(journey)
            } else {
                clear()
            }
            if let phrase { say(phrase) }
            return
        }
        remaining = routePlan.remaining(after: match).map(\.location)
        instruction = hint(match.metres)
        if assist, match.gap <= 18, fix.accuracy <= 20, let leg = routePlan.leg(after: match) {
            motion = CarRouteMotion(fix: fix, now: now, uptime: ProcessInfo.processInfo.systemUptime,
                                    gap: match.gap, path: leg, destination: match.destination)
            following = routePlan.following(match).map(\.location)
        }
        if let phrase {
            speech.stopSpeaking(at: .immediate)
            say(phrase)
        }
    }
}

struct RoutePicker: View {
    @ObservedObject var nav: CarNavigation
    @ObservedObject var speed: Speed
    @ObservedObject var book: Logbook
    @ObservedObject var adapter: CarAdapter
    @Environment(\.dismiss) private var dismiss
    var favorite: String?
    @State private var query = ""
    @State private var found: [CarPlace] = []
    @State private var draft: CarPlaceDraft?
    @State private var picked: CarPlace?
    @State private var replacement: (old: CarPlace, new: CarPlace)?
    @State private var removing: CarPlace?
    @State private var search: MKLocalSearch?
    @State private var localSearch: UUID?
    @AppStorage("offlineSearch") private var offline = true
    @State private var error: String?
    @AppStorage("voice") private var voice = true
    @AppStorage("tunnelAssist") private var assist = true
    @AppStorage("handsFree") private var lock = false

    private var locked: Bool { adapter.controlsLocked(lock, gps: speed.position) }

    private var currentPlace: CarPlace? {
        guard let point = speed.position, speed.value != nil, point.usable(at: Date()) else { return nil }
        return CarDestination.place(point.latitude, point.longitude)
    }

    private func lookup() {
        search?.cancel()
        search = nil
        localSearch = nil
        found = []
        error = nil
        guard !locked else { error = "Bedienung nur im Stand"; return }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        switch CarDestination.parse(term) {
        case .coordinate(let lat, let lon):
            found = [CarDestination.place(lat, lon)]
            return
        case .invalidCoordinates:
            error = "Breite zwischen −85 und 85, Länge zwischen −180 und 180 eingeben."
            return
        case .search:
            guard term.count >= 3 else { error = "Mindestens drei Zeichen eingeben."; return }
        }
        if offline {
            guard let url = Bundle.main.url(forResource: "austria", withExtension: "addr") else {
                error = "Adressindex fehlt."
                return
            }
            let token = UUID(), text = query, point = speed.position
            localSearch = token
            Task { @MainActor in
                let results = await Task.detached(priority: .userInitiated) {
                    CarAddresses.lookup(text, near: point, url: url)
                }.value
                guard token == localSearch else { return }
                localSearch = nil
                found = results
                if found.isEmpty { error = "Keine Adresse gefunden. Bitte Ort, Straße und Hausnummer eingeben." }
            }
            return
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let location = speed.position?.location {
            request.region = MKCoordinateRegion(center: location, latitudinalMeters: 50000, longitudinalMeters: 50000)
        }
        let task = MKLocalSearch(request: request)
        search = task
        error = nil
        Task { @MainActor in
            let result = try? await task.start()
            guard task === search else { return }
            search = nil
            found = (result?.mapItems ?? []).map { item in
                let p = item.placemark
                return CarPlace(title: p.title ?? item.name ?? query, latitude: p.coordinate.latitude, longitude: p.coordinate.longitude)
            }
            if found.isEmpty { error = "Kein Ziel gefunden. Schreibweise und Verbindung prüfen." }
        }
    }
    private func choose(_ place: CarPlace, replacing previous: CarPlace? = nil) {
        guard !locked else { error = "Bedienung nur im Stand"; return }
        var stored = false
        if let favorite {
            guard book.loaded, !book.unsaved else { error = "Bitte das Fahrtenbuch zuerst laden und sichern."; return }
            switch book.savePlace(place, name: favorite, replacing: previous) {
            case .confirm(let old):
                replacement = (old, place)
                return
            case .saved:
                guard !book.unsaved else { error = "Änderung noch nicht gesichert."; return }
                stored = true
            default:
                error = "Bitte die gespeicherten Orte unter „Navi“ prüfen und erneut wählen."
                return
            }
        }
        guard let point = speed.position, speed.value != nil, point.usable(at: Date()) else {
            error = (stored ? "Ort gespeichert. " : "") + "Für die Route zuerst GPS starten und auf eine aktuelle Position warten."
            return
        }
        error = nil
        nav.calculate(from: point, to: place)
    }

    @ViewBuilder private var placeActions: some View {
        Section {
            Button("Auf Karte wählen") {
                let here = currentPlace
                draft = CarPlaceDraft(point: here ?? CarDestination.place(47.6, 14.2), map: true, overview: here == nil)
            }.accessibilityIdentifier("nav-map-pick").disabled(locked || nav.busy)
            if favorite == nil {
                Button("Aktuelle Position speichern") {
                    guard let here = currentPlace else { error = "Warte auf GPS."; return }
                    draft = CarPlaceDraft(point: here, map: false)
                }.accessibilityIdentifier("nav-save-current").disabled(locked || !book.loaded || book.unsaved)
            }
        } footer: {
            Text("„Auf Karte wählen“ öffnet Apple Karten. Koordinaten wie 47.0717, 15.4312 lassen sich direkt im Suchfeld eingeben.")
        }
        if favorite == nil {
            Section("Gespeicherte Orte") {
                ForEach((book.data.places ?? []).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) { place in
                    Button("\(place.title) · \(place.date.formatted())") { choose(place) }
                        .swipeActions(allowsFullSwipe: false) {
                            Button("Entfernen", role: .destructive) { removing = place }
                                .disabled(locked || !book.loaded || book.unsaved)
                        }
                }
            }
        }
    }
    var body: some View {
        List {
            if nav.active {
                if let tour = nav.tour { Text(tour.status).bold() }
                Text(nav.guidance)
                if let then = nav.followingInstruction { Text(then).font(.subheadline) }
                CarRouteRibbon(progress: nav.progress, signs: nav.signs)
                if let estimate = nav.estimate {
                    Label(estimate.label, systemImage: "location.north.line.fill").foregroundStyle(CarStyle.amber)
                } else if nav.signalLost {
                    Text("GPS fehlt").foregroundStyle(CarStyle.amber)
                }
                Button("Zielführung beenden", role: .destructive) { nav.clear(); dismiss() }
            } else {
                Section {
                    Picker("Zielsuche", selection: $offline) {
                        Text("Österreich offline").tag(true)
                        Text("Apple Karten").tag(false)
                    }.pickerStyle(.segmented).onChange(of: offline) { _, _ in
                        search?.cancel(); search = nil; localSearch = nil; error = nil; found = []
                    }
                    TextField(offline ? "Graz Hauptplatz 1" : "Adresse oder Ort", text: $query)
                        .submitLabel(.search).onSubmit(lookup)
                    Button("Ziel suchen", action: lookup).disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                    if search != nil || localSearch != nil || nav.busy { ProgressView() }
                    if let problem = error ?? nav.error { Text(problem).foregroundStyle(.orange) }
                } footer: {
                    Text(offline ? "Die Adresssuche läuft lokal. Erst bei Auswahl eines Ziels berechnet Apple Karten die Route vom aktuellen Standort online." : "Apple Karten verarbeitet die Suche und die Route vom aktuellen Standort zum Ziel online.")
                    if let favorite { Text("Ein Suchtreffer wird bei Auswahl lokal als \(favorite) gespeichert.") }
                }
                if let target = nav.destination, !nav.routes.isEmpty {
                    Section(target.title) {
                        ForEach(nav.routes.indices, id: \.self) { i in
                            let route = nav.routes[i]
                            Button {
                                guard !locked else { error = "Bedienung nur im Stand"; return }
                                nav.voice = voice
                                guard nav.start(route) else { return }
                                speed.enableMap()
                                dismiss()
                            } label: {
                                VStack(alignment: .leading) {
                                    Text((i == 0 ? "Hauptroute" : "Alternative") + " starten").bold()
                                    Text("\(distanceLabel(route.distance)) · \(quantity(route.expectedTravelTime / 60, 0, " min")) · \(route.name)")
                                }
                            }.tint(i == 0 ? CarStyle.blue : CarStyle.violet).disabled(locked)
                        }
                    }
                }
                ForEach(found) { result in
                    Button(result.title) { choose(result) }
                        .swipeActions(allowsFullSwipe: false) {
                            Button("Ort speichern") { draft = CarPlaceDraft(point: result, map: false) }
                                .disabled(locked || !book.loaded || book.unsaved)
                        }
                }
                placeActions
            }
            if favorite == nil {
                CarGPXButton(nav: nav, speed: speed, adapter: adapter) { dismiss() }
            }
            Toggle("Sprachansagen", isOn: $voice).onChange(of: voice) { _, value in nav.voice = value }
            Button("Testansage abspielen") { nav.say("In 300 Metern rechts abbiegen.") }
            NavigationLink("Fahransicht") { CarDriveSettings() }
            Section {
                Toggle(CarSetting.tunnel.rawValue, isOn: $assist).accessibilityIdentifier("tunnel-assist")
            } footer: {
                Text("Die Karte schätzt die Position ab drei Sekunden ohne GPS. Sie verwendet das OBD-Tempo oder die letzte Geschwindigkeit. Vor Abbiegungen und dem Ziel bleibt der Pfeil stehen. Für das Fahrtenbuch zählen nur gemessene Positionen.")
            }
            Text(nav.laneStatus).font(.footnote).foregroundStyle(.secondary)
                .accessibilityIdentifier("nav-lane-data")
        }.navigationTitle(favorite ?? "Navi")
        .sheet(item: $draft, onDismiss: {
            guard let place = picked else { return }
            picked = nil
            search?.cancel()
            search = nil
            localSearch = nil
            found = [place]
            choose(place)
        }) { item in
            CarPlacePicker(draft: item, book: book, speed: speed, adapter: adapter) { picked = $0 }
        }
        .alert("Ort ersetzen?", isPresented: Binding(get: { replacement != nil }, set: {
            if !$0 { replacement = nil }
        }), presenting: replacement) { change in
            Button("Ersetzen", role: .destructive) { choose(change.new, replacing: change.old) }
            Button("Abbrechen", role: .cancel) {}
        } message: { change in Text("\(change.old.title) durch \(change.new.title) ersetzen?") }
        .alert("Ort entfernen?", isPresented: Binding(get: { removing != nil }, set: {
            if !$0 { removing = nil }
        }), presenting: removing) { place in
            Button("Entfernen", role: .destructive) {
                guard !locked, book.loaded, !book.unsaved else { return }
                book.save { $0.places?.removeAll { $0 == place } }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { place in Text(place.title) }
        .task { await nav.loadLanes() }
        .onDisappear { search?.cancel(); search = nil; localSearch = nil }
    }
}

struct LocalRoadMap: View {
    @ObservedObject var speed: Speed
    let origin: Fix
    let roads: [CarLimits.Road]
    let places: [CarPlace]
    @Binding var expanded: Bool
    let alignMount: () -> Void
    @EnvironmentObject private var mount: CarMountBearing
    @AppStorage("courseUp") private var courseUp = false
    @State private var extent = 880.0
    @AppStorage("trail") private var showTrail = true
    @State private var scalePolicy = CarMapZoom()
    @AppStorage("automaticZoom") private var automaticZoom = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var markerHeading: Double? { mount.heading ?? speed.mapMotion.heading }
    private var bearing: Double { courseUp ? markerHeading ?? 0 : 0 }

    private func adjustPreview(_ factor: Double) {
        scalePolicy.manual(at: ProcessInfo.processInfo.systemUptime)
        extent = min(1050, max(120, extent * factor))
    }
    private func updatePreview() {
        guard automaticZoom, let change = scalePolicy.update(speed: speed.value, metres: nil,
                                                              at: ProcessInfo.processInfo.systemUptime) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: change.duration)) { extent = change.previewSpan }
    }

    var body: some View {
        ZStack {
            CarStyle.surface
            CarRoadCanvas(origin: origin, focus: speed.mapMotion.position ?? origin, roads: roads, places: places,
                          extent: extent, bearing: bearing, trailPoints: showTrail ? speed.trace.points : [])
            if speed.value != nil, speed.mapMotion.position != nil {
                Image(systemName: markerHeading == nil ? "circle.fill" : "location.north.fill")
                    .font(.title2).foregroundStyle(CarStyle.night)
                    .rotationEffect(.degrees((markerHeading ?? 0) - bearing))
                    .padding(9).background(CarStyle.blue, in: Circle()).overlay(Circle().stroke(.white, lineWidth: 2)).shadow(radius: 3)
            }
            VStack {
                HStack {
                    Button { expanded.toggle() } label: {
                        Label(expanded ? "Verkleinern" : "Vollbild", systemImage: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .labelStyle(.iconOnly)
                    }
                    if expanded { SpeedSign(limit: speed.speedLimit) }
                    if speed.value == nil { Text("GPS fehlt").font(.caption.bold()).foregroundStyle(.orange) }
                    Spacer()
                    CarStreetLabel(name: speed.streetName)
                    Spacer()
                    Button { adjustPreview(2) } label: { Image(systemName: "minus") }.accessibilityLabel("Herauszoomen")
                    Button { adjustPreview(0.5) } label: { Image(systemName: "plus") }.accessibilityLabel("Hineinzoomen")
                }
                Spacer()
                HStack {
                    Spacer()
                    Button("0°") { courseUp = true; alignMount() }
                        .accessibilityLabel("Kompass zentrieren · Fahrtrichtung oben")
                        .disabled(speed.value == nil)
                    Button { courseUp.toggle() } label: {
                        Image(systemName: courseUp ? "safari" : "location.north")
                    }.accessibilityLabel(courseUp ? "Nord oben" : "Fahrtrichtung")
                }
                Text("Offline · © OpenStreetMap-Mitwirkende").font(.caption2).foregroundStyle(.white)
                    .padding(4).background(CarStyle.night.opacity(0.85), in: Capsule())
            }.padding(9).buttonStyle(.borderedProminent).tint(CarStyle.night).foregroundStyle(CarStyle.blue)
                .dynamicTypeSize(...DynamicTypeSize.large)
        }.clipShape(RoundedRectangle(cornerRadius: 18))
        .onChange(of: speed.mapMotion.position?.time, initial: true) { _, _ in updatePreview() }
        .onChange(of: automaticZoom) { _, _ in scalePolicy = CarMapZoom(); updatePreview() }
    }
}

struct CarMap: View {
    @ObservedObject var speed: Speed
    @ObservedObject var nav: CarNavigation
    let places: [CarPlace]
    @Binding var expanded: Bool
    let alignMount: () -> Void
    @EnvironmentObject private var mount: CarMountBearing
    @State private var camera: MapCameraPosition = .automatic
    @State private var follow = true
    @State private var heading = 0.0
    @State private var zoom = 950.0
    @State private var scalePolicy = CarMapZoom()
    @State private var lastGesture: TimeInterval?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @AppStorage("automaticZoom") private var automaticZoom = true
    @AppStorage("automaticCenter") private var automaticCenter = true
    @AppStorage("centerDelay") private var centerDelay = 15
    @State private var center: CLLocationCoordinate2D?
    @AppStorage("courseUp") private var courseUp = false
    @AppStorage("mapHybrid") private var hybrid = false
    @AppStorage("trail") private var showTrail = true
    @AppStorage("simpleNight") private var simpleNight = false
    @Environment(\.colorScheme) private var colorScheme
    private var reduced: Bool { simpleNight && colorScheme == .dark }
    private var style: MapStyle {
        if reduced { return .standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll) }
        return hybrid ? .hybrid : .standard(elevation: .flat, emphasis: .muted)
    }
    private var markerPoint: CarRouteMotion.Point? {
        if let estimate = nav.estimate { return estimate.point }
        guard speed.value != nil, !nav.signalLost, let fix = speed.mapMotion.position else { return nil }
        if follow, let point = nav.projectedMarker(for: fix, heading: speed.mapMotion.heading) { return point }
        return .init(latitude: fix.latitude, longitude: fix.longitude)
    }
    private var marker: CLLocationCoordinate2D? { markerPoint?.location }
    private var markerHeading: Double? { mount.heading ?? nav.estimate?.heading ?? speed.mapMotion.heading }
    private struct CameraUpdate: Equatable {
        let time: Date?
        let marker: CarRouteMotion.Point?
        let bearing: Double?
    }
    private var cameraUpdate: CameraUpdate {
        CameraUpdate(time: speed.mapMotion.position?.time, marker: markerPoint, bearing: courseUp ? markerHeading : nil)
    }
    private var hasPosition: Bool { marker != nil }
    private func resume() {
        follow = true
        lastGesture = nil
        centre()
    }
    private func noteGesture(zoomed: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if zoomed { scalePolicy.manual(at: now) }
        if lastGesture.map({ now - $0 >= 0.15 }) ?? true { lastGesture = now }
    }
    private func centre(_ offset: Double = 1) {
        let anchor = follow && hasPosition ? marker : center
        guard let anchor else { return }
        var duration = 0.0
        if offset != 1 {
            if follow { scalePolicy.manual(at: ProcessInfo.processInfo.systemUptime) }
            else { noteGesture(zoomed: true) }
            zoom = min(300000, max(100, zoom * offset))
        } else if automaticZoom, follow, hasPosition,
                  let change = scalePolicy.update(speed: nav.estimate?.kmh ?? speed.value, metres: nav.distanceToTurn,
                                                  at: ProcessInfo.processInfo.systemUptime) {
            zoom = change.distance
            duration = change.duration
        }
        let rotation = follow ? (courseUp ? markerHeading ?? 0 : 0) : heading
        withAnimation(reduceMotion || duration == 0 ? nil : .easeInOut(duration: duration)) {
            camera = .camera(MapCamera(centerCoordinate: anchor, distance: zoom, heading: rotation, pitch: 0))
        }
    }
    // Rotation updates can arrive at 20 Hz. Rebuild the trail only for changed GPS data.
    @State private var lines = [[CLLocationCoordinate2D]]()
    private struct TrailKey: Equatable {
        let start, end: Date?
        let count: Int
    }
    private var trailKey: TrailKey {
        guard showTrail else { return TrailKey(start: nil, end: nil, count: 0) }
        let points = speed.trace.points
        return TrailKey(start: points.first?.fix.time, end: points.last?.fix.time, count: points.count)
    }
    private var segments: [[CLLocationCoordinate2D]] {
        CarDriveDisplay.lines(speed.trace, visible: showTrail).map { $0.map(\.location) }
    }
    var body: some View {
        GeometryReader { area in
            let beside = area.size.width >= 460 && area.size.width > area.size.height * 1.3
            let layout = beside ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 5))
            layout {
                if nav.active {
                    directions(compact: area.size.height < 270)
                        .frame(width: beside ? min(275, area.size.width * 0.39) : nil)
                }
                mapContent
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func directions(compact: Bool) -> some View {
        VStack(spacing: 3) {
            if !compact, let tour = nav.tour {
                Text(tour.status).font(.caption.bold()).foregroundStyle(CarStyle.violet)
            }
            if let estimate = nav.estimate {
                Label(estimate.label, systemImage: "location.north.fill")
                    .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                    .foregroundStyle(CarStyle.amber).accessibilityIdentifier("map-estimate")
            }
            Text(nav.guidance).font(compact ? .subheadline.bold() : .headline)
                .lineLimit(2).minimumScaleFactor(0.78).accessibilityIdentifier("map-guidance")
            if let then = nav.followingInstruction {
                Text(then).font(.subheadline).lineLimit(compact ? 1 : 2).minimumScaleFactor(0.78)
                    .foregroundStyle(CarStyle.muted).accessibilityIdentifier("map-next-turn")
            }
            CarRouteRibbon(progress: nav.progress, signs: nav.signs)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
        .padding(compact ? 5 : 8).background(CarStyle.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    private var mapContent: some View {
        return ZStack {
            Map(position: $camera, interactionModes: [.pan, .zoom, .rotate]) {
                ForEach(places) { place in
                    Marker(place.title, systemImage: place.title == "Parken" ? "parkingsign.circle.fill" : "mappin", coordinate: place.location)
                        .tint(place.mark?.color ?? .orange)
                }
                if let template = nav.template {
                    MapPolyline(template).stroke(CarStyle.violet, lineWidth: 10)
                    ForEach(nav.laterLegs.indices, id: \.self) { i in
                        MapPolyline(nav.laterLegs[i]).stroke(.blue.opacity(0.7), lineWidth: 6)
                    }
                }
                if nav.displayLine.count > 1 {
                    MapPolyline(coordinates: nav.displayLine).stroke(.blue, lineWidth: 7)
                }
                ForEach(lines.indices, id: \.self) { i in
                    MapPolyline(coordinates: lines[i]).stroke(nav.template == nil
                        ? Color(red: 0.71, green: 0.39, blue: 1) : Color.mint, lineWidth: 5)
                }
                if let marker {
                    Annotation(nav.estimate?.label ?? "Position", coordinate: marker) {
                        Image(systemName: markerHeading == nil ? "circle.fill" : "location.north.fill")
                            .font(.title2).foregroundStyle(.black)
                            .rotationEffect(.degrees((markerHeading ?? 0) - heading))
                            .padding(8).background(nav.estimate == nil ? CarStyle.blue : CarStyle.amber, in: Circle())
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                    }.annotationTitles(.hidden)
                }
            }
            .mapStyle(style)
            .mapControls { MapScaleView() }
            .onAppear { centre() }
            .onChange(of: trailKey, initial: true) { _, _ in lines = segments }
            .onChange(of: cameraUpdate) { _, _ in
                if follow && hasPosition && !camera.positionedByUser { centre() }
            }
            .onMapCameraChange(frequency: .continuous) { context in
                if camera.positionedByUser || !follow {
                    noteGesture(zoomed: abs(context.camera.distance - zoom) > 0.01)
                    zoom = context.camera.distance
                }
                center = context.camera.centerCoordinate
                heading = context.camera.heading
            }
            .onChange(of: camera.positionedByUser) { _, value in
                if value { follow = false; noteGesture() }
            }
            .onChange(of: automaticZoom) { _, _ in
                scalePolicy = CarMapZoom()
                if follow && hasPosition { centre() }
            }
            .task(id: lastGesture) {
                guard let lastGesture, automaticCenter, !follow else { return }
                do { try await Task.sleep(for: .seconds(CarMapZoom.delay(centerDelay))) } catch { return }
                guard !Task.isCancelled, self.lastGesture == lastGesture, !follow, hasPosition,
                      automaticCenter, phase == .active else { return }
                resume()
            }
            VStack {
                HStack(spacing: 5) {
                    control(expanded ? "Verkleinern" : "Vollbild", expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") { expanded.toggle() }
                    if !reduced { control("Ansicht", "square.2.layers.3d") { hybrid.toggle() } }
                    Spacer()
                    if follow && nav.estimate == nil && !nav.signalLost {
                        CarStreetLabel(name: speed.streetName)
                    }
                    Spacer()
                    control("Herauszoomen", "minus") { centre(2) }
                    control("Hineinzoomen", "plus") { centre(0.5) }
                    control("Karte schließen", "xmark") { expanded = false; speed.disableMap() }
                        .accessibilityIdentifier("close-map").disabled(nav.active)
                }
                Spacer(minLength: 0)
                HStack {
                    if expanded { SpeedSign(limit: speed.speedLimit) }
                    if !hasPosition {
                        Text("GPS fehlt").accessibilityIdentifier("map-no-gps").padding(8).background(CarStyle.surface, in: Capsule())
                    } else if expanded && nav.estimate == nil {
                        Text(quantity(speed.value, 0, " km/h")).font(.headline).padding(8)
                            .background(CarStyle.surface, in: Capsule()).accessibilityIdentifier("map-speed")
                    }
                    Spacer()
                    Button("0°") { courseUp = true; alignMount(); resume() }
                        .frame(width: 44, height: 44).background(CarStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("Kompass zentrieren · Fahrtrichtung oben").disabled(!hasPosition)
                        .accessibilityIdentifier("compass-center")
                    control(courseUp ? "Nord oben" : "Fahrtrichtung", courseUp ? "safari" : "location.north") {
                        courseUp.toggle(); resume()
                    }.disabled(!hasPosition).accessibilityIdentifier("map-orientation")
                    control("Zentrieren", follow ? "location.fill" : "location") { resume() }
                        .simultaneousGesture(LongPressGesture().onEnded { _ in
                            guard hasPosition else { return }
                            courseUp.toggle()
                            resume()
                        })
                        .disabled(!hasPosition).accessibilityIdentifier("recenter")
                        .accessibilityValue(!hasPosition ? "GPS fehlt" : follow ? "Folgt der Position" : "Pausiert")
                }
            }.font(.body.bold()).padding(.horizontal, 7).padding(.top, 6).padding(.bottom, 28)
        }.dynamicTypeSize(...DynamicTypeSize.xLarge).clipShape(RoundedRectangle(cornerRadius: 18))
    }
    private func control(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).labelStyle(.iconOnly).frame(width: 44, height: 44)
                .background(CarStyle.surface, in: RoundedRectangle(cornerRadius: 12))
        }
    }
}
