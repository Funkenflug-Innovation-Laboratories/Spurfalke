import SwiftUI

struct CarArchiveLinks: View {
    @ObservedObject var book: Logbook
    @Environment(\.carPaperLocked) private var locked
    @AppStorage("fuelGrade") private var selection = FuelSelection.all
    @State private var removing: Int?
    @State private var message: String?

    var body: some View {
        Section {
            if book.loadingPrices {
                ProgressView("Lokale Preise werden geprüft …")
            } else if book.priceLoadFailed {
                Text("Das Preisarchiv oder ein Fahrzeugprofil ist nicht lesbar. Bitte nach dem Entsperren erneut öffnen.")
                    .foregroundStyle(CarStyle.amber)
            } else {
                if let archive = book.priceArchive {
                    NavigationLink("Belege nach Kraftstoff (\(book.priceLedger(selection).records.count))") {
                        CarPriceHistory(book: book)
                    }.accessibilityIdentifier("archive-review")
                    LabeledContent("Stand", value: archive.stamp.formatted(date: .numeric, time: .shortened))
                    if Date().timeIntervalSince(archive.stamp) >= 6 * 3600 {
                        Text("Die letzte Aktualisierung liegt mindestens sechs Stunden zurück.").font(.footnote)
                    }
                }
                NavigationLink("Alte und neue Belege laden") { CarPaperlessView(book: book) }
                    .accessibilityIdentifier("archive-connect")
            }
            if book.priceArchive != nil || book.priceLoadFailed {
                Button("Lokales Preisarchiv entfernen", role: .destructive) { removing = book.priceRevision }
            }
            if let message { Text(message).foregroundStyle(CarStyle.amber) }
        } header: {
            Text("Paperless-ngx")
        } footer: {
            if selection == .all {
                Text("Wähle für den Preisvergleich eine Sorte oder Kraftstoffgruppe. Derzeit bestimmt nur das Tankbuch den Preis für das Taxometer.")
            } else {
                Text("Auch passende Belege ohne Fahrzeug-Tag liefern Preise. Nur gebuchte Tankungen ändern Tankstand und Verbrauch.")
            }
        }
        .disabled(locked || book.unsaved || !book.loaded || book.loadingPrices)
        .alert("Lokales Preisarchiv entfernen?", isPresented: Binding(get: { removing != nil }, set: {
            if !$0 { removing = nil }
        }), presenting: removing) { version in
            Button("Entfernen", role: .destructive) {
                guard !locked else { return }
                do { try book.updatePrices(nil, version: version); message = nil }
                catch { message = "Das Archiv konnte nicht entfernt werden." }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            Text("Die Preisdaten und ihre Korrekturen für dieses Fahrzeug werden gelöscht. Tankbuch, gespeicherte Lieferungen und Paperless-Dokumente bleiben erhalten.")
        }
    }
}

struct CarPriceHistory: View {
    private struct Editing: Identifiable {
        let rows: [CarPriceRecord]
        let version: Int
        let queue: Bool
        let id = UUID()
    }
    @ObservedObject var book: Logbook
    let pictures: CarPictureAccess?
    @Environment(\.carPaperLocked) private var locked
    @Environment(\.scenePhase) private var phase
    @AppStorage("fuelGrade") private var selection = FuelSelection.all
    @State private var group: CarPriceKind?
    @State private var offset = 0
    @State private var editing: Editing?
    @State private var refining: CarPriceKind?
    @State private var error: String?

    init(book: Logbook, initial: CarPriceKind? = nil, pictures: CarPictureAccess? = nil) {
        self.book = book
        self.pictures = pictures
        _group = State(initialValue: initial)
    }

    private var ready: Bool {
        !locked && book.loaded && !book.unsaved && !book.loadingPrices && book.priceArchive != nil
    }

    var body: some View {
        let ledger = book.priceLedger(selection)
        let rows = ledger.records
        let pending = rows.filter { $0.group == .check && !$0.booked }
        let filtered = rows.filter { group == nil || $0.group == group }
        let start = min(offset, max(0, (filtered.count - 1) / 25 * 25))
        let page = Array(filtered.dropFirst(start).prefix(25))
        List {
            if !pending.isEmpty {
                if pictures != nil {
                    Button("Bonfotos prüfen (\(pending.count))") {
                        editing = Editing(rows: pending, version: book.priceRevision, queue: true)
                    }.disabled(!ready)
                } else {
                    Text("Bonfotos sind über „Paperless-Belege öffnen“ und „Preisarchiv prüfen“ mit den Zugangsdaten des zugehörigen Servers verfügbar.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            groups(rows, ledger)
            if let error { Text(error).foregroundStyle(CarStyle.amber) }
            if page.isEmpty { Text("Keine Belege in dieser Gruppe.") }
            else {
                Section("\(start + 1)–\(start + page.count) von \(filtered.count)") {
                    if start > 0 { Button("Neuere Belege") { offset = max(0, start - 25) } }
                    ForEach(page) { row in
                        if row.booked { label(row) }
                        else {
                            Button { editing = Editing(rows: [row], version: book.priceRevision, queue: false) } label: { label(row) }
                                .disabled(!ready)
                        }
                    }
                    if start + page.count < filtered.count { Button("Ältere Belege") { offset = start + 25 } }
                }
            }
        }
        .navigationTitle("Preisarchiv")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: group) { _, _ in offset = 0 }
        .onChange(of: locked) { _, active in if active { editing = nil; refining = nil } }
        .onChange(of: phase) { _, phase in if phase == .background { editing = nil; refining = nil } }
        .sheet(item: $editing) { edit in
            CarPriceReview(book: book, rows: edit.rows, version: edit.version, queue: edit.queue,
                           pictures: pictures).disabled(!ready)
        }
        .alert("Sorte für die Gruppe übernehmen?", isPresented: Binding(get: { refining != nil }, set: {
            if !$0 { refining = nil }
        }), presenting: refining) { kind in
            Button("Übernehmen") {
                guard ready, var snapshot = book.priceArchive else { return }
                let revision = book.priceRevision
                guard snapshot.refine(kind, excluding: book.data.paperIDs) > 0 else { return }
                do {
                    try book.updatePrices(snapshot, version: revision)
                    group = kind
                    error = nil
                } catch { self.error = "Die Zuordnung konnte nicht gesichert werden." }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { kind in
            Text("Alle von dir als „\(kind.family.rawValue)“ bestätigten Preise erhalten die Sorte „\(kind.rawValue)“. Bereits gebuchte Tankungen und eindeutig erkannte Sorten bleiben erhalten.")
        }
    }

    @ViewBuilder private func groups(_ rows: [CarPriceRecord], _ ledger: CarPriceLedger) -> some View {
        let counts = Dictionary(grouping: rows, by: \.group).mapValues { $0.count }
        Section {
            Picker("Belege", selection: $group) {
                Text("Alle (\(rows.count))").tag(nil as CarPriceKind?)
                ForEach(CarPriceKind.allCases, id: \.self) { kind in
                    Text("\(kind.rawValue) (\(counts[kind] ?? 0))").tag(Optional(kind))
                }
            }
            if let group {
                if group == .heating { CarPriceRow(group.rawValue, ledger.heating.all) }
                else if group != .check && group != .excluded {
                    CarPriceRow(group.rawValue, ledger.breakdown[group] ?? FuelStats.Price())
                }
                if (group == .diesel || group == .petrol),
                   rows.contains(where: { !$0.booked && $0.group == group && $0.item.correction?.kind == group }) {
                    Menu("Bestätigte Preise einer Sorte zuordnen") {
                        ForEach(CarPriceKind.allCases.filter { $0.family == group && $0 != group }, id: \.self) { target in
                            Button(target.rawValue) { refining = target }
                        }
                    }.disabled(!ready)
                }
            }
        } footer: {
            Text("Tippe auf einen offenen Beleg, um die Preisdaten zu prüfen. Der Durchschnitt pro Sorte enthält auch die eigenen Einträge. Doppelte Archivpreise zählen einmal.")
        }
    }

    private func label(_ row: CarPriceRecord) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(row.value.kind.rawValue).font(.headline)
            Text((row.value.date?.formatted(date: .numeric, time: .omitted) ?? "Datum fehlt") + " · Nr. " + String(row.id))
                .font(.subheadline)
            if let volume = row.value.litres, let amount = row.value.amount, volume > 0 {
                Text("\(quantity(volume, 3, " l")) · \(quantity(amount / volume, 3, " €/l")) · \(quantity(amount, 2, " €"))")
            }
            Text(row.status.rawValue + (row.item.correction != nil && !row.booked ? " · geprüft" : ""))
                .font(.footnote).foregroundStyle(row.status == .check ? CarStyle.amber : Color.secondary)
        }.accessibilityElement(children: .combine)
    }
}

private struct CarPriceReview: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var book: Logbook
    let rows: [CarPriceRecord]
    let queue: Bool
    let pictures: CarPictureAccess?
    @State private var index = 0
    @State private var revision: Int

    init(book: Logbook, rows: [CarPriceRecord], version: Int, queue: Bool, pictures: CarPictureAccess?) {
        self.book = book
        self.rows = rows
        self.queue = queue
        self.pictures = pictures
        _revision = State(initialValue: version)
    }

    var body: some View {
        if rows.indices.contains(index), let server = book.priceArchive?.server {
            let row = rows[index]
            CarPriceEditor(book: book, row: row, version: revision, pictures: pictures,
                           source: CarPaperRef(server: server, document: row.id),
                           position: queue ? "Bon \(index + 1) von \(rows.count)" : nil) {
                if index + 1 < rows.count {
                    revision = book.priceRevision
                    index += 1
                } else { dismiss() }
            }.id(row.id)
        }
    }
}

private struct CarPriceEditor: View {
    @ObservedObject var book: Logbook
    let row: CarPriceRecord
    let version: Int
    let pictures: CarPictureAccess?
    let source: CarPaperRef
    let position: String?
    let advance: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.carPaperLocked) private var locked
    @State private var kind: CarPriceKind
    @State private var date: Date
    @State private var litres: String
    @State private var amount: String
    @State private var error: String?

    init(book: Logbook, row: CarPriceRecord, version: Int, pictures: CarPictureAccess?,
         source: CarPaperRef, position: String?, advance: @escaping () -> Void) {
        self.book = book
        self.row = row
        self.version = version
        self.pictures = pictures
        self.source = source
        self.position = position
        self.advance = advance
        let value = row.value
        _kind = State(initialValue: value.kind)
        _date = State(initialValue: min(value.date ?? Date(), Date()))
        func number(_ n: Double?) -> String {
            n?.formatted(.number.locale(Locale(identifier: "de_AT")).grouping(.never).precision(.fractionLength(2...3))) ?? ""
        }
        _litres = State(initialValue: number(value.litres))
        _amount = State(initialValue: number(value.amount))
    }

    private var draft: CarPriceValue {
        if kind == .excluded {
            return CarPriceValue(kind: .excluded, date: row.item.scan.date, litres: nil, amount: nil)
        }
        let day = Calendar.current.isDateInToday(date) ? Date() :
            Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: date)
        return CarPriceValue(kind: kind, date: day, litres: Tank.number(litres), amount: Tank.number(amount))
    }

    private func save(_ value: CarPriceValue?) {
        guard !locked, !row.booked, var archive = book.priceArchive,
              !book.data.paperIDs.contains(CarPaperRef(server: archive.server, document: row.id)),
              archive.review(row.id, value: value, now: Date()) else {
            error = "Bitte den Beleg erneut prüfen."
            return
        }
        do { try book.updatePrices(archive, version: version); advance() }
        catch { self.error = (error as? CarPaperError)?.rawValue ?? "Änderung fehlgeschlagen." }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let pictures {
                    CarReceiptPicture(access: pictures, source: source, archive: true, immediately: position != nil)
                }
                Section {
                    Picker("Kraftstoff", selection: $kind) {
                        ForEach(CarPriceKind.allCases, id: \.self) { type in Text(type.rawValue).tag(type) }
                    }
                    if kind != .excluded {
                        DatePicker("Datum", selection: $date, in: ...Date(), displayedComponents: .date)
                        if row.value.date == nil { Text("Datum fehlt auf dem Beleg. Bitte das Datum prüfen.").foregroundStyle(CarStyle.amber) }
                        TextField("Liter", text: $litres).keyboardType(.decimalPad)
                        TextField("Betrag in €", text: $amount).keyboardType(.decimalPad)
                        if let volume = draft.litres, let paid = draft.amount, volume > 0 {
                            LabeledContent("Literpreis", value: quantity(paid / volume, 3, " €/l"))
                        }
                    }
                } header: {
                    Text("Paperless-Beleg Nr. \(String(row.id))")
                } footer: {
                    Text("Nur den Betrag für den Kraftstoff eingeben. Zulässig sind 0,50 bis 4,00 €/l und höchstens 300 l, bei Heizöl 50.000 l. Diese Änderung gilt nur für die Preisübersicht im aktuellen Fahrzeugprofil.")
                }
                if row.item.correction != nil { Button("Erkennung wiederherstellen") { save(nil) } }
                if position != nil {
                    Button("Überspringen") { advance() }
                    Button("Kein Tankbon") {
                        save(CarPriceValue(kind: .excluded, date: row.item.scan.date, litres: nil, amount: nil))
                    }
                }
                if let error { Text(error).foregroundStyle(CarStyle.amber) }
            }
            .navigationTitle(position ?? "Preisdaten prüfen").navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") { save(draft) }.disabled(!draft.valid || locked)
                }
            }
        }
    }
}
