import SwiftUI

struct CarServiceForm: View {
    @ObservedObject var book: Logbook
    let pictures: CarPictureAccess?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.carPaperLocked) private var locked
    @AppStorage("activeCar", store: .standard) private var profile = ""
    @AppStorage("carList", store: .standard) private var vehicles = ""
    @AppStorage("paper-tags", store: .standard) private var saved = Data()
    @AppStorage("name") private var name = ""
    @State private var draft: CarServiceDraft
    @State private var saving = false
    @State private var message: String?

    init(book: Logbook, draft: CarServiceDraft, pictures: CarPictureAccess?) {
        self.book = book
        self.pictures = pictures
        _draft = State(initialValue: draft)
    }

    private var ready: Bool {
        !locked && phase == .active && book.loaded && !book.unsaved && profile == draft.profile &&
            !book.data.paperIDs.contains(draft.source)
    }

    @MainActor private func save() async {
        guard saving else { return }
        defer { saving = false }
        let current = profile, registered = vehicles
        do {
            let worker = Task.detached(priority: .userInitiated) {
                try CarPaperIndex.otherIDs(directory: .applicationSupportDirectory, profile: current, registered: registered)
            }
            let other = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: { worker.cancel() }
            try Task.checkCancellation()
            guard ready, current == profile, registered == vehicles, saving,
                  let map = try? JSONDecoder().decode(CarPaperTags.self, from: saved) else {
                throw CarPaperError.changed
            }
            try book.saveService(draft, profile: current, assignments: map, foreign: other)
            dismiss()
        } catch {
            if !Task.isCancelled {
                message = (error as? CarPaperError)?.rawValue ?? "Die Ausgabe konnte nicht gespeichert werden."
            }
        }
    }

    var body: some View {
        let invoice = draft.expense(now: Date(), calendar: .current)
        NavigationStack {
            Form {
                Section("Paperless-Beleg Nr. \(String(draft.source.document))") {
                    if !draft.title.isEmpty { Text(draft.title).font(.headline) }
                    LabeledContent("Fahrzeug", value: name.isEmpty ? "Mein Auto" : name)
                }
                if let pictures { CarReceiptPicture(access: pictures, source: draft.source, archive: false) }
                Section {
                    if draft.day == nil {
                        Text("Das Belegdatum fehlt oder ist ungültig. Bitte Datum und Rechnung prüfen.")
                            .foregroundStyle(CarStyle.amber)
                        Button("Rechnungsdatum festlegen") { draft.day = Date() }
                    } else {
                        DatePicker("Rechnungsdatum", selection: Binding(get: { draft.day ?? Date() },
                                   set: { draft.day = $0 }), in: ...Date(), displayedComponents: .date)
                    }
                    TextField("Rechnungsbetrag in €", text: $draft.euros)
                        .keyboardType(.decimalPad).accessibilityIdentifier("service-amount")
                    TextField("Notiz (optional)", text: $draft.note, axis: .vertical)
                    if let invoice {
                        LabeledContent("Als Wartung buchen", value: quantity(Double(invoice.cents) / 100, 2, " €"))
                    } else if draft.day != nil && !draft.euros.isEmpty {
                        Text("Bitte einen positiven Betrag in ganzen Cent bis 10.000.000 € eingeben.")
                            .foregroundStyle(CarStyle.amber)
                    }
                } footer: {
                    Text("Nur „Übernehmen“ trägt den Betrag in der Garage ein. Das Original bleibt in Paperless. Dieser Beleg zählt danach weder als Tankung noch als Preis.")
                }
                if saving { ProgressView("Zuordnung wird geprüft …") }
                if let message { Text(message).foregroundStyle(CarStyle.amber) }
            }
            .disabled(!ready || saving)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Wartungsbeleg").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") { message = nil; saving = true }
                        .disabled(!ready || saving || invoice == nil)
                }
            }
            .task(id: saving) { if saving { await save() } }
        }
    }
}
