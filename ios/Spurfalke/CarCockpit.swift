import SwiftUI

enum CarStyle {
    static let night = Color(rgb: 0x09121e), surface = Color(rgb: 0x142437), border = Color(rgb: 0x2b4155)
    static let blue = Color(rgb: 0x62dcff), green = Color(rgb: 0x87dfb6), amber = Color(rgb: 0xffcc83)
    static let violet = Color(rgb: 0xc7b5ff), red = Color(rgb: 0xffa7a5), muted = Color(rgb: 0xb3c2d1)
    static let colors = [blue, green, amber, violet, Color(rgb: 0xfc8cbb), Color(rgb: 0x82e0d9)]
    static let names = ["Ozean", "Wald", "Bernstein", "Violett", "Rosa", "Türkis"]
}

private extension Color {
    init(rgb: Int) { self.init(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255) }
}

private enum Shortcut: String, CaseIterable, Identifiable {
    case navigation = "Navi", radar = "Radar", warning = "Gefahr", parking = "Parken", trips = "Fahrten"
    case car = "Fahrzeug", meter = "Taxometer", home = "Zuhause", work = "Arbeit"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .navigation: return "location.north.fill"
        case .radar: return "dot.radiowaves.left.and.right"
        case .warning: return "exclamationmark.triangle.fill"
        case .parking: return "parkingsign.circle.fill"
        case .trips: return "clock.arrow.circlepath"
        case .car: return "car.fill"
        case .meter: return "eurosign.circle.fill"
        case .home: return "house.fill"
        case .work: return "briefcase.fill"
        }
    }
    var color: Color {
        switch self {
        case .radar: return CarStyle.amber
        case .warning: return CarStyle.red
        case .trips: return CarStyle.violet
        case .meter: return CarStyle.green
        default: return CarStyle.blue
        }
    }
    static func sorted(_ order: String) -> [Shortcut] {
        let saved = order.split(separator: ",").compactMap { Shortcut(rawValue: String($0)) }
        return saved + allCases.filter { !saved.contains($0) }
    }
}

private enum Metric: String, CaseIterable {
    case distance = "Fahrtstrecke", duration = "Fahrzeit", odometer = "Kilometerstand", range = "Restreichweite"
    case coolant = "Kühlmittel", voltage = "Bordspannung", rpm = "Drehzahl", fuel = "Tankfüllstand"
    case flow = "Momentanverbrauch", average = "Ø Verbrauch", warmth = "Warmlauf · Kühlmittel"
    case oil = "Motoröltemperatur", boost = "Turbo · Ladedruck"
}

struct CarRoot: View {
    @AppStorage("activeCar", store: .standard) private var selected = ""
    @StateObject private var adapter = CarAdapter()
    var body: some View {
        let id = UUID(uuidString: selected)
        CarVehicle(profile: id, adapter: adapter)
            .id(selected)
            .defaultAppStorage(id.flatMap { UserDefaults(suiteName: "at.mlautner.spurfalke.ios." + $0.uuidString) } ?? .standard)
            .environmentObject(adapter.identity)
            .onChange(of: selected) { _, _ in adapter.profileChanged() }
            .onDisappear { adapter.suspend() }
    }
}

private struct CarVehicle: View {
    private struct PriceContext: Equatable {
        let profile, vehicles: String
        let tags: Data
        let ready: Bool
    }
    @AppStorage("activeCar", store: .standard) private var profileKey = ""
    @AppStorage("carList", store: .standard) private var vehicles = ""
    @AppStorage("paper-tags", store: .standard) private var tags = Data()
    @StateObject private var speed = Speed()
    @StateObject private var mount: CarMountDriver
    @StateObject private var book: Logbook
    let adapter: CarAdapter
    @AppStorage("odometer") private var existing = ""
    @AppStorage("carOdometerAt") private var baseline = -1.0
    init(profile: UUID?, adapter: CarAdapter) {
        _book = StateObject(wrappedValue: Logbook(profile: profile))
        _mount = StateObject(wrappedValue: CarMountDriver(profile: profile))
        self.adapter = adapter
    }

    var body: some View {
        let live = speed.current.map { $0.id == book.data.trips.first?.id ? 0 : $0.metres } ?? 0
        let total = book.loaded ? (book.closedMetres + live) / 1000 : nil
        let context = PriceContext(profile: profileKey, vehicles: vehicles, tags: tags, ready: book.loaded)
        CarDashboard(speed: speed, book: book, adapter: adapter)
            .task(id: context) {
                if context.ready {
                    await book.loadPrices(profile: context.profile, vehicles: context.vehicles, tags: context.tags)
                }
            }
            .environmentObject(mount)
            .environmentObject(mount.bearing)
            .environment(\.carTripKilometres, total)
            .onChange(of: book.loaded, initial: true) { _, loaded in
                // Existing profiles already include their prior journeys.
                if loaded, baseline < 0, !existing.isEmpty, let total { baseline = total }
            }
    }
}

private struct CarDashboard: View {
    @ObservedObject private var speed: Speed
    @ObservedObject private var book: Logbook
    @ObservedObject private var adapter: CarAdapter
    @StateObject private var nav = CarNavigation()
    @EnvironmentObject private var mount: CarMountDriver
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var vertical
    @AppStorage("name") private var name = ""
    @AppStorage("model") private var model = ""
    @CarMileage private var odometer: String
    @AppStorage("capacity") private var capacity = ""
    @AppStorage("distance") private var distance = ""
    @AppStorage("rate") private var rate = ""
    @AppStorage("recordTrips") private var record = false
    @AppStorage("saveRoute") private var history = false
    @AppStorage("saveSensors") private var sensors = false
    @AppStorage("pollExtras") private var pollExtras = true
    @AppStorage("backgroundDrive") private var backgroundDrive = false
    @AppStorage("handsFree") private var lock = false
    @AppStorage("accent") private var theme = 0
    @AppStorage("actions") private var order = ""
    @AppStorage("hiddenActions") private var hidden = ""
    @AppStorage("voice") private var voice = true
    @AppStorage("tunnelAssist") private var assist = true
    @AppStorage("automaticZoom") private var automaticZoom = true
    @AppStorage("automaticCenter") private var automaticCenter = true
    @AppStorage("centerDelay") private var centerDelay = 15
    @AppStorage("autoFull") private var autoFull = false
    @State private var autoScreen = CarFullScreen()
    @State private var markers = CarMarkers()
    @State private var selection = 0
    @State private var sheet: Shortcut?
    @State private var expanded = false
    @State private var message: String?
    @State private var toast: String?
    @State private var showDetails = false
    @State private var newName = ""
    @AppStorage("carList", store: .standard) private var carList = ""
    @AppStorage("activeCar", store: .standard) private var selected = ""
    private var settings = CostSettings()
    private var vehicle: String { name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Mein Auto" : name }
    private var accent: Color { CarStyle.colors.indices.contains(theme) ? CarStyle.colors[theme] : CarStyle.blue }
    private var wide: Bool { vertical == .compact }
    private var lambdaVersion: Int? {
        book.loaded && !book.unsaved && CarLambdaScale.eligible(model: model, selection: settings.selection)
            ? book.archiveVersion : nil
    }
    private var disabled: Bool {
        adapter.controlsLocked(lock, gps: speed.position)
    }
    private var trackMount: Bool {
        phase == .active && selection == 0 && sheet == nil && speed.active && speed.position != nil &&
            (speed.mapEnabled || speed.roadPreview?.roads.isEmpty == false) && mount.mode != .gps
    }

    private var screenInput: CarFullScreen.Input {
        .init(trip: speed.current?.id, enabled: autoFull,
              visible: phase == .active && selection == 0 && sheet == nil,
              hasMap: speed.active && (speed.mapEnabled || speed.roadPreview?.roads.isEmpty == false))
    }

    private func updateScreen(_ input: CarFullScreen.Input) {
        let next = autoScreen.update(input, expanded: expanded)
        if expanded != next { expanded = next }
    }

    private func alignMount() {
        guard mount.available else { toast = "Fahrtrichtung oben · nur GPS"; return }
        guard mount.parked(speed: speed, adapter: adapter) else {
            toast = "Fahrtrichtung oben · Kalibrierung nur im Stand"
            return
        }
        mount.select(.learning)
        toast = "Kompassabgleich nach 4 s geradeaus ab 15 km/h"
    }
    init(speed: Speed, book: Logbook, adapter: CarAdapter) {
        self.speed = speed
        self.book = book
        self.adapter = adapter
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            drive.tabItem { Label("Fahren", systemImage: "car.fill") }.tag(0)
            JournalView(book: book, driving: speed.active, fuel: true)
                .tabItem { Label("Tanken", systemImage: "fuelpump.fill") }.tag(1)
            preferences.tabItem { Label("Einstellungen", systemImage: "slider.horizontal.3") }.tag(2)
        }
        .environment(\.carPaperLocked, disabled)
        .tint(accent)
        .task(id: trackMount) {
            if trackMount { await mount.track(speed: speed, nav: nav) }
        }
        .onAppear { adapter.identity.maySwitch = Self.switchCheck(speed: speed, book: book) }
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                if let expiry = markers.expiry, Date() >= expiry {
                    markers = CarMarkers(book.data.places ?? [])
                }
                adapter.update(gps: speed.active, recording: speed.current != nil,
                               guided: nav.active, fix: speed.position?.time)
                if nav.active {
                    let now = Date()
                    nav.tick(last: speed.position?.time, obd: adapter.history.snapshot(at: now, live: true)[13],
                             speedLimit: speed.speedLimit, now: now)
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .task(id: lambdaVersion) { await book.prepareLambda(version: lambdaVersion) }
    }

    private var drivingTabs: some View {
        tabs
        .onChange(of: pollExtras, initial: true) { _, value in adapter.pollExtras = value }
        .onChange(of: assist, initial: true) { _, value in nav.assist = value }
        .onChange(of: voice, initial: true) { _, value in nav.voice = value }
        .onChange(of: screenInput, initial: true) { _, value in updateScreen(value) }
        .onChange(of: book.data.places, initial: true) { _, places in markers = CarMarkers(places ?? []) }
        .onChange(of: selection) { _, value in
            if value != 0 && disabled { selection = 0; message = "Bedienung nur im Stand" }
        }
        .onChange(of: speed.position?.time) { _, _ in
            if let point = speed.position { nav.update(point) }
            if disabled { selection = 0; sheet = nil }
        }
        .onChange(of: nav.active) { _, value in
            speed.guided = value
            if value, let point = speed.position { nav.update(point) }
        }
        .onChange(of: phase) { _, new in updatePhase(new) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            if book.unsaved || !book.loaded { book.retry() }
            book.retryMissingSamples()
        }
        .onChange(of: speed.active) { _, active in
            if !active {
                nav.clear()
                expanded = false
                if phase == .active { adapter.update(gps: false, recording: false, guided: false, fix: nil) }
            }
        }
    }

    private func updatePhase(_ new: ScenePhase) {
        if new == .background {
            nav.discardEstimate()
            if !speed.backgroundDrive { stop() }
            adapter.suspend()
        }
        if new == .active && (book.unsaved || !book.loaded) { book.retry() }
    }

    var body: some View {
        drivingTabs
        .sheet(item: $sheet) { action in
            if action == .trips {
                JournalView(book: book, driving: speed.active).presentationDragIndicator(.visible)
            } else {
                NavigationStack {
                    Group {
                        switch action {
                        case .meter: CarMeter(book: book, speed: speed, adapter: adapter)
                        case .car: CarSensors(adapter: adapter)
                        default:
                            RoutePicker(nav: nav, speed: speed, book: book, adapter: adapter,
                                        favorite: action == .home || action == .work ? action.rawValue : nil)
                        }
                    }.toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Schließen") { sheet = nil } }
                    }
                }
            }
        }
        .alert("Spurfalke CAR", isPresented: Binding(get: { message != nil || book.warning != nil }, set: {
            if !$0 { message = nil; book.warning = nil }
        })) { Button("OK") {} } message: { Text(message ?? book.warning ?? "") }
        .onDisappear { stop() }
        .environmentObject(speed)
        .environmentObject(adapter)
    }

    private static func switchCheck(speed: Speed, book: Logbook) -> () -> Bool {
        { [weak speed, weak book] in
            guard let speed, let book, UIApplication.shared.applicationState == .active else { return false }
            return !speed.active && book.loaded && !book.unsaved && book.data.pendingTrip == nil
        }
    }

    private func stop() {
        nav.clear()
        speed.stop()
        expanded = false
    }
    private func toggleGPS() {
        if speed.active { stop(); return }
        speed.history = history
        speed.sensors = sensors
        speed.backgroundDrive = backgroundDrive
        let diesel = settings.selection.dieselFuel
        let golf = model.hasPrefix("VW Golf VII") && diesel == true
        adapter.onSpeed = { [weak tracker = speed] kmh, at in tracker?.receiveOBD(kmh, at: at) }
        speed.obdStopped = { [weak adapter] now in
            adapter?.history.snapshot(at: now, live: true)[0x0D] == 0
        }
        speed.readSample = { [weak adapter] fix in
            CarSample(fix, readings: adapter?.history.snapshot(at: fix.time) ?? [:], diesel: diesel, golf: golf)
        }
        speed.start(vehicle: vehicle, logbook: record ? book : nil)
    }

    private var drive: some View {
        VStack(spacing: 8) {
            if !expanded {
                controls
                if toast != nil || book.unsaved || !book.loaded {
                    if !book.loaded || book.unsaved { Button("Fahrtenbuch erneut sichern oder laden") { book.retry() } }
                    else { Text(toast ?? "").font(.footnote.bold()).foregroundStyle(CarStyle.green) }
                }
            }
            if wide && !expanded {
                HStack(spacing: 8) {
                    map
                    ScrollView { gauges.frame(width: 190) }
                }
            } else {
                if !expanded { gauges }
                map
            }
            if !expanded { shortcuts }
        }
        .padding(.horizontal, expanded ? 0 : 10).padding(.vertical, 6)
        .background(CarStyle.night.ignoresSafeArea())
        .overlay {
            if expanded, let toast {
                Text(toast).font(.footnote.bold()).multilineTextAlignment(.center)
                    .padding(10).background(CarStyle.night.opacity(0.9), in: Capsule())
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if selection == 0 && sheet == nil {
                CarSensorNotice().padding(.bottom, expanded ? 16 : 68)
            }
        }
        .toolbar(expanded ? .hidden : .visible, for: .tabBar)
        .toolbarBackground(CarStyle.surface, for: .tabBar).toolbarBackground(.visible, for: .tabBar)
        .task(id: toast) {
            if toast != nil {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { toast = nil }
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                if speed.active { SpeedSign(limit: speed.speedLimit) }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Image(systemName: "car.fill")
                        Text("CAR").font(.caption.bold())
                    }.foregroundStyle(accent)
                    Text(vehicle).font(.headline).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Toggle(isOn: $record) {
                    Label("Fahrtenbuch", systemImage: "book.closed.fill").labelStyle(.iconOnly)
                }.fixedSize().accessibilityIdentifier("record-toggle").tint(CarStyle.green).disabled(speed.active)
                Button(action: toggleGPS) {
                    Label(speed.active ? "Stopp" : "GPS starten", systemImage: speed.active ? "stop.fill" : "location.fill")
                        .font(.subheadline.bold()).lineLimit(1).fixedSize().frame(minHeight: 28)
                }.buttonStyle(.borderedProminent).tint(speed.active ? CarStyle.amber : accent)
                    .foregroundStyle(CarStyle.night).disabled(!speed.active && record && !book.loaded)
                    .accessibilityLabel(speed.active ? "GPS stoppen" : "GPS starten")
                    .accessibilityIdentifier("gps-toggle")
            }
            if record && !speed.active && !wide {
                Text("Fahrtenbuch · Zeit und Strecke" + (history ? " · GPS-Spur" : "") + (sensors ? " · OBD" : ""))
                    .font(.caption).foregroundStyle(CarStyle.muted)
            }
        }.dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var gauges: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let values = adapter.history.snapshot(at: context.date, live: true)
            VStack(spacing: 5) {
                CarMetrics(speed: speed, values: values, costs: settings.calculate(book), journal: book.data, accent: accent, stacked: wide)
                    .onTapGesture { showDetails = true }
                    .onLongPressGesture { if !disabled { sheet = .car } }
                CarDriveReadings(gps: speed.value, values: values)
                ForEach(adapter.banners(context.date), id: \.self) { Text($0).font(.caption.bold()).foregroundStyle(CarStyle.amber) }
                if let warning = markers.nearby(speed.position, now: context.date) {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.bold()).foregroundStyle(CarStyle.amber)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(warning))
                        .accessibilityIdentifier("mark-nearby")
                } else if let due = book.data.reminders?.first(where: { $0.due(at: context.date, odometer: Tank.number(odometer)) }) {
                    Label("Fällig · " + due.kind, systemImage: "wrench.fill")
                        .font(.caption.bold()).foregroundStyle(CarStyle.amber)
                }
            }
            .padding(12)
            .background(LinearGradient(colors: [Color(rgb: 0x17394b), Color(rgb: 0x14263a), Color(rgb: 0x111e30)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20))
        }
        .alert("GPS", isPresented: $showDetails) { Button("OK") {} } message: {
            Text(speed.status + (speed.detecting ? " · Bewegung erkannt" : ""))
        }
    }

    @ViewBuilder private var map: some View {
        if speed.active && speed.mapEnabled {
            CarMap(speed: speed, nav: nav, places: markers.visible, expanded: $expanded, alignMount: alignMount)
        } else {
            ZStack(alignment: .bottomLeading) {
                if speed.active, let preview = speed.roadPreview, !preview.roads.isEmpty {
                    LocalRoadMap(speed: speed, origin: preview.origin, roads: preview.roads,
                                 places: markers.visible, expanded: $expanded, alignMount: alignMount)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "map.fill").font(.title).foregroundStyle(accent)
                        Text(speed.active ? "Live-Karte" : "GPS im Cockpit starten").font(.headline)
                        if !wide {
                            Text("In Österreich erscheint die Straßenübersicht mit GPS offline. Apple Karten lädt den Ausschnitt online.")
                                .font(.footnote).foregroundStyle(CarStyle.muted).multilineTextAlignment(.center)
                        }
                    }.dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .padding(12).padding(.bottom, speed.active ? 76 : 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(CarStyle.surface, in: RoundedRectangle(cornerRadius: 18))
                }
                // Keep one hit target in place while the first GPS roads load.
                if speed.active {
                    Button("Apple Karten · online") { speed.enableMap() }
                        .accessibilityIdentifier("open-map")
                        .buttonStyle(.borderedProminent).tint(CarStyle.night).foregroundStyle(CarStyle.blue)
                        .dynamicTypeSize(...DynamicTypeSize.large)
                        .padding(.leading, 9).padding(.bottom, 38)
                }
            }
        }
    }

    private var shortcuts: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Shortcut.sorted(order).filter { !hidden.split(separator: ",").contains(Substring($0.rawValue)) }) { action in
                    Button { run(action) } label: {
                        VStack(spacing: 4) {
                            Image(systemName: action.symbol).font(.title3)
                            Text(action.rawValue).font(.caption.bold())
                        }.frame(minWidth: 75, minHeight: wide ? 46 : 61)
                        .background(action == .navigation ? accent : CarStyle.surface, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(action == .navigation ? CarStyle.night : action.color)
                    }.accessibilityIdentifier("action-" + action.rawValue)
                }
            }.dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }
    private func run(_ action: Shortcut) {
        guard !disabled else { message = "Bedienung nur im Stand"; return }
        switch action {
        case .radar, .warning, .parking:
            let now = Date()
            guard let kind = CarMark(rawValue: action.rawValue), speed.value != nil,
                  let fix = speed.position, fix.usable(at: now) else { message = "Aktuelle GPS-Position fehlt."; return }
            guard book.loaded else { message = "Fahrtenbuch zuerst laden."; return }
            book.save { $0.mark(kind, at: fix, now: now) }
            if !book.unsaved { toast = action.rawValue + " · Position lokal gespeichert" }
        case .home, .work:
            if let place = book.data.places?.first(where: { $0.title == action.rawValue }),
               let fix = speed.position, speed.value != nil, fix.usable(at: Date()), !nav.active {
                nav.calculate(from: fix, to: place)
                sheet = .navigation
            } else { sheet = action }
        default: sheet = action
        }
    }

    private var preferences: some View {
        CarSettingsView { recognition } row: { setting($0) }
    }

    private var recognition: some View {
        Profile(name: $name, odometer: $odometer, capacity: $capacity, rate: $rate,
                distance: $distance, driving: speed.active, recognition: true)
    }

    @ViewBuilder private func setting(_ item: CarSetting) -> some View {
        let title = item.rawValue
        switch item {
        case .profile:
            NavigationLink(title) {
                Profile(name: $name, odometer: $odometer, capacity: $capacity, rate: $rate,
                        distance: $distance, driving: speed.active)
            }
        case .switchCar:
            NavigationLink(title) { garage }
                .disabled(speed.active || adapter.engaged || adapter.scanning || book.unsaved || !book.loaded)
        case .model: NavigationLink(title) { recognition }
        case .meter: NavigationLink(title) { CarMeter(book: book, speed: speed, adapter: adapter) }
        case .garage: NavigationLink(title) { CarGarageView(book: book) }.disabled(!book.loaded)
        case .prices: NavigationLink(title) { PriceList(book: book) }
        case .trips: NavigationLink(title) { JournalView(book: book, driving: speed.active) }
        case .design: NavigationLink(title) { CockpitEditor() }
        case .shortcuts: NavigationLink(title) { ActionEditor() }
        case .paperless:
            NavigationLink(title) { CarPaperlessView(book: book) }
                .disabled(disabled || !book.loaded || book.unsaved).accessibilityIdentifier("paper-settings")
        case .dawarich:
            NavigationLink(title) { CarDawarichView(book: book) }
                .disabled(disabled || !book.loaded || book.unsaved).accessibilityIdentifier("dawarich-settings")
        case .lock: Toggle(title, isOn: $lock)
        case .adapter: NavigationLink(title) { CarSensors(adapter: adapter) }
        case .connection: NavigationLink(title) { CarConnectionView(adapter: adapter) }
        case .sensors: NavigationLink(title) { CarSensorSettings() }
        case .faults: CarFaultButton(title: title)
        case .background: Toggle(title, isOn: $backgroundDrive).disabled(speed.active)
        case .journal: Toggle(title, isOn: $record).disabled(speed.active)
        case .route: Toggle(title, isOn: $history).disabled(speed.active)
        case .voice: Toggle(title, isOn: $voice)
        case .tunnel: Toggle(title, isOn: $assist).accessibilityIdentifier("tunnel-assist")
        case .zoom: Toggle(title, isOn: $automaticZoom).accessibilityIdentifier("map-auto-zoom")
        case .mount:
            NavigationLink(title) { CarMountSettings() }.accessibilityIdentifier("mount-settings")
        case .driveView:
            NavigationLink(title) { CarDriveSettings() }.accessibilityIdentifier("drive-settings")
        case .markers:
            NavigationLink(title) { CarMarkerSettings(book: book, speed: speed, adapter: adapter) }
                .disabled(!book.loaded).accessibilityIdentifier("mark-settings")
        case .center:
            Toggle(title, isOn: $automaticCenter).accessibilityIdentifier("map-auto-center")
            if automaticCenter {
                Picker("Zurück zur Position", selection: $centerDelay) {
                    ForEach(CarMapZoom.delays, id: \.self) { seconds in Text("\(seconds) s").tag(seconds) }
                }.accessibilityIdentifier("map-center-delay")
            }
        case .navigation:
            NavigationLink(title) { RoutePicker(nav: nav, speed: speed, book: book, adapter: adapter) }
        case .information: NavigationLink(title) { CarPermissions() }
        }
    }

    private var garage: some View {
        List {
            Section("Fahrzeug wählen") {
                ForEach([""] + carList.split(separator: ",").map(String.init), id: \.self) { id in
                    let defaults = id.isEmpty ? UserDefaults.standard : UserDefaults(suiteName: "at.mlautner.spurfalke.ios." + id)
                    let label = defaults?.string(forKey: "name") ?? ""
                    Button {
                        selected = id
                    } label: {
                        HStack {
                            Text(label.isEmpty ? "Mein Auto" : label)
                            Spacer()
                            if selected == id { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
            Section("Eigenes Profil und Fahrtenbuch") {
                TextField("Fahrzeugname", text: $newName)
                Button("Fahrzeug hinzufügen") {
                    let id = UUID().uuidString
                    guard let defaults = UserDefaults(suiteName: "at.mlautner.spurfalke.ios." + id) else { return }
                    defaults.set(newName.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "name")
                    carList = carList.isEmpty ? id : carList + "," + id
                    selected = id
                }.disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.navigationTitle("Fahrzeuge")
    }
}

struct SpeedSign: View {
    let limit: Int?
    var body: some View {
        Text(limit.map(String.init) ?? "–").font(.system(size: 17, weight: .heavy, design: .rounded))
            .foregroundStyle(.black).frame(width: 43, height: 43).background(.white, in: Circle())
            .overlay(Circle().strokeBorder(.red, lineWidth: 4))
            .accessibilityLabel(limit.map { "Kartenlimit \($0) km/h" } ?? "Kein eindeutiges Kartenlimit")
    }
}

private struct CarMetrics: View {
    @ObservedObject var speed: Speed
    let values: [Int: Double]
    let costs: CarCosts
    let journal: Journal
    private var tankSettings = TankSettings()
    let accent: Color
    let stacked: Bool

    init(speed: Speed, values: [Int: Double], costs: CarCosts, journal: Journal, accent: Color, stacked: Bool) {
        self.speed = speed
        self.values = values
        self.costs = costs
        self.journal = journal
        self.accent = accent
        self.stacked = stacked
    }
    @AppStorage("metricTop") private var top = Metric.distance
    @AppStorage("metricBottom") private var bottom = Metric.duration
    @AppStorage("reverse") private var reverse = false
    @AppStorage("dual") private var dual = true
    @CarMileage private var odometer: String
    @AppStorage("capacity") private var capacity = ""
    @AppStorage("distance") private var distance = ""
    private func value(_ metric: Metric) -> String {
        let tank = tankSettings.estimate(journal, rate: costs.rate, trip: speed.current, sensor: values[47])
        switch metric {
        case .distance: return speed.current.map { distanceLabel($0.metres) } ?? (speed.detecting ? "Erkannt" : "Bereit")
        case .duration: return durationLabel(speed.current?.seconds ?? 0)
        case .odometer: return quantity(Tank.number(odometer), 1, " km")
        case .range: return tank.range.map { "≈ " + quantity($0, 0, " km") } ?? "–"
        case .coolant: return quantity(values[5], 0, " °C")
        case .voltage: return quantity(values[66], 1, " V")
        case .rpm: return quantity(values[12], 0, " U/min")
        case .fuel: return (tank.source == "Schätzung" ? "≈ " : tank.source == "Startwert" ? "Start " : "") + quantity(tank.percent, 0, " %")
        case .flow: return quantity(values[94], 2, " l/h")
        case .average: return quantity(speed.current.flatMap { $0.measurement?.rate(metres: $0.metres) } ?? costs.rate, 1, " l/100 km")
        case .warmth: return values[5].map { quantity($0, 0, " °C · ") + ($0 < 50 ? "kalt" : $0 < 80 ? "wärmt" : "warm") } ?? "–"
        case .oil: return quantity(values[92], 0, " °C")
        case .boost: return quantity(values[11].flatMap { absolute in values[51].map { (absolute - $0) / 100 } }, 2, " bar")
        }
    }
    private func dial(_ label: String, _ reading: Double?, _ tint: Color) -> some View {
        VStack(spacing: 1) {
            Text(label).font(.caption.bold()).minimumScaleFactor(0.7)
            Text(quantity(reading, 0)).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.63)
            Text("km/h").font(.caption.bold()).foregroundStyle(CarStyle.muted)
        }.lineLimit(1).frame(maxWidth: .infinity).foregroundStyle(tint)
    }
    private func reading(_ metric: Metric, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(metric.rawValue.uppercased()).font(.caption2.bold()).tracking(0.6).foregroundStyle(CarStyle.muted)
            Text(value(metric)).font(.title3.bold()).monospacedDigit().foregroundStyle(color)
        }.lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .leading)
    }
    private var instruments: some View {
        let layout = stacked ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            dial(!dual && values[13] != nil ? "OBD" : speed.status, dual ? speed.value : values[13] ?? speed.value, accent)
            if dual {
                Divider()
                dial("OBD", values[13], CarStyle.green)
            }
        }
    }
    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            if !reverse || stacked { instruments }
            VStack(spacing: 9) { reading(top, accent); reading(bottom, .white) }
                .frame(maxWidth: stacked ? .infinity : 134)
            if reverse && !stacked { instruments }
        }.dynamicTypeSize(...DynamicTypeSize.xLarge).fixedSize(horizontal: false, vertical: true)
    }
}

private struct CockpitEditor: View {
    @AppStorage("accent") private var theme = 0
    @AppStorage("metricTop") private var top = Metric.distance
    @AppStorage("metricBottom") private var bottom = Metric.duration
    @AppStorage("reverse") private var reverse = false
    @AppStorage("dual") private var dual = true
    var body: some View {
        Form {
            Picker("Akzentfarbe", selection: $theme) {
                ForEach(CarStyle.names.indices, id: \.self) { i in Text(CarStyle.names[i]).tag(i) }
            }
            Picker("Anzeige oben", selection: $top) { ForEach(Metric.allCases, id: \.self) { Text($0.rawValue) } }
            Picker("Anzeige unten", selection: $bottom) { ForEach(Metric.allCases, id: \.self) { Text($0.rawValue) } }
            Toggle("Tacho rechts", isOn: $reverse)
            Toggle("GPS und OBD nebeneinander", isOn: $dual)
        }.navigationTitle("Cockpit gestalten")
    }
}

private struct ActionEditor: View {
    @AppStorage("actions") private var order = ""
    @AppStorage("hiddenActions") private var hidden = ""
    var body: some View {
        List {
            ForEach(Shortcut.sorted(order)) { action in
                Toggle(action.rawValue, isOn: Binding(get: {
                    !hidden.split(separator: ",").contains(Substring(action.rawValue))
                }, set: { enabled in
                    var names = Set(hidden.split(separator: ",").map(String.init))
                    if enabled { names.remove(action.rawValue) } else { names.insert(action.rawValue) }
                    hidden = names.sorted().joined(separator: ",")
                }))
            }.onMove { from, to in
                var items = Shortcut.sorted(order)
                items.move(fromOffsets: from, toOffset: to)
                order = items.map(\.rawValue).joined(separator: ",")
            }
        }.environment(\.editMode, .constant(.active)).navigationTitle("Schnellaktionen")
    }
}
