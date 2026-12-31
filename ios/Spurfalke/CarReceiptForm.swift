import SwiftUI

struct CarReceiptForm: View {
    @ObservedObject var book: Logbook
    @Environment(\.dismiss) private var dismiss
    @AppStorage("fuelGrade") private var selection = FuelSelection.all
    @State private var draft: CarReceiptDraft
    @State private var pending: CarReceiptDraft?
    @State private var error: String?
    private let heatingOnly: Bool
    private let pictures: CarPictureAccess?

    init(book: Logbook, heatingOnly: Bool = false, preset: CarReceiptDraft? = nil, pictures: CarPictureAccess? = nil) {
        self.book = book
        self.pictures = pictures
        self.heatingOnly = heatingOnly
        _draft = State(initialValue: preset ?? CarReceiptDraft(kind: heatingOnly ? .heating : .fuel(.unknown)))
    }

    private var heating: Bool { draft.kind == .heating }
    private var review: Result<CarReceiptDraft.Review, CarReceiptDraft.Problem> {
        draft.review(in: book.data, selection: selection)
    }

    private func save(_ original: CarReceiptDraft, confirmed: Bool = false) {
        guard book.loaded, !book.unsaved else { error = "Bitte das Fahrtenbuch zuerst sichern."; return }
        guard case .success(let check) = original.review(in: book.data, selection: selection) else {
            error = "Bitte Eingaben und Fahrzeug prüfen."
            return
        }
        if check.mismatch && !confirmed { pending = original; return }
        var accepted = false
        book.save { accepted = $0.recordReceipt(original, selection: selection, confirmed: confirmed) }
        if accepted { dismiss() }
        else { error = "Bitte die Angaben erneut prüfen." }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let source = draft.source {
                    if let pictures { CarReceiptPicture(access: pictures, source: source, archive: false) }
                    Section("Paperless-Beleg Nr. \(String(source.document))") {
                        Text("Bitte Datum, Sorte, Liter und Betrag mit dem Beleg vergleichen. Erst „Speichern“ übernimmt die Angaben in dieses Fahrzeugprofil.")
                        if draft.litres.isEmpty {
                            Text("Keine eindeutigen Preisangaben. Bitte Liter und Literpreis selbst eintragen.")
                                .foregroundStyle(CarStyle.amber)
                        }
                    }
                }
                Section {
                    if !heatingOnly {
                        Picker("Sorte", selection: $draft.kind) {
                            ForEach(FuelGrade.allCases, id: \.self) { grade in
                                Text(grade.rawValue).tag(CarReceiptDraft.Kind.fuel(grade))
                            }
                            Text("Heizöl").tag(CarReceiptDraft.Kind.heating)
                        }.accessibilityIdentifier("receipt-kind")
                    }
                    DatePicker("Datum", selection: $draft.date, in: ...Date(),
                               displayedComponents: heating ? [.date] : [.date, .hourAndMinute])
                    if !heating {
                        TextField("Kilometerstand in km (optional)", text: $draft.odometer)
                            .keyboardType(.decimalPad).accessibilityIdentifier("odometer")
                    }
                    TextField(heating ? "Gelieferte Liter" : "Getankte Liter", text: $draft.litres)
                        .keyboardType(.decimalPad).accessibilityIdentifier("litres")
                    TextField(heating || draft.source != nil ? "Preis pro Liter in €" : "Preis pro Liter in € (optional)", text: $draft.unit)
                        .keyboardType(.decimalPad).accessibilityIdentifier("receipt-unit")
                    TextField("Gesamtpreis in € (optional)", text: $draft.total)
                        .keyboardType(.decimalPad).accessibilityIdentifier("receipt-total")
                    if !heating { Toggle("Vollgetankt", isOn: $draft.full) }
                } footer: {
                    if heating {
                        Text("Heizöl zählt nur in der eigenen Preisübersicht des aktuellen Profils. Prüfe die Menge und den Betrag ohne weitere Rechnungspositionen.")
                    } else {
                        Text("Ohne Kilometerstand zählt die Menge zur nächsten Auswertung. Für die Verbrauchsberechnung sind zwei Volltankungen mit Kilometerstand nötig.")
                    }
                    Text("Ohne Belegbetrag berechnet CAR die Summe aus Menge und Literpreis. Zahlen ohne Tausendertrennzeichen eingeben.")
                }
                if let error { Text(error).foregroundStyle(CarStyle.amber) }
                switch review {
                case .success(let item):
                    if let amount = item.amount {
                        Section("Auswertung") {
                            if item.mismatch {
                                LabeledContent("Rechnerischer Betrag", value: quantity(item.expected, 2, " €"))
                                    .foregroundStyle(CarStyle.amber)
                            }
                            LabeledContent("Belegbetrag", value: quantity(amount, 2, " €"))
                                .accessibilityIdentifier("receipt-sum")
                            LabeledContent("Literpreis", value: quantity(amount / item.litres, 3, " €/l"))
                        }
                    }
                case .failure(let issue):
                    if !draft.litres.isEmpty || !draft.total.isEmpty || !draft.unit.isEmpty {
                        Text(issue.rawValue).font(.footnote).foregroundStyle(CarStyle.amber)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(heating ? "Heizölbeleg" : "Tanken")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") { save(draft) }
                        .disabled(!book.loaded || book.unsaved || (try? review.get()) == nil)
                }
            }
            .alert("Abweichender Belegbetrag", isPresented: Binding(get: { pending != nil }, set: {
                if !$0 { pending = nil }
            }), presenting: pending) { item in
                Button("Korrigieren", role: .cancel) {}
                Button("Speichern") { save(item, confirmed: true) }
            } message: { item in
                Text("Menge und Literpreis ergeben einen anderen Betrag. Den eingegebenen Belegbetrag von \(quantity(Tank.number(item.total), 2, " €")) speichern?")
            }
        }
    }
}

struct CarHeatingHistory: View {
    @ObservedObject var book: Logbook
    @State private var adding = false
    @State private var removal: CarHeatingReceipt?

    var body: some View {
        let stats = CarHeatingStats(book.data, archive: book.priceArchive)
        List {
            Section {
                Button("Heizölbeleg hinzufügen") { adding = true }.disabled(!book.loaded || book.unsaved)
                CarPriceRow("Gesamt", stats.all).accessibilityIdentifier("heating-average")
                CarPriceRow("30 Tage", stats.month)
                CarPriceRow("365 Tage", stats.year)
            } header: {
                Text("Nach Litern gewichtet")
            } footer: {
                Text("Für denselben Tag zählen gleiche Mengen und Beträge nur einmal. Das Tankbuch, die Reichweite und die Fahrzeugkosten bleiben unverändert.")
            }
            if !stats.archiveIDs.isEmpty {
                NavigationLink("Weitere Heizölbelege im Preisarchiv (\(stats.archiveIDs.count))") {
                    CarPriceHistory(book: book, initial: .heating)
                }
            }
            Section("Gespeicherte Lieferungen") {
                if stats.entries.isEmpty { Text("Noch keine eigenen Heizölbelege") }
                ForEach(stats.entries) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        LabeledContent(row.date.formatted(date: .numeric, time: .omitted),
                                       value: quantity(row.price, 3, " €/l"))
                        Text("\(quantity(row.litres, 3, " l")) · \(quantity(row.amount, 2, " €"))")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let source = row.source {
                            Text("Paperless-Beleg Nr. \(String(source.document))").font(.footnote).foregroundStyle(.secondary)
                        }
                        if stats.duplicates.contains(row.id) {
                            Text("Mögliches Duplikat · nicht mitgerechnet").font(.footnote).foregroundStyle(CarStyle.amber)
                        }
                    }
                    .accessibilityElement(children: .combine).accessibilityIdentifier("heating-row")
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Löschen", role: .destructive) { removal = row }
                            .disabled(!book.loaded || book.unsaved)
                    }
                }
            }
        }
        .navigationTitle("Heizöl")
        .sheet(isPresented: $adding) { CarReceiptForm(book: book, heatingOnly: true) }
        .alert("Heizölbeleg löschen?", isPresented: Binding(get: { removal != nil }, set: {
            if !$0 { removal = nil }
        }), presenting: removal) { row in
            Button("Löschen", role: .destructive) {
                guard book.loaded, !book.unsaved else { return }
                book.save { $0.heating?.removeAll { $0 == row } }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { row in
            Text("\(row.date.formatted(date: .numeric, time: .omitted)) · \(quantity(row.litres, 3, " l")) · \(quantity(row.amount, 2, " €"))")
        }
    }
}
