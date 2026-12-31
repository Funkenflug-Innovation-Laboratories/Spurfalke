import SwiftUI

struct CarGarageView: View {
    @ObservedObject var book: Logbook
    @CarMileage private var odometer: String
    @AppStorage("saveRoute") private var saveRoute = false
    @State private var editor: GarageForm?
    @State private var removing: UUID?
    private var km: Double? { Tank.number(odometer) }
    private var reminders: [CarReminder] {
        (book.data.reminders ?? []).sorted { ($0.day ?? .distantFuture) < ($1.day ?? .distantFuture) }
    }

    var body: some View {
        List {
            Section {
                CarFaultButton(title: "OBD-Status und Fehlercodes")
                Button("Termin oder Kilometerstand") { editor = .reminder }
                ForEach(reminders) { item in
                    let due = item.due(at: Date(), odometer: km)
                    Button { removing = item.id } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text((due ? "Fällig · " : "") + item.kind)
                                .foregroundStyle(due ? Color.orange : Color.primary).bold()
                            HStack {
                                if let date = item.day { Text(date, style: .date) }
                                if let distance = item.km { Text(quantity(distance, 1, " km")) }
                            }.font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: { Text("Wartung") } footer: {
                Text(km == nil ? "Für km-Erinnerungen zuerst den Kilometerstand im Profil eintragen." :
                     "Kilometerstand im Profil · " + quantity(km, 1, " km") + ". Sobald ein Grenzwert erreicht ist, erscheint ein Hinweis im Cockpit.")
            }
            Section("Ausgaben") {
                Button("Ausgabe eintragen") { editor = .expense }
                NavigationLink("Jahresübersicht") { AnnualCarCosts(book: book) }
                NavigationLink("Wartung und Abgleich") { CarPaperlessView(book: book, maintenance: true) }
                    .disabled(!book.loaded || book.unsaved).accessibilityIdentifier("service-open")
                ForEach((book.data.expenses ?? []).sorted { $0.day > $1.day }) { row in
                    Button { removing = row.id } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            LabeledContent(row.kind, value: quantity(Double(row.cents) / 100, 2, " €"))
                            Text(row.day, style: .date).font(.subheadline).foregroundStyle(.secondary)
                            if let source = row.source {
                                Text("Paperless-Beleg Nr. \(String(source.document))").font(.footnote).foregroundStyle(.secondary)
                            }
                            if !row.note.isEmpty { Text(row.note).font(.footnote) }
                        }.foregroundStyle(.primary)
                    }
                }
            }
            Section {
                Toggle("Arbeitsweg automatisch markieren", isOn: Binding(
                    get: { book.data.recognizeCommute == true },
                    set: { enabled in book.save { $0.recognizeCommute = enabled } }))
            } footer: {
                Text("Erkennt beide Richtungen zwischen „Zuhause“ und „Arbeit“ im Umkreis von 200 m. Die Orte müssen mindestens 400 m auseinanderliegen. Du kannst den Zweck in der Fahrt ändern.")
                if !saveRoute { Text("Für die Erkennung ist „GPS-Spur speichern“ erforderlich.").foregroundStyle(.orange) }
            }
        }
        .navigationTitle("Garage")
        .sheet(item: $editor) { form in GarageEditor(book: book, form: form) }
        .confirmationDialog("Eintrag entfernen?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing) { id in
                Button("Entfernen", role: .destructive) {
                    book.save {
                        $0.reminders?.removeAll { $0.id == id }
                        $0.expenses?.removeAll { $0.id == id }
                    }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: { id in
                if let expense = book.data.expenses?.first(where: { $0.id == id }) {
                    Text(expense.kind + " · " + quantity(Double(expense.cents)/100, 2, " €") + "\n" + expense.note)
                    if expense.source != nil {
                        Text("Die Zuordnung wird aufgehoben. Das Original in Paperless bleibt erhalten.")
                    }
                } else if let reminder = reminders.first(where: { $0.id == id }) {
                    Text(reminder.kind)
                }
            }
    }
}

private enum GarageForm: Int, Identifiable {
    case reminder, expense
    var id: Int { rawValue }
    var kinds: [String] { self == .reminder ? CarReminder.kinds : CarExpense.kinds }
}

private struct GarageEditor: View {
    @ObservedObject var book: Logbook
    let form: GarageForm
    @Environment(\.dismiss) private var dismiss
    @State private var kind = 0
    @State private var date: Date
    @State private var onlyKM = false
    @State private var number = ""
    @State private var note = ""

    init(book: Logbook, form: GarageForm) {
        self.book = book
        self.form = form
        let now = Date()
        _date = State(initialValue: form == .reminder ? Calendar.current.date(byAdding: .month, value: 1, to: now) ?? now : now)
    }

    private var reminder: CarReminder? {
        guard form == .reminder, number.isEmpty || Tank.number(number) != nil else { return nil }
        return CarReminder(kind: form.kinds[kind], day: onlyKM ? nil : date, km: Tank.number(number))
    }

    private var expense: CarExpense? {
        guard form == .expense else { return nil }
        return CarExpense(kind: form.kinds[kind], day: date, euros: number, note: note)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Art", selection: $kind) {
                    ForEach(form.kinds.indices, id: \.self) { i in Text(form.kinds[i]).tag(i) }
                }
                if form == .reminder { Toggle("Nur Kilometerstand", isOn: $onlyKM) }
                if !onlyKM { DatePicker("Datum", selection: $date, displayedComponents: .date) }
                TextField(form == .expense ? "Betrag in €" : (onlyKM ? "Fällig bei km" : "Fällig bei km (optional)"),
                          text: $number).keyboardType(.decimalPad).accessibilityIdentifier("garage-value")
                if form == .expense { TextField("Notiz", text: $note, axis: .vertical) }
                if !number.isEmpty && expense == nil && reminder == nil {
                    Text("Wert prüfen").foregroundStyle(.orange)
                }
            }
            .navigationTitle(form == .reminder ? "Wartung" : "Ausgabe")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        if let row = expense { book.save { $0.expenses = [row] + ($0.expenses ?? []) } }
                        else if let row = reminder { book.save { $0.reminders = [row] + ($0.reminders ?? []) } }
                        else { return }
                        dismiss()
                    }.disabled(expense == nil && reminder == nil)
                }
            }
        }
    }
}

struct CarJournalSummary: View {
    @ObservedObject var book: Logbook
    let month: Date
    @State private var expanded = false

    var body: some View {
        DisclosureGroup("Kilometer und Ziele", isExpanded: $expanded) {
            if expanded {
                let totals = CarPeriodComparison(book.data.trips, at: month)
                NavigationLink("Häufige Ziele") { CarDestinationList(book: book) }
                NavigationLink("Jahresübersicht und Kosten") { AnnualCarCosts(book: book, date: month) }
                ForEach(CarPurpose.allCases, id: \.self) { purpose in
                    LabeledContent(purpose.rawValue, value: quantity(totals.byPurpose[purpose] ?? 0, 1, " km"))
                }
                LabeledContent("Monat / Vormonat", value: quantity(totals.month, 1) + " / " + quantity(totals.previousMonth, 1, " km"))
                LabeledContent("Jahr / Vorjahr", value: quantity(totals.year, 1) + " / " + quantity(totals.previousYear, 1, " km"))
            }
        }
    }
}

private struct CarDestinationList: View {
    @ObservedObject var book: Logbook
    @State private var result: FrequentDestinations?
    @State private var selected: FrequentDestinations.Arrival?
    @State private var name = ""
    @State private var feedback = ""

    var body: some View {
        List {
            Section {
                if let result {
                    if result.matches.isEmpty { Text("Noch kein Ziel dreimal besucht.") }
                    ForEach(result.matches) { arrival in
                        Button {
                            name = ""
                            selected = arrival
                        } label: {
                            VStack(alignment: .leading) {
                                Text("\(arrival.visits) Ankünfte").bold()
                                Text(quantity(arrival.point.latitude, 5) + "° · " + quantity(arrival.point.longitude, 5) + "°")
                                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if result.unreadable > 0 {
                        Text("Nicht lesbare Messdateien · \(result.unreadable)").foregroundStyle(.orange)
                    }
                } else { ProgressView("Ziele werden lokal ausgewertet …") }
            } footer: {
                Text("Aus den letzten 300 Fahrten zählen abgeschlossene GPS-Spuren. Das Ziel muss mindestens dreimal im Umkreis von 120 m liegen. Tippe auf einen Eintrag, um ihn als Favoriten im Navi zu speichern.")
            }
            if !feedback.isEmpty { Text(feedback) }
        }
        .navigationTitle("Häufige Ziele")
        .task {
            guard result == nil else { return }
            let trips = Array(book.data.trips.prefix(300)), store = book.store
            let read = Task.detached(priority: .userInitiated) {
                try FrequentDestinations(trips: trips, store: store)
            }
            result = await withTaskCancellationHandler(operation: { try? await read.value },
                                                       onCancel: { read.cancel() })
        }
        .alert("Neuer Favorit", isPresented: Binding(
            get: { selected != nil }, set: { if !$0 { selected = nil } }), presenting: selected) { arrival in
            TextField("Name", text: $name)
            Button("Speichern") {
                var accepted = false
                book.save { accepted = $0.addFavorite(named: name, at: arrival.point) }
                feedback = !accepted ? "Bitte einen neuen Namen wählen." :
                    (book.unsaved ? "Änderung noch nicht gesichert." : "Favorit gespeichert.")
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            Text("Der Favorit bleibt gespeichert, auch wenn du die Fahrt löschst.")
        }
    }
}

struct CarReceiptPicker: View {
    let receipts: [Fill]
    @Binding var selection: Set<UUID>
    var body: some View {
        List {
            Section {
                if receipts.isEmpty { Text("Keine passenden Tankvorgänge") }
                ForEach(receipts) { row in
                    Toggle(isOn: Binding(get: { selection.contains(row.id) }, set: { enabled in
                        if enabled { selection.insert(row.id) } else { selection.remove(row.id) }
                    })) {
                        VStack(alignment: .leading) {
                            Text(row.date, format: .dateTime.day().month().year().hour().minute())
                            Text(quantity(row.litres, 2, " l") + " · " + quantity(row.cost, 2, " €"))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.accessibilityIdentifier("link-fill")
                }
            } footer: {
                Text("Jeder Beleg gehört höchstens zu einer Fahrt. Zurück zur Fahrt und „Speichern“ übernimmt die Auswahl. Die Zuordnung verändert die Kostenschätzung nicht.")
            }
        }.navigationTitle("Tankbelege")
    }
}

private struct AnnualCarCosts: View {
    @ObservedObject var book: Logbook
    @State private var year: Int

    init(book: Logbook, date: Date = Date()) {
        self.book = book
        _year = State(initialValue: Calendar(identifier: .gregorian).component(.year, from: date))
    }

    var body: some View {
        let data = CarYear(year, journal: book.data)
        let maxKM = max(1, data.months.map(\.km).max() ?? 0)
        let maxCost = max(1, data.months.map(\.total).max() ?? 0)
        List {
            Section {
                Stepper(String(year), value: $year, in: 1...9999)
                LabeledContent("Fahrstrecke", value: quantity(data.km, 1, " km"))
                LabeledContent("Kraftstoff", value: quantity(data.fuel, 2, " €"))
                LabeledContent("Sonstiges", value: quantity(data.other, 2, " €"))
                LabeledContent("Ausgaben", value: quantity(data.fuel + data.other, 2, " €"))
                    .bold().accessibilityElement(children: .combine).accessibilityIdentifier("annual-total")
            } footer: {
                Text("Erfasste Ausgaben einschließlich Tankungen mit Preis. Fahrten zählen ab ihrem Startdatum.")
            }
            Section("Kilometer in Blau · Ausgaben in Grün") {
                ForEach(data.months.indices, id: \.self) { i in
                    let row = data.months[i]
                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(format: "%02d", i + 1) + "    " + quantity(row.km, 1, " km") + " · " + quantity(row.total, 2, " €"))
                            .font(.subheadline.monospacedDigit())
                        ProgressView(value: row.km, total: maxKM).tint(.blue).accessibilityHidden(true)
                        ProgressView(value: row.total, total: maxCost).tint(.green).accessibilityHidden(true)
                    }
                }
            }
        }.navigationTitle("Jahresbilanz")
    }
}
