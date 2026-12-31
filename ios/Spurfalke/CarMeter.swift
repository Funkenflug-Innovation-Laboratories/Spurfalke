import SwiftUI
import MapKit
import UniformTypeIdentifiers

func quantity(_ value: Double?, _ decimals: Int = 2, _ unit: String = "") -> String {
    guard let value, value.isFinite else { return "–" }
    return value.formatted(.number.locale(Locale(identifier: "de_AT")).precision(.fractionLength(decimals))) + unit
}

extension CarCosts {
    func display(_ amount: Double?) -> String {
        guard let amount else { return "Kosten noch offen" }
        return (partial ? "Teilbetrag · " : "ca. ") + quantity(amount, 2, " €")
    }
}

struct CostSettings: DynamicProperty {
    @AppStorage("cost-data") private var data = Data()
    @AppStorage("rate") private var fallback = ""
    @CarMileage var odometer: String
    @AppStorage("fuelGrade") var selection = FuelSelection.all

    var input: CostInputs {
        var value = (try? JSONDecoder().decode(CostInputs.self, from: data)) ?? CostInputs()
        value.values[.rate] = fallback
        return value
    }
    func calculate(_ book: Logbook) -> CarCosts {
        CarCosts(input, journal: book.data, odometer: Tank.number(odometer), selection: selection,
                 lambda: book.lambda, prices: book.priceArchive == nil ? nil : book.priceLedger(selection))
    }
    func save(_ value: CostInputs) {
        guard let encoded = try? JSONEncoder().encode(value) else { return }
        data = encoded
        fallback = value.values[.rate] ?? ""
    }
}

struct TankSettings: DynamicProperty {
    @AppStorage("capacity") private var capacity = ""
    @AppStorage("distance") private var distance = ""
    @CarMileage private var odometer: String
    @AppStorage("tankStart") private var tankStart = 0.0
    @AppStorage("tankPercent") private var tankPercent = ""
    func estimate(_ book: Journal, rate: Double?, trip: Trip?, sensor: Double?) -> CarTank {
        let manual = Tank.number(tankPercent), km = Tank.number(distance)
        let anchor = tankStart > 0 && (manual != nil || km != nil) ? Date(timeIntervalSince1970: tankStart) : nil
        return CarTank(book: book, live: trip, capacity: Tank.number(capacity), rate: rate, odometer: Tank.number(odometer),
                       manualPercent: manual, distance: km, manualDate: anchor, sensor: sensor)
    }
}

struct CarTankSummary: View {
    @ObservedObject var book: Logbook
    @EnvironmentObject private var speed: Speed
    @EnvironmentObject private var adapter: CarAdapter
    private var settings = TankSettings()
    private var costs = CostSettings()

    init(book: Logbook) {
        self.book = book
    }

    var body: some View {
        let rate = costs.calculate(book).rate
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let tank = settings.estimate(book.data, rate: rate, trip: speed.current,
                                         sensor: adapter.history.snapshot(at: context.date, live: true)[47])
            VStack(alignment: .leading, spacing: 7) {
                LabeledContent("Tankstand · " + tank.source, value: quantity(tank.percent, 0, " %"))
                if let p = tank.percent { ProgressView(value: p, total: 100).tint(CarStyle.green) }
                if tank.litres != nil || tank.range != nil {
                    Text(quantity(tank.litres, 1, " l") + " · " + quantity(tank.range, 0, " km Reichweite"))
                } else { Text("Tankangaben unter Einstellungen → Profil und Kilometerstand").font(.footnote) }
            }
        }
    }
}

struct CarMeter: View {
    @ObservedObject var book: Logbook
    @ObservedObject var speed: Speed
    @ObservedObject var adapter: CarAdapter
    private var settings = CostSettings()
    @State private var edit = false
    @AppStorage("name") private var name = ""

    init(book: Logbook, speed: Speed, adapter: CarAdapter) {
        self.book = book
        self.speed = speed
        self.adapter = adapter
    }

    var body: some View {
        let c = settings.calculate(book)
        let trip = speed.current ?? book.data.trips.first(where: { $0.metres > 0 })
        List {
            Section(name.isEmpty ? "Mein Auto · Kosten pro km" : name + " · Kosten pro km") {
                VStack(alignment: .leading, spacing: 7) {
                    Text(c.total == nil ? "Kosten einrichten" : quantity(c.total, 3, " €"))
                        .font(.largeTitle.bold()).foregroundStyle(CarStyle.green).accessibilityIdentifier("cost-total")
                    if let total = c.total {
                        Text((c.partial ? "Teilbetrag" : "Schätzung inkl. Wertverlust") + " · " + quantity(total * 100, 2, " € / 100 km"))
                        if total > 0 {
                            GeometryReader { proxy in
                                HStack(spacing: 0) {
                                    ForEach(Array(breakdown(c).enumerated()), id: \.offset) { _, row in
                                        row.2.frame(width: proxy.size.width * ((row.1 ?? 0) / total))
                                    }
                                }
                            }.frame(height: 7).clipShape(Capsule())
                        }
                    } else { Text("Ergänze deine Fahrzeugkosten oder erfasse Tankungen mit Preisen.") }
                }
                Button("Kosten bearbeiten") { edit = true }.accessibilityIdentifier("edit-costs")
            }
            Section("Verbrauch · " + c.source) {
                LabeledContent("Durchschnitt", value: quantity(c.rate, 2, " l/100 km"))
                Text("\(distanceLabel(c.obd.metres)) von \(distanceLabel(c.obd.total)) · \(c.obd.accepted) von \(c.obd.count) Fahrten mit OBD")
                    .font(.subheadline)
                if book.checkingLambda { ProgressView("Prüfe ältere Lambda-Messungen …") }
                if c.obd.recoveredTrips > 0 { LambdaDistance(data: c.obd) }
                if book.lambda.unreadable > 0 {
                    Text("Nicht lesbare Messreihen bei der Lambda-Prüfung · \(book.lambda.unreadable)")
                        .font(.footnote).foregroundStyle(.orange)
                }
                if c.obd.metres > 0 && c.obd.metres < 50000 { Text("Vorläufiger Schnitt unter 50 km").foregroundStyle(.orange) }
                if c.obd.idle > 0 { LabeledContent("Davon im Stand", value: quantity(c.obd.idle, 2, " l")) }
                NavigationLink("Welche Strecken zählen?") { CarCoverage(data: c.obd) }
                    .disabled(book.checkingLambda)
                NavigationLink("Verbrauch vergleichen") {
                    ConsumptionComparison(data: c.obd, bookRate: c.stats.rate, manualRate: settings.input[.rate])
                }.disabled(book.checkingLambda)
            }
            Section("Fahrtkosten") {
                if let trip {
                    LabeledContent(speed.current == nil ? "Letzte Fahrt" : "Aktuell", value: distanceLabel(trip.metres))
                    Text(c.display(c.amount(trip))).font(.title2.bold())
                    if let rate = c.obd.measurement(for: trip)?.rate(metres: trip.metres) {
                        LabeledContent("OBD dieser Fahrt", value: quantity(rate, 2, " l/100 km"))
                    }
                    if speed.current != nil, trip.measurement != nil, let samples = trip.samples {
                        NavigationLink("OBD-Auswertung der laufenden Fahrt") {
                            CarSensorReportView(samples: samples, ongoing: true)
                        }
                    }
                } else { Text("Noch keine Fahrt") }
                if adapter.connected {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let live = adapter.history.snapshot(at: context.date, live: true)
                        LabeledContent("Live · Direkt", value: quantity(live[0x5E], 2, " l/h"))
                    }
                }
            }
            Section("Aufteilung pro Kilometer") {
                ForEach(Array(breakdown(c).enumerated()), id: \.offset) { _, row in
                    LabeledContent {
                        Text(quantity(row.1, 4, " €")).monospacedDigit()
                    } label: { Label { Text(row.0) } icon: { Circle().fill(row.2).frame(width: 9) } }
                }
                LabeledContent("Laufende Kosten", value: quantity(c.running, 4, " €"))
                if let km = c.annualKm {
                    Text(quantity(km, 0, " km/Jahr") + (c.estimatedKm ? " · aus Fahrten hochgerechnet" : " · eigene Angabe"))
                }
                if c.partial { Text("Positionen mit – fehlen in der Summe.").font(.footnote) }
            }
            Section("Berechnungsgrundlage") {
                LabeledContent(c.stats.all.perLitre == nil ? "Ersatzpreis" : settings.selection.rawValue,
                               value: quantity(c.price, 3, " €/l"))
                NavigationLink("Spritpreise") { PriceList(book: book) }
                Text("Für alle Fahrten gelten die heutigen Kosten. Gut erfasste Fahrten nutzen den eigenen OBD-Wert. Sonst gilt der OBD-Schnitt, dann das Tankbuch und zuletzt die manuelle Angabe.").font(.footnote)
            }
        }
        .navigationTitle("Taxometer")
        .sheet(isPresented: $edit) {
            CostEditor(draft: settings.input, estimate: CarCosts.projection(book.data.trips, now: Date()))
        }
    }

    private func breakdown(_ c: CarCosts) -> [(String, Double?, Color)] {
        [("Kraftstoff", c.fuel, CarStyle.blue), ("Ölwechsel", c.oil, .yellow), ("Sonstiger Service", c.service, .orange),
         ("Weitere Wartung", c.repairs, .pink), ("Fixkosten", c.fixed, CarStyle.violet), ("Wertverlust", c.loss, CarStyle.green)]
    }
}

private struct CostEditor: View {
    @State private var draft: CostInputs
    let estimate: Double?
    @Environment(\.dismiss) private var dismiss
    private var settings = CostSettings()

    init(draft: CostInputs, estimate: Double?) {
        _draft = State(initialValue: draft)
        self.estimate = estimate
    }

    private func fields(_ keys: [CostField]) -> some View {
        ForEach(keys, id: \.self) { key in
            VStack(alignment: .leading) {
                Text(key.rawValue).font(.subheadline).foregroundStyle(.secondary)
                TextField(key == .annualKm ? "Automatisch" : "Offen", text: Binding(
                    get: { draft.values[key] ?? "" }, set: { draft.values[key] = $0 }))
                    .keyboardType(.decimalPad).accessibilityLabel(key.rawValue).accessibilityIdentifier("cost-" + key.rawValue)
            }
        }
    }
    var body: some View {
        let issue = draft.issue(odometer: Tank.number(settings.odometer))
        NavigationStack {
            Form {
                Section("Kauf und heutiger Wert") {
                    LabeledContent("Aktueller Stand", value: quantity(Tank.number(settings.odometer), 1, " km"))
                    fields([.price, .start, .value])
                }
                Section("Ölwechsel und Wartung") {
                    fields([.oil, .oilKm, .service, .serviceKm, .repairs])
                    Text("Ölwechsel nur einmal einrechnen.").font(.footnote)
                }
                Section("Fixkosten pro Jahr") {
                    fields([.fixed, .annualKm])
                    if let euros = draft[.fixed], let km = draft[.annualKm] ?? estimate {
                        Text(quantity(100 * euros / km, 2, " Cent/km")).foregroundStyle(CarStyle.violet)
                    }
                    Text("Versicherung, Steuer und Vignette zusammen. Ohne eigene Jahreskilometer werden ab 30 Tagen die letzten 365 Tage hochgerechnet.").font(.footnote)
                }
                Section("Kraftstoff") { fields([.rate, .litrePrice]) }
                if let issue { Text(issue).foregroundStyle(.orange) }
            }
            .navigationTitle("Kosten bearbeiten").navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") { settings.save(draft); dismiss() }.disabled(issue != nil)
                }
            }
        }
    }
}

struct PriceList: View {
    @ObservedObject var book: Logbook
    @AppStorage("fuelGrade") private var selection = FuelSelection.all
    var body: some View {
        let ledger = book.priceLedger(selection)
        let s = ledger.stats
        List {
            Picker("Fahrzeugsorte", selection: $selection) {
                ForEach(FuelSelection.allCases, id: \.self) { item in
                    Text(item == .all ? "Nur gebuchte Tankvorgänge" : item.rawValue).tag(item)
                }
            }
            CarArchiveLinks(book: book)
            Section("Nach Litern gewichtet") {
                CarPriceRow("Alle Belege", s.all)
                CarPriceRow("30 Tage", s.month)
                CarPriceRow("365 Tage", s.year)
                if ledger.added > 0 {
                    Text("\(ledger.added) weitere Belege aus dem Preisarchiv. Sie ändern nur den Durchschnittspreis und davon abhängige Kostenschätzungen.")
                        .font(.footnote)
                }
                Text("Eigene Tankungen ohne Sorte zählen mit. Es zählen nur positive Preise.").font(.footnote)
            }
            Section("Nach Sorte") {
                ForEach(FuelGrade.allCases, id: \.self) { grade in
                    CarPriceRow(grade.rawValue, ledger.breakdown[CarPriceKind(grade)] ?? FuelStats.Price())
                }
                ForEach([CarPriceKind.diesel, .petrol], id: \.self) { kind in
                    if let price = ledger.breakdown[kind] { CarPriceRow(kind.rawValue, price) }
                }
            }
            Section {
                NavigationLink { CarHeatingHistory(book: book) } label: {
                    CarPriceRow("Heizöl", ledger.heating.all)
                }.accessibilityIdentifier("heating-history")
            } footer: {
                Text("Heizöl wird getrennt ausgewertet und ändert weder Tankstand noch Fahrtkosten.")
            }
        }.navigationTitle("Spritpreise")
    }
}

struct CarPriceRow: View {
    private let title: String
    private let stats: FuelStats.Price
    init(_ title: String, _ stats: FuelStats.Price) {
        self.title = title
        self.stats = stats
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            LabeledContent(title, value: quantity(stats.perLitre, 3, " €/l"))
            if stats.count > 0 {
                let count = stats.count == 1 ? "1 Beleg" : "\(stats.count) Belege"
                Text("\(count) · \(quantity(stats.litres, 2, " l")) · \(quantity(stats.amount, 2, " €"))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

private struct CarCoverage: View {
    let data: FuelAnalysis
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(distanceLabel(data.metres)) von \(distanceLabel(data.total))")
                        .font(.title3.bold()).monospacedDigit()
                    if data.total > 0 {
                        ProgressView(value: min(1, data.metres / data.total)).tint(CarStyle.green)
                    }
                    Text("\(data.accepted) von \(data.count) Fahrten im Durchschnitt")
                        .accessibilityIdentifier("coverage-trips")
                }
                Text("Eine Fahrt zählt ab 250 m Messstrecke mit mindestens 80 % Abdeckung nach Fahrzeit und Strecke. Lücken über fünf Sekunden bleiben offen.")
                if data.recoveredTrips > 0 {
                    LambdaDistance(data: data)
                    Text("Der Messbereich der Lambdasonde wurde bis 32 nachgerechnet. Die Originaldaten bleiben erhalten.")
                        .font(.footnote)
                }
            } header: { Text("Gewertet") }
            if !data.excluded.isEmpty || data.gapMetres > 5 {
                Section("Nicht gewertet") {
                    ForEach(data.excluded.keys.sorted(), id: \.self) { reason in
                        let count = data.excludedTrips[reason] ?? 0
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reason)
                            Text((count == 1 ? "1 Fahrt" : "\(count) Fahrten") + " · " + distanceLabel(data.excluded[reason] ?? 0))
                                .font(.subheadline).foregroundStyle(CarStyle.amber)
                        }
                    }
                    if data.gapMetres > 5 {
                        LabeledContent("Lücken in gewerteten Fahrten", value: distanceLabel(data.gapMetres))
                    }
                }
            }
            Text("Der Durchschnitt gewichtet die Fahrten nach der gemessenen Strecke. Für Fahrten ohne eigenen Verbrauch gilt bei der Kostenberechnung der aktuelle Durchschnitt.")
                .font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("OBD-Abdeckung").navigationBarTitleDisplayMode(.inline)
    }
}

private struct LambdaDistance: View {
    let data: FuelAnalysis
    var body: some View {
        let trips = data.recoveredTrips == 1 ? "einer älteren Fahrt" : "\(data.recoveredTrips) älteren Fahrten"
        Text("\(distanceLabel(data.recoveredMetres)) aus \(trips) mit nachgerechneter Lambdasonde 1.")
            .font(.footnote).foregroundStyle(CarStyle.blue)
            .accessibilityIdentifier("lambda-distance")
    }
}

struct ConsumptionComparison: View {
    let data: FuelAnalysis
    var bookRate: Double?
    var manualRate: Double?
    var body: some View {
        List {
            if data.recoveredTrips > 0 { LambdaDistance(data: data) }
            ForEach(FuelMeasurement.sources.indices, id: \.self) { i in
                let s = data.sources[i]
                Section(FuelMeasurement.sources[i]) {
                    if s.points > 0 {
                        Text(quantity(s.rate, 2, " l/100 km")).font(.title2.bold())
                        Text("\(quantity(s.litres, 2, " l")) · \(distanceLabel(s.metres)) · \(s.points) Messpunkte")
                    } else { Text("Keine Messwerte").foregroundStyle(.secondary) }
                }
            }
            Section("Auf derselben Strecke") {
                ForEach(FuelMeasurement.pairs.indices, id: \.self) { i in
                    let d = data.differences[i]
                    if let rate = d.rate {
                        let pair = FuelMeasurement.pairs[i]
                        Text("\(FuelMeasurement.sources[pair.1]) gegenüber \(FuelMeasurement.sources[pair.0])\n\(quantity(rate, 2, " l/100 km")) auf \(distanceLabel(d.metres))")
                    }
                }
                Text("Für einen Vergleich müssen beide Quellen gleichzeitig mindestens 250 m abdecken.").font(.footnote)
            }
            Section("Weitere Quellen") {
                LabeledContent("Volltankungen", value: quantity(bookRate, 2, " l/100 km"))
                LabeledContent("Deine Angabe", value: quantity(manualRate, 2, " l/100 km"))
            }
        }.navigationTitle("Verbrauch vergleichen").navigationBarTitleDisplayMode(.inline)
    }
}

private struct SensorCSV: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    let samples: [CarSample]
    let recoverLambda: Bool
    init(_ samples: [CarSample], recoverLambda: Bool) {
        self.samples = samples
        self.recoverLambda = recoverLambda
    }
    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: CarSample.csv(samples, recoverLambda: recoverLambda))
    }
}

struct StoredCarTrip: View {
    let trip: Trip
    @ObservedObject var book: Logbook
    let split: (CarPlayback.Cut) async throws -> Void
    @State private var detailed: Trip?
    @State private var failed = false
    var body: some View {
        if trip.sampleArchive != nil {
            if let detailed { CarTripDetails(trip: detailed, book: book, split: split) }
            else if failed { Text("Messpunkte konnten nicht geladen werden.").foregroundStyle(.orange) }
            else {
                ProgressView("Lade Messpunkte …").task(id: trip.id) {
                    do {
                        let source = trip, storage = book.store
                        let samples = try await Task.detached(priority: .userInitiated) {
                            try storage.samples(for: source)
                        }.value
                        var result = source
                        result.samples = samples
                        detailed = result
                    } catch { failed = true }
                }
            }
        } else { CarTripDetails(trip: trip, book: book, split: split) }
    }
}

struct CarTripDetails: View {
    let trip: Trip
    @ObservedObject var book: Logbook
    let split: (CarPlayback.Cut) async throws -> Void
    @State private var export = false
    @State private var failed = false
    @State private var showMap = false
    private var segments: [[CLLocationCoordinate2D]] {
        CarSample.routeSegments(trip.samples ?? []).map { leg in
            leg.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        }
    }
    var body: some View {
        if let samples = trip.samples, !samples.isEmpty {
            Section("Gefahrene Strecke") {
                NavigationLink {
                    CarReplayView(trip: trip, split: split)
                } label: {
                    Label("Fahrtwiedergabe", systemImage: "play.circle")
                }.accessibilityIdentifier("replay-open")
                if samples.contains(where: { $0.fix != nil }) {
                    if showMap {
                        let lines = segments
                        Map {
                            ForEach(lines.indices, id: \.self) { i in
                                MapPolyline(coordinates: lines[i]).stroke(CarStyle.violet, lineWidth: 5)
                            }
                        }.frame(height: 290)
                    } else {
                        Button("In Apple Karten anzeigen") { showMap = true }
                    }
                }
            }
            if let data = book.lambda.measurement(for: trip) {
                let correction = book.lambda.correction(for: trip)
                Section("OBD-Auswertung und CSV") {
                    Text("\(data.withOBD) von \(data.points) GPS-Punkten mit OBD")
                    Text(data.reason(metres: trip.metres))
                    if book.checkingLambda {
                        ProgressView("Prüfe ältere Lambda-Messungen …")
                    } else if let correction {
                        Text(correction.fuel == nil
                             ? "Lambdasonde 1 wurde für die Auswertung nachgerechnet. Die Strecke ist unvollständig, daher bleibt der gespeicherte Verbrauch erhalten."
                             : "Lambdasonde 1 wurde mit dem Messbereich bis 32 nachgerechnet. Die CSV enthält beide Werte.")
                            .font(.footnote).foregroundStyle(CarStyle.blue)
                            .accessibilityIdentifier("lambda-trip")
                    }
                    NavigationLink("Verbrauch vergleichen") {
                        ConsumptionComparison(data: FuelAnalysis(trips: [trip], lambda: book.lambda))
                    }.disabled(book.checkingLambda)
                    NavigationLink("OBD-Auswertung") {
                        CarSensorReportView(samples: samples, ongoing: false, recoverLambda: correction != nil)
                    }.accessibilityIdentifier("sensor-report").disabled(book.checkingLambda)
                    Button("OBD-CSV speichern") { export = true }.disabled(data.withOBD == 0 || book.checkingLambda)
                        .accessibilityIdentifier("sensor-csv")
                    Text("Unverschlüsselte Zeit-, Tempo- und Sensorwerte ohne GPS-Koordinaten.").font(.footnote)
                }.fileExporter(isPresented: $export, document: SensorCSV(samples, recoverLambda: correction != nil),
                               contentType: .commaSeparatedText,
                               defaultFilename: "Spurfalke-OBD.csv") { result in
                    if case .failure = result { failed = true }
                }.alert("Export fehlgeschlagen", isPresented: $failed) { Button("OK") {} }
            }
        }
    }
}

private struct CarSensorReportView: View {
    let samples: [CarSample]
    let ongoing: Bool
    var recoverLambda = false
    @State private var summary: CarSensorReport?

    var body: some View {
        List {
            if let summary {
                Section {
                    if ongoing {
                        Text("Die Fahrt läuft. Der Zwischenstand zeigt die Werte beim Öffnen. Die CSV kannst du nach Fahrtende speichern.")
                    }
                    if recoverLambda {
                        Text("Lambdasonde 1 · Messbereich bis 32 nachgerechnet. Die CSV enthält Original und Korrektur.")
                            .font(.footnote).foregroundStyle(CarStyle.blue)
                            .accessibilityIdentifier("lambda-report")
                    }
                    Text("\(summary.stats.count) Messgrößen · \(summary.withData) von \(summary.points) Punkten mit OBD-Daten")
                        .font(.headline).accessibilityIdentifier("sensor-coverage")
                    if summary.moving > 0 {
                        Text("Ab 3 km/h laut GPS · \(summary.movingWithData) von \(summary.moving) Punkten mit OBD-Daten")
                    }
                } footer: {
                    Text("Mittelwert je Messpunkt. Lücken zählen nicht als null.")
                }
                if summary.stats.isEmpty {
                    Text("Keine OBD-Werte für diese Fahrt. Prüfe den Adapter und die Sensoraufzeichnung in den Einstellungen.")
                        .accessibilityIdentifier("sensor-empty")
                }
                ForEach(summary.stats.keys.sorted(), id: \.self) { pid in
                    if let stat = summary.stats[pid] {
                        let signal = OBDCodec.signals[pid]
                        let digits = max(1, signal?.digits ?? 1)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(signal?.name ?? OBDCodec.label(pid)).font(.headline)
                            Text("Ø " + quantity(stat.mean, digits, " " + (signal?.unit ?? "")))
                                .font(.title3.bold()).foregroundStyle(.tint)
                            Text("Min " + quantity(stat.minimum, digits) + " · Max " + quantity(stat.maximum, digits))
                            Text(stat.count == 1 ? "1 Messpunkt" : "\(stat.count) Messpunkte")
                                .font(.footnote).foregroundStyle(.secondary)
                        }.monospacedDigit().accessibilityElement(children: .combine)
                    }
                }
            } else {
                ProgressView("Werte Messpunkte aus …")
            }
        }
        .navigationTitle("OBD-Auswertung").navigationBarTitleDisplayMode(.inline)
        .task(id: recoverLambda) {
            let snapshot = samples, corrected = recoverLambda
            let report = await Task.detached(priority: .userInitiated) {
                CarSensorReport(snapshot, recoverLambda: corrected)
            }.value
            if !Task.isCancelled { summary = report }
        }
    }
}
