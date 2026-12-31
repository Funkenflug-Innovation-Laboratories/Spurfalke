import SwiftUI
import Security

/// App-private vehicle records. The account is an installation identifier,
/// never a VIN, adapter address, or a user's login.
private struct CarVINVault {
    let account: String
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "at.mlautner.spurfalke.ios.car.vehicle-id",
         kSecAttrAccount as String: account,
         kSecAttrSynchronizable as String: false]
    }

    func read() throws -> CarVINRegistry {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return CarVINRegistry() }
        guard status == errSecSuccess, let data = item as? Data else { throw CocoaError(.fileReadNoPermission) }
        return try JSONDecoder().decode(CarVINRegistry.self, from: data)
    }

    func save(_ registry: CarVINRegistry) throws {
        if registry.entries.isEmpty {
            let code = SecItemDelete(query as CFDictionary)
            guard code == errSecSuccess || code == errSecItemNotFound else { throw CocoaError(.fileWriteNoPermission) }
            return
        }
        let fields: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(registry),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let code = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
        if code == errSecItemNotFound {
            let item = query.merging(fields) { _, value in value }
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw CocoaError(.fileWriteNoPermission) }
        } else if code != errSecSuccess { throw CocoaError(.fileWriteNoPermission) }
    }
}

/// All state transitions run on the same main queue as the BLE callbacks.
/// Only Keychain I/O runs on the serial worker. Never publish a complete VIN.
final class CarIdentity: ObservableObject {
    struct Summary {
        let profile: String
        let masked: String
        let suggestedModel: String?
        let seen: Date
        init(_ record: CarVINRegistry.Entry, profile: String) {
            self.profile = profile
            masked = record.vin.masked
            suggestedModel = record.vin.suggestedModel
            seen = record.lastSeen
        }
    }

    private static let worker = DispatchQueue(label: "at.mlautner.spurfalke.car.identification", qos: .userInitiated)
    private let vault: CarVINVault
    private var profile: String { UserDefaults.standard.string(forKey: "activeCar") ?? "" }
    private var pairs: [String: UUID] {
        let ids = (UserDefaults.standard.string(forKey: "carList") ?? "").split(separator: ",").map(String.init)
        let saved = UserDefaults.standard.dictionary(forKey: "carBLEPairs") as? [String: String] ?? [:]
        return saved.filter { $0.key.isEmpty || ids.contains($0.key) }.compactMapValues(UUID.init(uuidString:))
    }

    private var scan = CarVINQuery()
    private var generation = UUID()
    private var pending: CarVIN?
    var maySwitch: (() -> Bool)?
    @Published private(set) var adapter: UUID?
    @Published private(set) var enabled: Bool
    @Published private(set) var automatic: Bool
    @Published private(set) var status = ""
    @Published private(set) var saved: Summary?
    @Published private(set) var awaitingConfirmation: String?
    @Published private(set) var busy = false
    @Published private(set) var unavailable = false

    init() {
        let defaults = UserDefaults.standard
        enabled = defaults.object(forKey: "carReadVIN") as? Bool ?? true
        automatic = defaults.object(forKey: "carAutoProfile") as? Bool ?? true
        let installation = defaults.string(forKey: "carIdentityStore") ?? UUID().uuidString
        defaults.set(installation, forKey: "carIdentityStore")
        vault = CarVINVault(account: installation)
    }

    private func reset() {
        generation = UUID()
        pending = nil
        awaitingConfirmation = nil
        busy = false
        status = ""
        scan.arm(enabled ? adapter : nil)
    }

    var savedAdapter: UUID? { pairs[profile] }

    func forgetAdapter() {
        var associations = pairs
        associations[profile] = nil
        UserDefaults.standard.set(associations.mapValues(\.uuidString), forKey: "carBLEPairs")
    }

    func connected(_ device: UUID) {
        adapter = device
        var associations = pairs
        associations[profile] = device
        UserDefaults.standard.set(associations.mapValues(\.uuidString), forKey: "carBLEPairs")
        reset()
    }

    func disconnected() {
        adapter = nil
        reset()
    }

    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "carReadVIN")
        enabled = on
        reset()
    }

    func setAutomatic(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "carAutoProfile")
        automatic = on
    }

    func request() {
        guard enabled, adapter != nil, !busy else { return }
        reset()
        status = "FIN-Abfrage vorgemerkt"
    }

    func next(at time: TimeInterval) -> String? {
        guard let command = scan.next(at: time) else { return nil }
        status = "FIN wird abgefragt …"
        return command
    }

    func receive(_ buffer: String, from device: UUID) {
        switch scan.receive(buffer, from: device) {
        case .stale: return
        case .invalid: status = "Keine gültige FIN vom Fahrzeug"
        case .valid(let vin): resolve(vin, confirmed: false)
        }
    }

    func confirm() {
        guard let pending, awaitingConfirmation != nil, !busy else { return }
        resolve(pending, confirmed: true)
    }

    func refresh() {
        let id = profile, token = generation, vault = self.vault
        if saved?.profile != id { saved = nil }
        guard !busy else { return }
        Self.worker.async { [weak self] in
            let registry = try? vault.read()
            let preview = registry?.entries[id].map { Summary($0, profile: id) }
            let failed = registry == nil
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token, self.profile == id, !self.busy else { return }
                self.unavailable = failed
                self.saved = preview
            }
        }
    }

    private func resolve(_ vin: CarVIN, confirmed: Bool) {
        guard enabled, let adapter, !busy else { return }
        let id = profile, token = generation, vault = self.vault
        busy = true
        Self.worker.async { [weak self] in
            let records = try? vault.read()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token, self.adapter == adapter,
                      self.enabled, self.profile == id else { return }
                self.busy = false
                self.unavailable = records == nil
                guard var registry = records else { self.status = "FIN nicht lesbar"; return }
                let decision = registry.decision(for: vin, current: id, adapter: adapter, pairs: self.pairs,
                                                 automatic: self.automatic, maySwitch: self.maySwitch?() == true,
                                                 confirmed: confirmed)
                self.pending = nil
                self.awaitingConfirmation = nil
                let owner: String
                switch decision {
                case .assign: owner = id
                case .confirm:
                    self.pending = vin
                    self.awaitingConfirmation = vin.masked
                    self.status = "Mehrere Profile · bitte Zuordnung bestätigen"
                    return
                case .differentVIN: self.status = "Andere FIN gespeichert · Zuordnung prüfen"; return
                case .otherProfile: self.status = "FIN gehört zu einem anderen Fahrzeugprofil"; return
                case .wrongAdapter: self.status = "Zuordnung des Adapters prüfen"; return
                case .blocked: self.status = "Anderes Profil erkannt · erst GPS stoppen und erneut abfragen"; return
                case .select(let target): owner = target
                }
                guard registry.link(vin, profile: owner, now: Date()) else { self.status = "Zuordnung prüfen"; return }
                if owner != id {
                    self.saved = nil
                    UserDefaults.standard.set(owner, forKey: "activeCar")
                }
                self.write(registry, profile: owner, success: owner == id
                    ? "FIN erkannt und im Schlüsselbund gespeichert" : "Fahrzeugprofil automatisch gewählt")
            }
        }
    }

    private func write(_ registry: CarVINRegistry, profile id: String, success: String) {
        busy = true
        let token = generation, vault = self.vault
        Self.worker.async { [weak self] in
            let ok = (try? vault.save(registry)) != nil
            let preview = registry.entries[id].map { Summary($0, profile: id) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token, self.profile == id else { return }
                self.busy = false
                self.unavailable = !ok
                if ok { self.saved = preview }
                self.status = ok ? success : "FIN konnte nicht gespeichert werden"
            }
        }
    }

    func forget() {
        let id = profile
        guard saved?.profile == id, !busy else { return }
        setEnabled(false)
        busy = true
        let token = generation, vault = self.vault
        Self.worker.async { [weak self] in
            let ok: Bool
            do {
                var registry = try vault.read()
                registry.forget(id)
                try vault.save(registry)
                ok = true
            } catch { ok = false }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token, self.profile == id else { return }
                self.busy = false
                if ok { self.saved = nil }
                self.unavailable = !ok
                self.status = ok ? "FIN entfernt · Abfrage aus" : "FIN konnte nicht entfernt werden"
            }
        }
    }
}

struct CarVINToggle: View {
    @EnvironmentObject private var identity: CarIdentity
    var body: some View {
        Toggle("FIN automatisch lesen und speichern", isOn: Binding(
            get: { identity.enabled }, set: identity.setEnabled))
            .accessibilityIdentifier("vin-read")
            .disabled(identity.busy)
    }
}

struct CarIdentityPanel: View {
    @AppStorage("name") private var name = ""
    @EnvironmentObject private var adapter: CarAdapter
    @EnvironmentObject private var identity: CarIdentity
    @State private var removing = false

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 5) {
                Text(identity.saved?.masked ?? (identity.unavailable ? "FIN nicht lesbar" : "Noch keine FIN"))
                    .font(.system(.headline, design: .monospaced)).accessibilityIdentifier("vin-mask")
                if let record = identity.saved {
                    Text("Zuletzt erkannt am \(record.seen.formatted(date: .numeric, time: .shortened))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if identity.busy {
                ProgressView("Prüfe Zuordnung …")
            } else if !identity.status.isEmpty {
                Text(identity.status).font(.subheadline)
                    .foregroundStyle(identity.unavailable ? Color.orange : CarStyle.blue)
                    .accessibilityIdentifier("vin-status")
            } else {
                Text(!identity.enabled ? "FIN-Abfrage aus" : adapter.savedDevice == nil && !adapter.engaged ? "Kein OBD-Adapter verbunden" : adapter.status)
                    .foregroundStyle(.secondary)
            }
            CarVINToggle()
            Toggle("Bekanntes Profil automatisch wählen", isOn: Binding(
                get: { identity.automatic }, set: identity.setAutomatic))
                .disabled(!identity.enabled || identity.busy).accessibilityIdentifier("vin-auto")
            if let mask = identity.awaitingConfirmation {
                Button("\(mask) zuordnen") { identity.confirm() }
                    .disabled(identity.busy).accessibilityIdentifier("vin-confirm")
            }
            if identity.adapter != nil || adapter.savedDevice != nil {
                Button("FIN jetzt abfragen") {
                    if identity.adapter != nil { identity.request() }
                    else { adapter.testSaved() }
                }
                    .disabled(!identity.enabled || identity.busy || (identity.adapter == nil && adapter.engaged))
                    .accessibilityIdentifier("vin-request")
            }
            if identity.adapter == nil {
                NavigationLink("OBD-Adapter wählen") { CarSensors(adapter: adapter) }
            }
            if identity.saved != nil {
                Button("FIN löschen und Abfrage ausschalten", role: .destructive) { removing = true }
                    .disabled(identity.busy).accessibilityIdentifier("vin-forget")
            }
        } header: {
            Text(name.isEmpty ? "Mein Auto" : name)
        } footer: {
            Text("Die FIN bleibt im Schlüsselbund dieses iPhones. Bei mehreren Fahrzeugen am selben Adapter bestätigst du die erste Zuordnung. Das Profil wechselt nur bei gestopptem GPS. Die Schalter gelten für alle Fahrzeuge.")
        }
        .alert("FIN dieses Profils entfernen?", isPresented: $removing) {
            Button("Entfernen", role: .destructive) { identity.forget() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Die automatische Abfrage wird für alle Fahrzeuge ausgeschaltet. Gespeicherte FIN anderer Profile bleiben erhalten.")
        }
    }
}
