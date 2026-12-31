import SwiftUI

private extension CarWebClient {
    func dawarich(_ service: CarDawarich, token: String, locations: Data? = nil) async throws -> Data {
        guard Self.usable(token) else { throw CarDawarichError.access }
        let url = locations == nil ? service.userURL : service.pointsURL
        let session = transientSession()
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let locations {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = locations
        }
        try Task.checkCancellation()
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == url else { throw CarDawarichError.transport }
        if http.statusCode == 401 || http.statusCode == 403 { throw CarDawarichError.access }
        guard (200...299).contains(http.statusCode), http.expectedContentLength <= 1024 * 1024 else {
            throw CarDawarichError.transport
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1024 * 1024 else { throw CarDawarichError.answer }
            if data.count.isMultiple(of: 4096) { try Task.checkCancellation() }
            data.append(byte)
        }
        return data
    }
}

struct CarDawarichView: View {
    private struct Job: Equatable {
        enum Action: Equatable { case check, prepare(UUID), send }
        let action: Action
        let id = UUID()
    }
    @ObservedObject var book: Logbook
    @Environment(\.scenePhase) private var phase
    @Environment(\.carPaperLocked) private var locked
    @AppStorage("activeCar", store: .standard) private var profile = ""
    @AppStorage("dawarich-installation", store: .standard) private var device = ""
    @AppStorage("dawarich-vehicle") private var vehicle = ""
    @AppStorage("name") private var name = ""
    @State private var address = ""
    @State private var key = ""
    @State private var account: String?
    @State private var route: CarDawarich.Route?
    @State private var progress = CarDawarich.Progress()
    @State private var job: Job?
    @State private var question = false
    @State private var error: String?

    private var service: CarDawarich? { CarHTTPSAddress(address).map { CarDawarich(address: $0) } }
    private var tracker: String? {
        guard let a = UUID(uuidString: device), let b = UUID(uuidString: vehicle) else { return nil }
        return CarDawarich.tracker(device: a, vehicle: b)
    }
    private var ready: Bool { book.loaded && !book.unsaved && !locked && phase == .active }
    private var selected: Trip? {
        guard let route else { return nil }
        return book.data.trips.first { route.matches($0) }
    }
    private var vehicleName: String { name.isEmpty ? "Mein Auto" : name }

    private func reset() {
        job = nil
        route = nil
        progress = CarDawarich.Progress()
        question = false
        error = nil
    }
    private func leave() {
        reset()
        account = nil
        key = ""
    }

    @MainActor private func run(_ request: Job) async {
        guard job == request else { return }
        defer { if job == request { job = nil } }
        guard ready, let service, CarWebClient.usable(key) else { return }
        let current = profile, token = key
        let client = CarWebClient()
        let directory = URL.applicationSupportDirectory
        error = nil

        func valid() -> Bool {
            !Task.isCancelled && ready && profile == current && job == request && token == key &&
                self.service?.address.id == service.address.id
        }
        do {
            switch request.action {
            case .check:
                account = nil
                route = nil
                let data = try await client.dawarich(service, token: token)
                guard valid() else { return }
                let identity = try service.account(data)
                if UUID(uuidString: device) == nil { device = UUID().uuidString }
                if UUID(uuidString: vehicle) == nil { vehicle = UUID().uuidString }
                account = identity
            case .prepare(let id):
                guard let account, let tracker, let trip = book.data.trips.first(where: { $0.id == id })
                else { throw CarDawarichError.changed }
                let storage = book.store
                let task = Task.detached(priority: .userInitiated) {
                    try CarDawarich.Route(trip: trip, store: storage, tracker: tracker, account: account)
                }
                let item = try await withTaskCancellationHandler {
                    try await task.value
                } onCancel: { task.cancel() }
                guard valid(), book.data.trips.contains(where: { item.matches($0) }) else { return }
                progress = try CarDawarich.Checkpoint(directory: directory, route: item).load()
                route = item
            case .send:
                guard let route, let account, selected != nil, route.tracker == tracker else {
                    throw CarDawarichError.changed
                }
                let response = try await client.dawarich(service, token: token)
                guard valid(), try service.account(response) == account else { throw CarDawarichError.account }
                let result = try await CarDawarich.deliver(route, from: progress, directory: directory, active: {
                    await MainActor.run { valid() && self.route?.scope == route.scope && selected != nil }
                }, send: { payload in
                    try await client.dawarich(service, token: token, locations: payload)
                }, updated: { status in
                    await MainActor.run { if valid() { progress = status } }
                })
                if valid() { progress = result }
            }
        } catch {
            guard valid() else { return }
            if request.action == .send, let route {
                if let saved = try? CarDawarich.Checkpoint(directory: directory, route: route).load() {
                    progress = saved
                } else { self.route = nil }
            }
            if let issue = error as? CarDawarichError { self.error = issue.rawValue }
            else if request.action == .send { self.error = CarDawarichError.transport.rawValue }
            else if request.action == .check { self.error = "Verbindung fehlgeschlagen. Bitte Server und Schlüssel prüfen." }
            else { self.error = CarDawarichError.route.rawValue }
        }
    }

    var body: some View {
        List {
            connection.disabled(job != nil || !ready)
            if let error { Text(error).foregroundStyle(CarStyle.amber) }
            if let job {
                HStack {
                    ProgressView(job.action == .send ? "\(progress.count) Punkte bestätigt" : "Wird geprüft …")
                    Spacer()
                    Button("Abbrechen") {
                        reset()
                        if job.action == .send {
                            error = "Versand abgebrochen. Bereits übertragene Punkte können auf dem Server liegen. Vor dem Fortsetzen die Fahrt erneut prüfen."
                        }
                    }
                }
            }
            if let route, let trip = selected, let service {
                review(trip, route, service).disabled(job != nil || !ready)
            } else if account != nil {
                trips.disabled(job != nil || !ready)
            }
        }
        .navigationTitle("Dawarich").navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .task(id: job) { if let job { await run(job) } }
        .onChange(of: address) { _, _ in leave() }
        .onChange(of: key) { _, _ in reset(); account = nil }
        .onChange(of: profile) { _, _ in leave() }
        .onChange(of: locked) { _, value in if value { leave() } }
        .onChange(of: phase) { _, value in if value == .background { leave() } }
        .onDisappear { leave() }
    }

    private var connection: some View {
        Section {
            TextField("HTTPS-Adresse des Servers", text: $address)
                .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                .accessibilityIdentifier("dawarich-address")
            SecureField("API-Schlüssel", text: $key)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Verbindung prüfen") { job = Job(action: .check) }
                .disabled(service == nil || !CarWebClient.usable(key))
                .accessibilityIdentifier("dawarich-check")
            if account != nil, let tracker {
                Text("Verbunden · Der Verbindungstest sendet keine GPS-Punkte.").foregroundStyle(CarStyle.green)
                LabeledContent("Fahrzeugkennung", value: tracker)
            }
        } header: {
            Text(vehicleName)
        } footer: {
            Text("Prüfe die Adresse vor dem Verbinden. CAR sendet erst nach deiner Bestätigung die GPS-Spur einer abgeschlossenen Fahrt. Der Schlüssel bleibt nur bis zum Verlassen der Ansicht oder dem Wechsel in den Hintergrund im Speicher.")
        }
    }

    private var trips: some View {
        let options = book.data.trips.filter { $0.sampleArchive != nil }
        return Section("Fahrt zum Prüfen auswählen") {
            if options.isEmpty { Text("Keine abgeschlossene Fahrt mit Messreihe vorhanden.") }
            ForEach(options) { trip in
                Button { job = Job(action: .prepare(trip.id)) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(trip.start.formatted(date: .numeric, time: .shortened))
                        Text("\(trip.purposeTitle) · \(quantity(trip.metres / 1000, 2, " km"))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func review(_ trip: Trip, _ route: CarDawarich.Route, _ service: CarDawarich) -> some View {
        let remaining = route.points.count - progress.count
        let date = trip.start.formatted(date: .numeric, time: .shortened)
        let destination = service.address.url.absoluteString
        return Section {
            LabeledContent("Fahrt", value: date)
            LabeledContent("Zweck", value: trip.purposeTitle)
            LabeledContent("Zielserver", value: destination)
            LabeledContent("Bestätigte GPS-Punkte", value: "\(progress.count) von \(route.points.count)")
            if let last = progress.last {
                LabeledContent("Letzte Bestätigung", value: last.formatted(date: .numeric, time: .shortened))
            }
            if progress.uncertain > 0 {
                Text("Für \(progress.uncertain) Punkte fehlt die Bestätigung. Sie können schon angekommen sein. Bitte vor einem erneuten Versand in Dawarich prüfen.")
                    .foregroundStyle(CarStyle.amber)
            }
            if remaining > 0 {
                Button("\(remaining) GPS-Punkte senden") { question = true }
                    .accessibilityIdentifier("dawarich-send")
                    .confirmationDialog("GPS-Spur an \(destination) senden?", isPresented: $question, titleVisibility: .visible) {
                        Button(progress.uncertain > 0 ? "Erneut senden" : "Jetzt senden") { job = Job(action: .send) }
                        Button("Abbrechen", role: .cancel) {}
                    } message: {
                        Text("\(trip.purposeTitle) · \(date) · \(vehicleName). Du überträgst \(remaining) genaue Positionen mit Uhrzeiten, Geschwindigkeit, verfügbarer Genauigkeit und Fahrzeugkennung. Daraus können private Orte erkennbar sein.")
                    }
            } else { Text("Alle Punkte bestätigt.").foregroundStyle(CarStyle.green) }
            Button("Andere Fahrt wählen") { reset() }
        } header: {
            Text("Übertragung prüfen")
        } footer: {
            Text("CAR sendet keine FIN, Notizen oder OBD-Werte. Bei geteilten oder verbundenen Fahrten können einzelne Strecken schon auf dem Server liegen. Das Löschen der Fahrt auf dem iPhone entfernt dort keine Punkte.")
        }
    }
}
