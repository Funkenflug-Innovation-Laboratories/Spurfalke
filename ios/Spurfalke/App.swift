import SwiftUI

enum Edition {
    #if MOTORCYCLE
    static let title = "Motorcycle", symbol = "motorcycle", vehicle = "Mein Motorrad"
    static let color = Color.orange
    #elseif TRUCK
    static let title = "LKW", symbol = "truck.box.fill", vehicle = "Mein Lkw"
    static let color = Color.mint
    #else
    static let title = "CAR", symbol = "car.fill", vehicle = "Mein Auto"
    static let color = Color.cyan
    #endif
}

@main struct SpurfalkeApp: App {
    var body: some Scene {
        WindowGroup {
            #if CAR
            CarRoot().preferredColorScheme(.dark)
                .environment(\.locale, Locale(identifier: "de_AT"))
            #else
            Cockpit().preferredColorScheme(.dark).tint(Edition.color)
                .environment(\.locale, Locale(identifier: "de_AT"))
            #endif
        }
    }
}

#if !CAR
struct Cockpit: View {
    @StateObject private var speed = Speed()
    @StateObject private var book = Logbook()
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("name") private var name = ""
    @AppStorage("odometer") private var odometer = ""
    @AppStorage("capacity") private var capacity = ""
    @AppStorage("rate") private var rate = ""
    @AppStorage("distance") private var distance = ""
    @AppStorage("recordTrips") private var recordTrips = false
    @State private var selection = 0

    private var vehicle: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Edition.vehicle : trimmed
    }
    private var tank: Tank? {
        Tank(capacity: Tank.number(capacity), rate: Tank.number(rate), distance: Tank.number(distance))
    }

    var body: some View {
        TabView(selection: $selection) {
            drive.tabItem { Label("Fahren", systemImage: "speedometer") }.tag(0)
            DriveMap(speed: speed, tab: $selection).tabItem { Label("Karte", systemImage: "map") }.tag(4)
            JournalView(book: book, driving: speed.active)
                .tabItem { Label("Buch", systemImage: "book.closed") }.tag(1)
            Profile(name: $name, odometer: $odometer, capacity: $capacity,
                    rate: $rate, distance: $distance, driving: speed.active)
                .tabItem { Label("Profil", systemImage: "person.crop.circle") }.tag(2)
            #if !MOTORCYCLE
            AdapterView().tabItem { Label("Adapter", systemImage: "antenna.radiowaves.left.and.right") }.tag(3)
            #endif
        }
        .onChange(of: phase) { _, next in
            if next == .background { speed.stop() }
            if next == .active && (book.unsaved || !book.loaded) { book.retry() }
        }
        .alert("Fahrtenbuch", isPresented: Binding(get: { book.warning != nil }, set: {
            if !$0 { book.warning = nil }
        })) {
            Button("Schließen", role: .cancel) {}
        } message: { Text(book.warning ?? "") }
    }

    private var header: some View {
        let title = Text("Spurfalke").font(.largeTitle.bold())
        let edition = Label(Edition.title, systemImage: Edition.symbol)
            .font(.subheadline.bold()).foregroundStyle(Edition.color)
        return ViewThatFits(in: .horizontal) {
            HStack {
                title.fixedSize()
                Spacer()
                edition.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                title.lineLimit(1).minimumScaleFactor(0.7)
                edition
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var drive: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                VStack(spacing: 12) {
                    Group {
                        if textSize >= .accessibility3 { Text(vehicle) }
                        else { Label(vehicle, systemImage: Edition.symbol) }
                    }
                    .font(.headline).lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                    .multilineTextAlignment(.center)
                    SpeedGauge(kmh: speed.value, status: speed.status)
                    if let trip = speed.current {
                        let layout = textSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout())
                        layout {
                            Label(distanceLabel(trip.metres), systemImage: "record.circle")
                                .foregroundStyle(Edition.color)
                            if !textSize.isAccessibilitySize { Spacer() }
                            Text(durationLabel(trip.seconds)).monospacedDigit()
                        }.font(.headline)
                    } else if speed.active && recordTrips {
                        Text(speed.detecting ? "Bewegung erkannt …" : "Fahrterkennung bereit")
                            .foregroundStyle(Edition.color).font(.subheadline)
                    }
                    Button {
                        if speed.active { speed.stop() }
                        else { speed.start(vehicle: vehicle, logbook: recordTrips ? book : nil) }
                    } label: {
                        Label(speed.active ? "GPS stoppen" : "GPS starten",
                              systemImage: speed.active ? "stop.fill" : "location.fill")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }.accessibilityIdentifier("gps-toggle")
                        .buttonStyle(.borderedProminent).tint(speed.active ? Color.orange : Edition.color)
                        .foregroundStyle(.black)
                        .disabled(!speed.active && recordTrips && !book.loaded)
                }
                .padding(18)
                .background(LinearGradient(colors: [Edition.color.opacity(0.13), Color(white: 0.075)],
                                           startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 28))
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: $recordTrips) {
                        Label("Fahrtenbuch", systemImage: "book.closed")
                            .font(.headline)
                    }.accessibilityIdentifier("record-toggle").disabled(speed.active)
                    Text(recordTrips
                        ? "Start nach 10 s ab 8 km/h. Nach 5 min Stillstand, beim GPS-Stopp oder im Hintergrund endet die Fahrt. Gespeichert werden Zeit, Strecke und Fahrzeug."
                        : "Für automatische Fahrten das Fahrtenbuch vor dem GPS-Start einschalten. Die Live-Karte funktioniert auch ohne Fahrtenbuch.")
                        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if !book.loaded || book.unsaved {
                        Button(book.loaded ? "Änderungen erneut speichern" : "Fahrtenbuch erneut laden") { book.retry() }
                    }
                }
                .padding(16).background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 19))
                Button { selection = 2 } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Tankstand", systemImage: "fuelpump.fill").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        if let tank {
                            ProgressView(value: tank.percent, total: 100).tint(Edition.color)
                            Text("Geschätzt \(tank.percent, specifier: "%.0f") % · \(tank.litres, specifier: "%.1f") l")
                        } else {
                            Text("Tankvolumen, Tageszähler und Verbrauch im Profil ergänzen.")
                                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        }
                        if let km = Tank.number(odometer) {
                            LabeledContent("Gesamt", value: km.formatted() + " km")
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain)
                 .padding(16).background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 19))
            }.padding(.horizontal, 18).padding(.vertical, 12)
        }
    }
}

private struct SpeedGauge: View {
    let kmh: Double?
    let status: String
    @Environment(\.dynamicTypeSize) private var textSize

    private func arc(_ fraction: Double) -> some Shape {
        Circle().trim(from: 0, to: 0.73 * fraction)
    }

    private var signal: some View {
        Text(status).font(.footnote).foregroundStyle(Edition.color)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    private var reading: some View {
        Text(kmh.map { String(Int($0.rounded())) } ?? "–")
            .font(.system(size: 78, weight: .semibold, design: .rounded)).monospacedDigit()
    }

    private var unit: some View {
        Text("km/h").font(.headline).foregroundStyle(.secondary)
    }

    var body: some View {
        VStack(spacing: 0) {
            if textSize >= .accessibility3 {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) { reading; unit }.fixedSize()
                    VStack(spacing: 0) { reading; unit }
                }
            } else {
                dial
            }
            if textSize.isAccessibilitySize { signal }
        }
        .accessibilityElement(children: .combine)
    }

    private var dial: some View {
        ZStack {
            arc(1).stroke(.white.opacity(0.12), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(138.6))
            arc(min(1, (kmh ?? 0) / 250))
                .stroke(Edition.color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(138.6))
            VStack(spacing: 0) {
                reading
                unit
                if !textSize.isAccessibilitySize { signal.padding(.top, 16) }
            }
        }
        .frame(width: 224, height: 224)
    }
}

#endif

struct Profile: View {
    @Binding var name: String
    @Binding var odometer: String
    @Binding var capacity: String
    @Binding var rate: String
    @Binding var distance: String
    let driving: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("model") private var model = ""
    #if CAR
    var recognition = false
    @EnvironmentObject private var identity: CarIdentity
    @AppStorage("tankPercent") private var tankPercent = ""
    @AppStorage("tankStart") private var tankStart = 0.0
    #endif
    @State private var vin = ""
    @State private var pending: VehicleModel?
    private static let catalog: [VehicleModel] = {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([VehicleModel].self, from: data)) ?? []
    }()

    #if CAR
    private var models: some View {
        let suggested = vin.isEmpty ? identity.saved?.suggestedModel : VehicleModel.suggestion(for: vin)
        let ordered = Self.catalog.filter { $0.id == suggested } + Self.catalog.filter { $0.id != suggested }
        return Section("Modell finden") {
            SecureField("FIN optional eingeben", text: $vin).textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            if let match = ordered.first(where: { $0.id == suggested }) {
                Text("Vorschlag · \(match.model)").foregroundStyle(.mint)
                    .accessibilityIdentifier("vin-model")
            }
            ForEach(ordered) { item in
                Button {
                    if capacity.isEmpty || Tank.number(capacity) == item.litres {
                        if capacity.isEmpty { capacity = String(Int(item.litres)) }
                        model = item.model
                        vin = ""
                    } else { pending = item }
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("\(item.model) · \(Int(item.litres)) l")
                            Text(item.variant).font(.caption).foregroundStyle(.secondary)
                        }
                        if model == item.model { Spacer(); Image(systemName: "checkmark") }
                    }
                }
            }
            Text("Manuell eingegebene FIN werden nur für den Modellhinweis verwendet. Bitte Motor und Ausstattung prüfen.").font(.footnote)
        }
    }
    #endif

    @ViewBuilder private func numeric(_ title: String, _ text: Binding<String>, key: String, max: Double, positive: Bool = false) -> some View {
        let field = TextField("Offen", text: text).keyboardType(.decimalPad)
            .accessibilityLabel(title).accessibilityIdentifier("profile-" + key)
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                field.textFieldStyle(.roundedBorder)
            }
        } else {
            #if CAR
            HStack(spacing: 8) {
                Text(title.replacingOccurrences(of: "l/100 km", with: "l/\u{2060}100\u{00a0}km"))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                field.multilineTextAlignment(.trailing).frame(width: 100)
            }
            #else
            LabeledContent(title) { field.multilineTextAlignment(.trailing) }
            #endif
        }
        if !text.wrappedValue.isEmpty && !(Tank.number(text.wrappedValue).map({ $0 <= max && (!positive || $0 > 0) }) ?? false) {
            Text("Bitte eine gültige Zahl bis \(max.formatted()) eingeben\(positive ? " (größer als null)" : "").")
                .font(.footnote).foregroundStyle(.orange)
        }
    }

    @ViewBuilder private var profileFields: some View {
        Section("Fahrzeug · \(Edition.title)") {
            TextField(Edition.vehicle, text: $name).disabled(driving)
            if driving { Text("Für einen Namenswechsel zuerst GPS stoppen.").font(.footnote) }
            numeric("Gesamt in km", $odometer, key: "km", max: 99_999_999)
            if !model.isEmpty { Text(model) }
        }
        Section("Seit der Volltankung") {
            numeric("Tankvolumen in l", $capacity, key: "capacity", max: 2000, positive: true)
            #if CAR
            numeric("Manueller Start in %", $tankPercent, key: "percent", max: 100)
                .disabled(driving)
                .onChange(of: tankPercent) { _, _ in tankStart = Date().timeIntervalSince1970 }
            numeric("Tageszähler in km", $distance, key: "distance", max: 20_000)
                .disabled(driving)
                .onChange(of: distance) { _, _ in tankStart = Date().timeIntervalSince1970 }
            numeric("Ersatzverbrauch in l/100 km", $rate, key: "rate", max: 200, positive: true).disabled(true)
            Text("Ohne Prozentangabe startet der Tageszähler bei vollem Tank. Den Ersatzverbrauch änderst du unter Taxometer → Kosten bearbeiten.").font(.footnote)
            #else
            numeric("Tageszähler in km", $distance, key: "distance", max: 20_000)
            numeric("Verbrauch in l/100 km", $rate, key: "rate", max: 200, positive: true)
            Text("Im Tankbuch kannst du einzelne Werte ins Profil übernehmen. Fahrten und Tankungen ändern sie nie automatisch.").font(.footnote)
            #endif
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                #if CAR
                if recognition {
                    CarIdentityPanel()
                    Section("Modell und Tankvolumen") {
                        if !model.isEmpty { Text(model) }
                        numeric("Tankvolumen in l", $capacity, key: "tank", max: 2000, positive: true)
                    }
                    models
                } else {
                    profileFields
                    CarOdometerView()
                    models
                }
                #else
                profileFields
                #endif
            }.scrollDismissesKeyboard(.interactively)
            #if CAR
            .navigationTitle(recognition ? "Fahrzeugerkennung" : "Profil")
            .onAppear { identity.refresh() }
            #else
            .navigationTitle("Profil")
            #endif
            .confirmationDialog("Tankvolumen wählen", isPresented: Binding(get: { pending != nil },
                set: { if !$0 { pending = nil } }), titleVisibility: .visible, presenting: pending) { v in
                if !capacity.isEmpty && Tank.number(capacity) != v.litres {
                    Button("Eigenen Wert behalten") { model = v.model; vin = "" }
                }
                Button("\(Int(v.litres)) l übernehmen") {
                    capacity = String(Int(v.litres))
                    model = v.model
                    vin = ""
                }
                Button("Abbrechen", role: .cancel) {}
            } message: { v in Text(v.model) }
            .onDisappear { vin = "" }
            .onChange(of: phase) { _, next in if next != .active { vin = "" } }
        }
    }
}
