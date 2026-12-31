import SwiftUI
import Foundation

private struct CarPaperLock: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var carPaperLocked: Bool {
        get { self[CarPaperLock.self] }
        set { self[CarPaperLock.self] = newValue }
    }
}

final class CarWebClient: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static func usable(_ token: String) -> Bool {
        (1...512).contains(token.utf8.count) &&
            token.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) ||
                                   (97...122).contains($0) || [45, 46, 95, 126].contains($0) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func transientSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 35
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    func get(_ url: URL, token: String) async throws -> Data {
        guard url.scheme == "https", Self.usable(token) else { throw CarPaperError.input }
        let session = transientSession()
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        let preview = url.lastPathComponent == "preview"
        request.setValue(preview ? "*/*" : "application/json", forHTTPHeaderField: "Accept")
        request.setValue("Token " + token, forHTTPHeaderField: "Authorization")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == url else { throw CarPaperError.response }
        if http.statusCode == 401 || http.statusCode == 403 { throw CarPaperError.authentication }
        if (500...599).contains(http.statusCode) { throw CarPaperError.temporary }
        guard http.statusCode == 200 else { throw CarPaperError.response }
        let limit = preview ? CarReceiptPreview.limit : 2 * 1024 * 1024
        guard http.expectedContentLength <= Int64(limit) else { throw CarPaperError.limit }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw CarPaperError.limit }
            if data.count.isMultiple(of: 4096) { try Task.checkCancellation() }
            data.append(byte)
        }
        return data
    }
}

struct CarPaperlessView: View {
    private enum Action: Equatable { case check, tags, receipts, sync, review(Int64), service(Int64), prices }
    private struct Job: Equatable {
        let action: Action
        let id = UUID()
    }
    private struct Proposal: Identifiable {
        let id = UUID()
        let draft: CarReceiptDraft
    }

    @ObservedObject var book: Logbook
    @Environment(\.scenePhase) private var phase
    @Environment(\.carPaperLocked) private var locked
    @AppStorage("activeCar", store: .standard) private var profile = ""
    @AppStorage("carList", store: .standard) private var vehicles = ""
    @AppStorage("paper-tags", store: .standard) private var saved = Data()
    @AppStorage("name") private var name = ""
    @AppStorage("fuelGrade") private var selection = FuelSelection.all
    @State private var address = ""
    @State private var token = ""
    @State private var filter = "tag:Tankbeleg"
    @State private var search = ""
    @State private var tags: [CarPaperTag]?
    @State private var chosen = 0
    @State private var rows: CarPaperInbox?
    @State private var showService: Bool
    @State private var maintenance: CarServiceDraft?
    @State private var hits: Int?
    @State private var pending: Proposal?
    @State private var job: Job?
    @State private var problem: String?
    @State private var step: CarPriceStep?
    @State private var confirming = false
    @State private var finished = false
    @State private var showArchive = false

    init(book: Logbook, maintenance: Bool = false) {
        self.book = book
        _showService = State(initialValue: maintenance)
    }

    private var server: CarPaperServer? { CarPaperServer(address) }
    private var assignments: CarPaperTags? {
        if saved.isEmpty { return CarPaperTags() }
        return try? JSONDecoder().decode(CarPaperTags.self, from: saved)
    }
    private var ready: Bool { !locked && book.loaded && !book.unsaved && job == nil }
    private var vehicle: String { name.isEmpty ? "Mein Auto" : name }

    private var pictures: CarPictureAccess? {
        guard !locked, let server, let assignments, CarWebClient.usable(token) else { return nil }
        let client = CarWebClient()
        let reader = CarPaperReader(server: server, assignments: assignments, profile: profile) { [token] url in
            try await client.get(url, token: token)
        }
        return CarPictureAccess(reader: reader, vehicles: vehicles)
    }

    private func clear() {
        job = nil
        step = nil
        confirming = false
        finished = false
        pending = nil
        maintenance = nil
        hits = nil
        showArchive = false
        rows = nil
        problem = nil
        tags = nil
        search = ""
        chosen = 0
    }

    private func leave() {
        clear()
        token = ""
    }

    private func update(_ tag: CarPaperTag?) {
        guard ready, let server, var map = assignments else { return }
        if let tag {
            guard map.assign(tag, server: server.id, profile: profile) else { problem = CarPaperError.input.rawValue; return }
        } else {
            map.remove(server: server.id, profile: profile)
            chosen = 0
        }
        guard let data = try? JSONEncoder().encode(map) else { problem = CarPaperError.profiles.rawValue; return }
        saved = data
        rows = nil
        problem = nil
    }

    @MainActor private func load(_ request: Job) async {
        guard job == request else { return }
        defer { if job == request { job = nil } }
        guard !locked, let server, let map = assignments, book.loaded, !book.unsaved else { return }
        problem = nil
        step = nil
        let account = profile, registered = vehicles
        let client = CarWebClient()
        let reader = CarPaperReader(server: server, assignments: map, profile: account) { [token] url in
            try await client.get(url, token: token)
        }
        func ensureActive() throws {
            try Task.checkCancellation()
            guard !locked, job == request, account == profile, vehicles == registered, map == assignments,
                  book.loaded, !book.unsaved else { throw CarPaperError.profiles }
        }
        do {
            if request.action == .check {
                hits = nil
                let count = try await reader.check(filter: filter)
                try ensureActive()
                hits = count
                return
            }
            if request.action == .tags {
                tags = nil
                rows = nil
                let options = try await reader.tags()
                try ensureActive()
                tags = options
                chosen = options.first { $0.id == map.selected(server: server.id, profile: account) }?.id ?? 0
                return
            }
            let worker = Task.detached(priority: .userInitiated) {
                try CarPaperIndex.otherIDs(directory: .applicationSupportDirectory, profile: account, registered: registered)
            }
            let other = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: { worker.cancel() }
            try ensureActive()
            let booked = other.union(book.data.paperIDs)
            switch request.action {
            case .tags, .check: break
            case .receipts, .sync:
                let combined = request.action == .sync
                let result = try await reader.inbox(filter: filter, maintenance: combined, booked: booked)
                try ensureActive()
                if !combined { showService = false }
                rows = result
            case .service(let id):
                let draft = try await reader.service(id, booked: booked, now: Date())
                try ensureActive()
                maintenance = draft
            case .review(let id):
                let draft = try await reader.review(id: id, booked: booked, now: Date())
                try ensureActive()
                pending = Proposal(draft: draft)
            case .prices:
                guard selection != .all, !book.loadingPrices, !book.priceLoadFailed else { throw CarPaperError.stale }
                let revision = book.priceRevision
                let query = filter
                finished = false
                let snapshot = try await reader.prices(filter: query, previous: book.priceArchive,
                                                       foreign: other, now: Date()) { current in
                    await MainActor.run { if job == request { step = current } }
                }
                try ensureActive()
                guard filter == query, selection != .all else { throw CarPaperError.stale }
                try book.updatePrices(snapshot, version: revision)
                finished = true
            }
        } catch {
            if job == request && !Task.isCancelled {
                problem = (error as? CarPriceStep.Failure)?.hint ?? (error as? CarPaperError)?.rawValue ??
                    "Verbindung fehlgeschlagen. Bitte Netzwerk und HTTPS-Adresse prüfen."
            }
        }
    }

    var body: some View {
        Form {
            connection.disabled(!ready)
            if let server, let map = assignments, let tags {
                vehicleTags(server, map, tags).disabled(!ready)
            }
            if let server, let rows { receipts(server, rows).disabled(!ready) }
            prices.disabled(!ready)
            if !book.loaded || book.unsaved { Text("Bitte das Fahrtenbuch zuerst sichern.") }
            if locked { Text("Bedienung nur im Stand") }
            if assignments == nil { Text(CarPaperError.profiles.rawValue) }
        }
        .safeAreaInset(edge: .bottom) {
            if job != nil {
                HStack {
                    ProgressView(step?.title ?? "Paperless wird gelesen …")
                    Spacer()
                    Button("Abbrechen") { job = nil }
                }.padding().background(.regularMaterial)
            }
        }
        .navigationTitle("Paperless-ngx")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .task(id: job) { if let job { await load(job) } }
        .onChange(of: address) { _, _ in leave() }
        .onChange(of: token) { _, _ in clear() }
        .onChange(of: profile) { _, _ in leave() }
        .onChange(of: locked) { _, value in if value { leave() } }
        .onChange(of: chosen) { _, _ in rows = nil }
        .onChange(of: filter) { _, _ in rows = nil; finished = false; hits = nil }
        .onChange(of: phase) { _, value in if value == .background { leave() } }
        .onDisappear { if pending == nil && maintenance == nil && !showArchive { leave() } }
        .sheet(item: $maintenance) { item in
            CarServiceForm(book: book, draft: item, pictures: pictures)
        }
        .sheet(item: $pending) { item in
            CarReceiptForm(book: book, preset: item.draft, pictures: pictures).disabled(locked)
        }
        .sheet(isPresented: $showArchive) {
            NavigationStack {
                CarPriceHistory(book: book, pictures: archivePictures)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Schließen") { showArchive = false } }
                    }
            }
        }
        .alert("Paperless-ngx", isPresented: Binding(get: { problem != nil }, set: {
            if !$0 { problem = nil }
        }), presenting: problem) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in Text(message) }
    }

    private var connection: some View {
        Section {
            TextField("HTTPS-Adresse des Servers", text: $address)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("paper-server")
            if !address.isEmpty && server == nil {
                Text("HTTPS-Adresse ohne Zugangsdaten, Suchparameter oder Fragment eingeben.")
                    .foregroundStyle(CarStyle.amber).accessibilityIdentifier("paper-invalid")
            }
            SecureField("API-Token", text: $token)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("paper-token")
            TextField("Belegfilter", text: $filter)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Verbindung prüfen") { job = Job(action: .check) }
                .disabled(server?.check(filter: filter) == nil || !CarWebClient.usable(token) || assignments == nil)
                .accessibilityIdentifier("paper-check")
            if let hits {
                Text("Verbunden · \(hits) Treffer für den Filter vor der Fahrzeugauswahl").foregroundStyle(CarStyle.green)
            }
            Button("Fahrzeug-Tags laden") { job = Job(action: .tags) }
                .disabled(server == nil || !CarWebClient.usable(token) || assignments == nil)
                .accessibilityIdentifier("paper-start")
        } header: {
            if let server { Text("Verbindung · \(server.host)") }
            else { Text("Verbindung") }
        } footer: {
            Text("Prüfe die Adresse vor dem Laden. CAR liest nur auf Anfrage. Der Token bleibt bis zum Verlassen der Ansicht oder dem Wechsel in den Hintergrund im Speicher.")
        }
    }

    @ViewBuilder private func vehicleTags(_ server: CarPaperServer, _ map: CarPaperTags, _ tags: [CarPaperTag]) -> some View {
        let previous = map.selected(server: server.id, profile: profile)
        let selected = tags.first { $0.id == chosen }
        Section {
            if tags.isEmpty { Text("Keine freien Fahrzeug-Tags gefunden.") }
            else {
                if tags.count > 15 { TextField("Tag suchen", text: $search).autocorrectionDisabled() }
                Picker("Fahrzeug-Tag", selection: $chosen) {
                    Text("Bitte wählen").tag(0)
                    ForEach(tags.filter { $0.id == chosen || search.isEmpty || $0.name.localizedStandardContains(search) }) { tag in
                        Text("\(tag.name) · \(String(tag.id))").tag(tag.id)
                    }
                }.pickerStyle(.menu)
            }
            if let selected, chosen != previous {
                Button("Tag für „\(vehicle)“ übernehmen") { update(selected) }
            }
            if previous != nil {
                Button("Zuordnung entfernen", role: .destructive) { update(nil) }
            }
        } header: {
            Text(vehicle)
        } footer: {
            Text("Wähle einen eigenen Tag für dieses Fahrzeug. Die Zuordnung gilt nur auf diesem iPhone und für diesen Server.")
        }
        if selected != nil && previous == chosen {
            Section {
                Button("Belege laden") { job = Job(action: .receipts) }
                    .disabled(server.receipts(tag: chosen, filter: filter, page: 1) == nil)
                Button("Jetzt abgleichen") { job = Job(action: .sync) }
                    .disabled(server.receipts(tag: chosen, filter: filter, page: 1) == nil)
                    .accessibilityIdentifier("paper-sync")
            } header: {
                Text("Wartung und Abgleich")
            } footer: {
                Text("„Belege laden“ prüft den gewählten Tankbelegfilter. „Jetzt abgleichen“ lädt zusätzlich Wartungsbelege mit dem Tag „Wartung“. CAR prüft bis zu 200 Treffer je Filter. Bereits gebuchte und fremde Belege bleiben ausgeblendet.")
            }
        }
    }

    private var archivePictures: CarPictureAccess? {
        guard let server, book.priceArchive?.matches(server: server.id, filter: filter) == true else { return nil }
        return pictures
    }

    private var prices: some View {
        Section {
            Picker("Fahrzeugsorte", selection: $selection) {
                ForEach(FuelSelection.allCases, id: \.self) { item in
                    Text(item == .all ? "Nur gebuchte Tankvorgänge" : item.rawValue).tag(item)
                }
            }
            Button("Alte und neue Belege laden") { confirming = true }
                .accessibilityIdentifier("archive-start")
                .disabled(selection == .all || server?.history(query: filter, page: 1) == nil ||
                          !CarWebClient.usable(token) || assignments == nil || book.loadingPrices || book.priceLoadFailed)
                .confirmationDialog("Preisarchiv für „\(vehicle)“ laden?", isPresented: $confirming, titleVisibility: .visible) {
                    Button("Preise laden") { job = Job(action: .prices) }
                    Button("Abbrechen", role: .cancel) {}
                } message: {
                    Text("CAR liest auch Belege ohne Fahrzeug-Tag. Die neue Auswertung ersetzt das bisherige lokale Preisarchiv. Bei einem anderen Server oder Filter gehen lokale Preiskorrekturen verloren. Das Tankbuch bleibt unverändert.")
                }
            if book.priceArchive != nil {
                if finished { Text("Preise aktualisiert.").foregroundStyle(CarStyle.green) }
                Button("Preisarchiv prüfen (\(book.priceLedger(selection).records.count))") { showArchive = true }
                if archivePictures == nil {
                    Text("Für Bonfotos den zugehörigen Server, Filter und API-Token eingeben.").font(.footnote)
                }
            }
            if book.priceLoadFailed {
                Text("Bitte das lokale Preisarchiv unter „Spritpreise“ prüfen.").foregroundStyle(CarStyle.amber)
            }
        } header: {
            Text("Spritpreise · \(vehicle)")
        } footer: {
            Text("Für den Preisvergleich eine Sorte auswählen. CAR durchsucht den Belegfilter, Kraftstoffnamen und Tankstellen. Belege ohne Tag können Preise liefern. Ordne daher andere Fahrzeug-Tags vorher zu. Eine Tankung entsteht erst über „Belege laden“ und „Speichern“.")
        }
    }

    private func receipts(_ server: CarPaperServer, _ items: CarPaperInbox) -> some View {
        let known = book.data.paperIDs
        let fuel = items.open(false, server: server.id, booked: known)
        let service = items.open(true, server: server.id, booked: known)
        let active = showService && items.maintenance != nil
        let available = active ? service : fuel
        return Section("Belege prüfen") {
            if items.maintenance != nil {
                Picker("Offene Belege", selection: $showService) {
                    Text("Tanken (\(fuel.count))").tag(false)
                    Text("Wartung (\(service.count))").tag(true)
                }.pickerStyle(.segmented)
            }
            if available.isEmpty { Text("Keine neuen Belege für dieses Fahrzeug.") }
            ForEach(available) { row in
                Button { job = Job(action: active ? .service(row.id) : .review(row.id)) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.title ?? "Beleg").lineLimit(2)
                        Text("Nr. \(String(row.id)) · \(String((row.created ?? "Ohne Datum").prefix(10)))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
