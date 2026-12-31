import SwiftUI
import UniformTypeIdentifiers

struct JournalView: View {
    @ObservedObject var book: Logbook
    let driving: Bool
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var fuel = false
    @State private var addFill = false
    @State private var profile = false
    @State private var edit: Trip?
    @State private var undoFill = false
    @State private var pendingDeletion: Trip?
    @State private var export = false
    #if CAR
    private var settings = CostSettings()
    @State private var month = Date()
    init(book: Logbook, driving: Bool, fuel: Bool = false) {
        self.book = book
        self.driving = driving
        _fuel = State(initialValue: fuel)
    }
    #endif

    var body: some View {
        NavigationStack {
            List {
                Picker("Ansicht", selection: $fuel) {
                    Text("Fahrten").tag(false)
                    Text("Tankbuch").tag(true)
                }.pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                if !book.loaded || book.unsaved {
                    Button(book.loaded ? "Erneut speichern" : "Erneut laden") { book.retry() }
                }
                if fuel { fuelRows } else { trips }
            }
            #if CAR
            .navigationTitle(fuel ? "Tanken" : "Fahrten")
            #else
            .navigationTitle("Fahrtenbuch")
            #endif
            .toolbar {
                if book.loaded && !(fuel ? book.data.fills.isEmpty : book.data.trips.isEmpty) {
                    Button { export = true } label: { Label("CSV exportieren", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("export-csv")
                }
                if fuel {
                    Button { addFill = true } label: { Label("Tankung eintragen", systemImage: "plus") }
                        .accessibilityIdentifier("new-fill")
                        .disabled(!book.loaded)
                }
            }
            .sheet(isPresented: $addFill) { FillSheet(book: book) }
            .sheet(isPresented: $profile) {
                if let latest = book.data.fills.first {
                    FuelProfileSheet(latest: latest, period: book.data.lastFuelPeriod)
                }
            }
            .sheet(isPresented: $export) { ExportSheet(journal: book.data, fuel: fuel) }
            .sheet(item: $edit) { trip in TripSheet(book: book, trip: trip) }
            .confirmationDialog("Die letzte Tankung entfernen?", isPresented: $undoFill, titleVisibility: .visible) {
                Button("Tankung löschen", role: .destructive) { book.save { $0.undoLastFill() } }
                Button("Abbrechen", role: .cancel) {}
            }
            .alert("Fahrt löschen?", isPresented: Binding(get: { pendingDeletion != nil },
                   set: { if !$0 { pendingDeletion = nil } }), presenting: pendingDeletion) { trip in
                Button("Löschen", role: .destructive) {
                    book.save {
                        #if CAR
                        $0.reassignReceipts(from: trip.id, to: nil)
                        #endif
                        $0.trips.removeAll { $0.id == trip.id }
                    }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: { trip in
                Text("Die Fahrt vom \(trip.start.formatted()) wird dauerhaft entfernt.")
            }
        }
    }

    private var rowLayout: AnyLayout {
        textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                     : AnyLayout(HStackLayout())
    }

    @ViewBuilder private var trips: some View {
        #if CAR
        let costs = settings.calculate(book)
        let range = Calendar.current.dateInterval(of: .month, for: month)!
        let visible = book.data.trips.filter { $0.start >= range.start && $0.start < range.end }
        let payments = book.data.fills.filter { $0.date >= range.start && $0.date < range.end }.compactMap(\.cost)
        let links = Dictionary(grouping: book.data.fills.compactMap(\.assignedTrip), by: { $0 })
        Section {
            HStack {
                Button { month = Calendar.current.date(byAdding: .month, value: -1, to: range.start)! } label: {
                    Label("Vormonat", systemImage: "chevron.left").labelStyle(.iconOnly).frame(width: 42, height: 40)
                }
                Spacer()
                Text(month, format: .dateTime.month(.wide).year()).font(.headline)
                Spacer()
                Button { month = range.end } label: {
                    Label("Folgemonat", systemImage: "chevron.right").labelStyle(.iconOnly).frame(width: 42, height: 40)
                }.disabled(range.end > Date())
            }.buttonStyle(.borderless)
            LabeledContent(visible.count == 1 ? "1 Fahrt" : "\(visible.count) Fahrten",
                           value: distanceLabel(visible.reduce(0) { $0 + $1.metres }))
            LabeledContent("Fahrtkosten", value: costs.display(costs.total == nil ? nil : visible.compactMap(costs.amount).reduce(0, +)))
            LabeledContent("Tankrechnungen", value: quantity(payments.isEmpty ? nil : payments.reduce(0, +), 2, " €"))
            CarJournalSummary(book: book, month: month)
        }
        #else
        let visible = book.data.trips
        #endif
        if book.data.trips.isEmpty {
            ContentUnavailableView("Noch keine Fahrt", systemImage: "road.lanes",
                description: Text("Schalte unter „Fahren“ das Fahrtenbuch ein und starte GPS. Lass die App im Vordergrund."))
                .listRowBackground(Color.clear)
        } else {
            Section("Abgeschlossene Fahrten") {
                ForEach(visible) { trip in
                    Button { edit = trip } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            rowLayout {
                                Text(trip.start, format: .dateTime.day().month().year().hour().minute())
                                if !textSize.isAccessibilitySize { Spacer() }
                                Text(distanceLabel(trip.metres)).bold().foregroundStyle(Color.accentColor)
                            }.font(.headline)
                            Text("\(trip.vehicle) · \(trip.purposeTitle) · \(durationLabel(trip.seconds))")
                                .font(.subheadline).foregroundStyle(.secondary)
                            if trip.interrupted == true {
                                Label("Unterbrochen", systemImage: "exclamationmark.triangle")
                                    .font(.footnote.bold()).foregroundStyle(.orange)
                            }
                            if !trip.note.isEmpty { Text(trip.note).lineLimit(2) }
                            #if CAR
                            Text(costs.display(costs.amount(trip))).font(.footnote.bold()).foregroundStyle(CarStyle.green)
                            if let receipts = links[trip.id] {
                                Label("Tankbelege · \(receipts.count)", systemImage: "fuelpump.fill")
                                    .font(.footnote).foregroundStyle(CarStyle.green).accessibilityIdentifier("linked-fills")
                            }
                            #endif
                        }.padding(.vertical, 4)
                    }.buttonStyle(.plain).accessibilityIdentifier("trip-row")
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Löschen", role: .destructive) { pendingDeletion = trip }
                    }
                }
            }
        }
    }

    @ViewBuilder private var fuelRows: some View {
        #if CAR
        CarTankSummary(book: book)
        NavigationLink("Spritpreise nach Sorte") { PriceList(book: book) }
        NavigationLink("Paperless-Belege öffnen") { CarPaperlessView(book: book) }
            .disabled(!book.loaded || book.unsaved).accessibilityIdentifier("paper-open")
        if book.data.heating?.isEmpty == false {
            NavigationLink("Heizölbelege") { CarHeatingHistory(book: book) }
                .accessibilityIdentifier("heating-open")
        }
        #endif
        if book.data.fills.isEmpty {
            ContentUnavailableView("Noch keine Tankung", systemImage: "fuelpump",
                description: Text("Über das Plus kannst du eine Teil- oder Volltankung eintragen."))
                .listRowBackground(Color.clear)
        } else {
            let period = book.data.lastFuelPeriod
            Section {
                if let period {
                    LabeledContent("Verbrauch", value: period.consumption.formatted(.number.precision(.fractionLength(1))) + " l/100 km")
                        .accessibilityIdentifier("consumption")
                    LabeledContent("Strecke", value: period.kilometres.formatted() + " km")
                    LabeledContent("Getankt", value: period.litres.formatted(.number.precision(.fractionLength(1...2))) + " l")
                    if let cost = period.costPer100 {
                        LabeledContent("Kosten je 100 km", value: cost.formatted(.currency(code: "EUR")))
                            .accessibilityIdentifier("fuel-cost")
                    }
                } else {
                    Text("Für den Verbrauch brauchst du zwei Volltankungen mit steigendem Kilometerstand.")
                        .foregroundStyle(.secondary)
                }
                Button("Profil aktualisieren") { profile = true }
                    .accessibilityIdentifier("fuel-profile")
                    .disabled(driving || !book.loaded || book.unsaved)
            } header: {
                Text("Letzte Auswertung")
            } footer: {
                if let period {
                    Text("Von \(period.start.odometer.formatted()) bis \(period.end.odometer.formatted()) km. Gezählt werden alle Tankungen nach der ersten bis einschließlich der zweiten Volltankung.")
                    if period.cost == nil { Text("Für die Kosten fehlen Preisangaben.") }
                }
                if driving { Text("Vor der Profiländerung GPS stoppen.") }
                if book.unsaved { Text("Vor der Profiländerung das Tankbuch speichern.") }
            }
            Section("Tankungen") {
                ForEach(book.data.fills) { fill in
                    VStack(alignment: .leading, spacing: 5) {
                        rowLayout {
                            Text(fill.date, style: .date)
                            if !textSize.isAccessibilitySize { Spacer() }
                            Text(fill.litres.formatted(.number.precision(.fractionLength(1...2))) + " l")
                                .bold().foregroundStyle(Color.accentColor)
                        }
                        #if CAR
                        Text((fill.full ? "Vollgetankt" : "Teilbetankung") + " · " + (fill.measuredKM.map { $0.formatted() + " km" } ?? "ohne Kilometerstand"))
                            .foregroundStyle(.secondary)
                        #else
                        Text((fill.full ? "Vollgetankt" : "Teilbetankung") + " · " + fill.odometer.formatted() + " km")
                            .foregroundStyle(.secondary)
                        #endif
                        if let cost = fill.cost { Text(cost, format: .currency(code: "EUR")) }
                        #if CAR
                        if let grade = fill.grade {
                            Text(grade.rawValue + " · " + quantity(fill.cost.map { $0 / fill.litres }, 3, " €/l"))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        if let source = fill.source {
                            Text("Paperless-Beleg Nr. \(String(source.document))").font(.footnote).foregroundStyle(.secondary)
                        }
                        #endif
                    }
                }
                Button("Letzte Tankung entfernen", role: .destructive) { undoFill = true }
            }
        }
    }
}

private struct FuelProfileSheet: View {
    let latest: Fill
    let period: FuelPeriod?
    @Environment(\.dismiss) private var dismiss
    #if CAR
    @CarMileage private var odometer: String
    #else
    @AppStorage("odometer") private var odometer = ""
    #endif
    @AppStorage("rate") private var rate = ""
    @AppStorage("distance") private var distance = ""
    #if CAR
    @AppStorage("tankStart") private var tankStart = 0.0
    @AppStorage("tankPercent") private var tankPercent = ""
    #endif
    @State private var updateKM = false
    @State private var updateRate = false
    @State private var reset = false

    private func choice(_ name: String, old: String, new: String, unit: String,
                        enabled: Binding<Bool>) -> some View {
        Toggle(isOn: enabled) {
            VStack(alignment: .leading, spacing: 5) {
                Text(name).font(.headline)
                Text(old.isEmpty ? "Bisher offen" : "Bisher \(old) \(unit)").foregroundStyle(.secondary)
                Text("Neu \(new) \(unit)").foregroundStyle(Edition.color)
            }
        }
    }

    var body: some View {
        let changes = FuelProfileProposal(latest: latest, period: period,
                                          odometer: odometer, rate: rate, distance: distance)
        let selected = (updateKM && changes.odometer != nil) || (updateRate && changes.rate != nil)
                       || (reset && changes.canReset)
        return NavigationStack {
            Form {
                Section {
                    if let km = changes.odometer {
                        choice("Kilometerstand", old: odometer, new: km, unit: "km", enabled: $updateKM)
                            .accessibilityIdentifier("apply-km")
                    }
                    if changes.canReset {
                        choice("Tageszähler", old: distance, new: "0", unit: "km", enabled: $reset)
                            .accessibilityIdentifier("apply-reset")
                    }
                    if changes.odometer == nil && !changes.canReset {
                        Text("Die letzte Tankung liefert keinen neuen Zählerstand.").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Letzte Tankung · \(latest.date.formatted(date: .numeric, time: .omitted))")
                } footer: {
                    if !latest.full { Text("Nach einer Teilbetankung bleibt der Tageszähler unverändert.") }
                    else if changes.canReset { Text("Nur auf null setzen, wenn du seit der Volltankung noch nicht gefahren bist.") }
                }
                if let value = changes.rate, let period {
                    Section {
                        choice("Verbrauch", old: rate, new: value, unit: "l/100 km", enabled: $updateRate)
                            .accessibilityIdentifier("apply-rate")
                    } footer: {
                        Text("Berechnet für die letzten \(period.kilometres.formatted()) km zwischen zwei Volltankungen.")
                    }
                } else if let period, period.consumption > 200 || period.consumption < 0.005 {
                    Text("Verbrauch außerhalb des Profilbereichs. Bitte die Tankungen prüfen.")
                        .foregroundStyle(.orange)
                }
                Section {
                    Button("Auswahl übernehmen") {
                        if updateKM, let value = changes.odometer { odometer = value }
                        if updateRate, let value = changes.rate { rate = value }
                        if reset && changes.canReset {
                            distance = "0"
                            #if CAR
                            tankPercent = "100"
                            tankStart = Date().timeIntervalSince1970
                            #endif
                        }
                        dismiss()
                    }.disabled(!selected).accessibilityIdentifier("apply-profile")
                } footer: {
                    Text("Nur ausgewählte Werte werden ersetzt. Das Löschen einer Tankung macht Profiländerungen nicht rückgängig.")
                }
            }
            .navigationTitle("Profil aktualisieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }.accessibilityIdentifier("cancel-profile")
                }
            }
        }
    }
}

private struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    let rows: JournalCSV

    init(rows: JournalCSV) { self.rows = rows }
    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: rows.encoded())
    }
}

private struct ExportSheet: View {
    let journal: Journal
    let fuel: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var businessOnly = false
    @State private var notes = false
    @State private var chooseDestination = false
    @State private var failed = false

    var body: some View {
        let rows: JournalCSV = fuel ? .fills(journal.fills) : journal.exportTrips(businessOnly: businessOnly, notes: notes)
        let title = fuel ? "Tankbuch" : "Fahrtenbuch"
        return NavigationStack {
            Form {
                Section(title) {
                    if !fuel {
                        Toggle("Nur dienstliche Fahrten", isOn: $businessOnly)
                            .accessibilityIdentifier("export-business")
                        Toggle("Notizen einschließen", isOn: $notes)
                            .accessibilityIdentifier("export-notes")
                    }
                    LabeledContent("Einträge", value: String(rows.count))
                    if rows.count == 0 { Text("Keine dienstlichen Fahrten vorhanden.").foregroundStyle(.secondary) }
                }
                Section {
                    Label(fuel ? "Datum, Kilometerstand, Menge, Preis und Tankart" :
                        "Beginn, Ende, Dauer, Strecke, Fahrzeug, Zweck und Status" + (notes ? " sowie Notizen" : ""),
                        systemImage: "doc.text")
                    Text("Zeitangaben in UTC, Dezimalkomma und Semikolon als Trennzeichen. Die CSV-Datei ist unverschlüsselt.")
                        .foregroundStyle(.secondary).font(.footnote)
                }
                Button("Speicherort wählen") { chooseDestination = true }
                    .accessibilityIdentifier("save-csv").disabled(rows.count == 0)
            }
            .navigationTitle("CSV exportieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }.accessibilityIdentifier("cancel-csv")
                }
            }
            .fileExporter(isPresented: $chooseDestination, document: CSVDocument(rows: rows),
                          contentType: .commaSeparatedText,
                          defaultFilename: "Spurfalke-\(Edition.title)-\(title).csv") { result in
                switch result {
                case .success: dismiss()
                case let .failure(error):
                    if (error as? CocoaError)?.code != .userCancelled { failed = true }
                }
            }
            .alert("CSV konnte nicht gespeichert werden", isPresented: $failed) {
                Button("Schließen", role: .cancel) {}
            } message: { Text("Bitte einen anderen Speicherort wählen oder freien Speicher prüfen.") }
        }
    }
}

private struct TripSheet: View {
    @ObservedObject var book: Logbook
    @State var trip: Trip
    @Environment(\.dismiss) private var dismiss
    #if CAR
    @State private var pair: CarTripJoin?
    @State private var receiptDraft: Set<UUID>?
    private var receiptSelection: Binding<Set<UUID>> {
        Binding(get: { receiptDraft ?? Set(book.data.fills.filter { $0.assignedTrip == trip.id }.map(\.id)) },
                set: { receiptDraft = $0 })
    }
    @State private var joining = false
    @State private var failed = false

    private func join(_ pair: CarTripJoin) {
        joining = true
        Task { @MainActor in
            defer { joining = false }
            do {
                try await book.join(pair, purpose: trip.purpose, note: trip.note, receipts: receiptDraft)
                dismiss()
            } catch { failed = true }
        }
    }
    #endif
    var body: some View {
        NavigationStack {
            Form {
                Section(trip.vehicle) {
                    if trip.interrupted == true {
                        Label("Unterbrochene Fahrt. Ende und Strecke entsprechen dem letzten gesicherten Stand.", systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(.orange)
                            .accessibilityIdentifier("recovered-trip")
                    }
                    LabeledContent("Beginn", value: trip.start.formatted())
                    LabeledContent("Ende", value: trip.end.formatted())
                    LabeledContent("Dauer", value: durationLabel(trip.seconds))
                    #if CAR
                    if let pause = trip.joinedPause {
                        LabeledContent("Davon Pause zwischen Fahrten", value: durationLabel(pause))
                            .accessibilityIdentifier("joined-pause")
                    }
                    #endif
                    LabeledContent("Strecke", value: distanceLabel(trip.metres))
                }
                Section("Zuordnung") {
                    #if CAR
                    Picker("Zweck", selection: $trip.purpose) {
                        ForEach(CarPurpose.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    NavigationLink {
                        CarReceiptPicker(receipts: book.data.availableReceipts(for: trip.id), selection: receiptSelection)
                    } label: {
                        LabeledContent("Tankbelege zuordnen", value: String(receiptSelection.wrappedValue.count))
                    }.accessibilityIdentifier("select-receipts")
                    #else
                    Picker("Zweck", selection: $trip.business) {
                        Text("Privat").tag(false)
                        Text("Dienstlich").tag(true)
                    }
                    #endif
                    TextField("Notiz", text: $trip.note, axis: .vertical).lineLimit(2...6)
                }
                #if CAR
                if let candidate = CarTripJoin(journal: book.data, startingAt: trip.id) {
                    Section {
                        if joining {
                            ProgressView("Fahrten werden verbunden …")
                        } else {
                            Button("Mit Folgefahrt verbinden") { pair = candidate }
                                .accessibilityIdentifier("join-trips").disabled(book.unsaved || !book.loaded)
                        }
                    } footer: {
                        Text("Folgefahrt am \(candidate.next.start.formatted()) · \(distanceLabel(candidate.next.metres))")
                    }
                }
                StoredCarTrip(trip: trip, book: book) { cut in
                    try await book.split(trip, at: cut, receipts: receiptDraft)
                    dismiss()
                }
                #endif
            }.navigationTitle("Fahrt")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        book.save { journal in
                            if let i = journal.trips.firstIndex(where: { $0.id == trip.id }) {
                                journal.trips[i] = trip
                                #if CAR
                                if let receiptDraft { journal.setReceipts(receiptDraft, for: trip.id) }
                                #endif
                            }
                        }
                        dismiss()
                    }
                }
            }
        }
        #if CAR
        .disabled(joining)
        .interactiveDismissDisabled(joining)
        .alert("Fahrten zusammenführen?", isPresented: Binding(
            get: { pair != nil }, set: { if !$0 { pair = nil } }), presenting: pair) { confirmed in
            Button("Verbinden", role: .destructive) { join(confirmed) }
            Button("Abbrechen", role: .cancel) {}
        } message: { confirmed in
            Text("Folgefahrt am \(confirmed.next.start.formatted()) · \(distanceLabel(confirmed.next.metres)). Beide Fahrten erhalten den Zweck „\(trip.purposeTitle)“. Die Notizen werden zusammengefügt. \(durationLabel(confirmed.gap)) zählen als Pause. Diese Änderung ist endgültig.")
        }
        .alert("Fahrten konnten nicht verbunden werden", isPresented: $failed) {
            Button("Schließen", role: .cancel) {}
        } message: {
            Text("Die beiden Fahrten bleiben unverändert. Bitte prüfe die Einträge, die Messdateien und den freien Speicher.")
        }
        #endif
    }
}

#if CAR
private typealias FillSheet = CarReceiptForm
#else
private struct FillSheet: View {
    @ObservedObject var book: Logbook
    @Environment(\.dismiss) private var dismiss
    @State private var odometer = ""
    @State private var litres = ""
    @State private var cost = ""
    @State private var full = true
    @State private var date = Date()
    private var entry: Fill? {
        guard let km = Tank.number(odometer), let amount = Tank.number(litres),
              cost.isEmpty || Tank.number(cost) != nil,
              km >= (book.data.fills.first?.odometer ?? 0),
              date >= (book.data.fills.first?.date ?? .distantPast) else { return nil }
        return Fill(date: date, odometer: km, litres: amount, cost: Tank.number(cost), full: full)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Datum", selection: $date, in: ...Date())
                    TextField("Kilometerstand in km", text: $odometer).keyboardType(.decimalPad)
                        .accessibilityIdentifier("odometer")
                    TextField("Getankte Liter", text: $litres).keyboardType(.decimalPad)
                        .accessibilityIdentifier("litres")
                    TextField("Gesamtpreis in € (optional)", text: $cost).keyboardType(.decimalPad)
                    Toggle("Vollgetankt", isOn: $full)
                } footer: {
                    if let previous = book.data.fills.first {
                        Text("Letzter Eintrag am \(previous.date.formatted()) bei \(previous.odometer.formatted()) km. Datum und Kilometerstand dürfen nicht kleiner sein.")
                    }
                }
                if entry == nil && (!odometer.isEmpty || !litres.isEmpty || !cost.isEmpty) {
                    Text("Prüfe Datum, Kilometerstand und Menge (max. 2.000 l). Zahlen ohne Tausendertrennzeichen eingeben.")
                        .font(.footnote).foregroundStyle(.orange)
                }
            }.navigationTitle("Tanken")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        guard let entry else { return }
                        book.save { _ = $0.append(entry) }
                        dismiss()
                    }.disabled(entry == nil)
                }
            }
        }
    }
}
#endif

func distanceLabel(_ metres: Double) -> String {
    (metres / 1000).formatted(.number.precision(.fractionLength(2))) + " km"
}

func durationLabel(_ seconds: TimeInterval) -> String {
    Duration.seconds(seconds).formatted(.time(pattern: .hourMinuteSecond))
}
