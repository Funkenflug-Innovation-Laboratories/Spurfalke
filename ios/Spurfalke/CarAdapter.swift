import CoreBluetooth
import SwiftUI
import Charts

/// One ELM request at a time. Only known serial services and Mode 01/03/09 reads.
final class CarAdapter: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private static let serial = [
        ("FFF0", "FFF1", "FFF2"),
        ("FFE0", "FFE1", "FFE1"),
        ("18F0", "2AF0", "2AF1"),
        ("6E400001-B5A3-F393-E0A9-E50E24DCCA9E", "6E400003-B5A3-F393-E0A9-E50E24DCCA9E", "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")
    ].map { (CBUUID(string: $0.0), CBUUID(string: $0.1), CBUUID(string: $0.2)) }
    private var central: CBCentralManager?
    private var device: CBPeripheral?
    private var rx: CBCharacteristic?, tx: CBCharacteristic?
    private var deadline: DispatchWorkItem?
    private var setup = [String](), request = "", buffer = ""
    private var supported = Set<Int>()
    private var plan: CarSensorPlan?
    let identity = CarIdentity()
    private var warnings = CarSensorWarnings()
    var pollExtras = true
    var exploring = false
    var onSpeed: ((Double, Date) -> Void)?
    private var codec = OBDCodec()
    private var lastSample: TimeInterval?
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
    @Published private(set) var faultScan = CarFaultScan.closed
    private(set) var history = SensorHistory()
    private var activeRegen: [String: (since: Date, last: Date)] = [:]
    @Published private(set) var status = "Nicht verbunden"
    @Published private(set) var scanning = false
    @Published private(set) var devices = [CBPeripheral]()
    @Published private(set) var connected = false
    @Published private(set) var observed = Set<Int>()
    @Published private(set) var regen = [String: String]()

    func controlsLocked(_ enabled: Bool, gps: Fix?, now: Date = Date()) -> Bool {
        guard enabled else { return false }
        return CarOdometer.locked(enabled, obd: history.snapshot(at: now, live: true)[13], gps: gps, now: now)
    }

    func readFaults() {
        faultScan = .start(lastSample: lastSample, now: uptime)
    }
    func closeFaults() { faultScan = .closed }

    func nextWarning(_ limits: CarSensorLimits) -> CarSensorLimits.Warning? {
        guard connected, limits.coolant > 0 || limits.decivolts > 0 else { return nil }
        return warnings.next(limits: limits, values: history.snapshot(at: Date(), live: true), at: uptime)
    }

    @Published private(set) var savedDevice: UUID?
    @Published private(set) var session = CarOBDSession()
    private var power = CarOBDSession.Power()
    private var monitorsBattery = false
    private var pendingVIN: (device: UUID, until: TimeInterval)?
    var engaged: Bool { session.engaged || connected }
    var plugged: Bool {
        let state = UIDevice.current.batteryState
        return state == .charging || state == .full
    }
    var bluetoothState: String {
        switch CBManager.authorization {
        case .denied, .restricted: return "Freigabe fehlt"
        case .notDetermined: return "Noch keine Freigabe"
        default: break
        }
        switch central?.state {
        case .poweredOn: return "Eingeschaltet"
        case .poweredOff: return "Ausgeschaltet"
        case .unsupported: return "Nicht verfügbar"
        default: return "Freigegeben"
        }
    }

    override init() {
        super.init()
        savedDevice = identity.savedAdapter
    }

    func profileChanged() {
        let next = identity.savedAdapter
        if session.target != next || scanning { suspend() }
        devices = []
        savedDevice = next
        clearReadings()
        if !connected { identity.disconnected() }
        identity.refresh()
    }

    func update(gps: Bool, recording: Bool, guided: Bool, fix: Date?) {
        if !UIDevice.current.isBatteryMonitoringEnabled {
            UIDevice.current.isBatteryMonitoringEnabled = true
            monitorsBattery = true
        }
        let now = Date()
        power = .init(gps: gps, plugged: plugged, recording: recording, guided: guided,
                      fixAge: fix.map { now.timeIntervalSince($0) },
                      rpm: connected ? history.snapshot(at: now, live: true)[0x0C] : nil)
        reconcile()
    }

    private func reconcile() {
        guard !scanning, session.phase != .stopped || !power.gps else { return }
        var next = session
        let action = next.tick(at: uptime, saved: savedDevice, power: power)
        let previous = session.phase
        if session != next { session = next }
        switch action {
        case .open:
            guard session.testUntil != nil || CBManager.authorization == .allowedAlways else {
                disconnect("Bluetooth-Freigabe prüfen")
                return
            }
            open()
        case .close:
            closeTransport()
            status = "OBD aus"
        case .none: break
        }
        if case .waitingForPower = next.phase {
            if previous != next.phase { status = "OBD · Ladekabel, Fahrt oder 5-Minuten-Test" }
        } else if previous == .waitingForPower && next.phase == .idle {
            status = "Nicht verbunden"
        }
    }

    func testSaved() {
        guard let id = savedDevice else { return }
        beginTest(id)
    }

    private func beginTest(_ id: UUID) {
        stopSearch()
        if session.target != id && engaged { closeTransport() }
        session.test(id, at: uptime)
        reconcile()
    }

    func forgetAdapter() {
        disconnect()
        identity.forgetAdapter()
        savedDevice = nil
        devices = []
    }

    func search() {
        disconnect()
        devices.removeAll()
        scanning = true
        status = "Bluetooth wird vorbereitet …"
        central = CBCentralManager(delegate: self, queue: .main)
        timeout(15)
    }

    func stopSearch() {
        guard scanning else { return }
        deadline?.cancel()
        if central?.state == .poweredOn, central?.isScanning == true { central?.stopScan() }
        scanning = false
        status = devices.isEmpty ? "Kein BLE-Adapter gefunden" : "Adapter auswählen"
    }

    func connect(_ peripheral: CBPeripheral) {
        guard device == nil, central?.state == .poweredOn,
              devices.contains(where: { $0 === peripheral }) else { return }
        beginTest(peripheral.identifier)
    }

    private func open() {
        status = "Bereite Bluetooth vor …"
        timeout(12)
        if let central { centralManagerDidUpdateState(central) }
        else { central = CBCentralManager(delegate: self, queue: .main) }
    }

    private func attach(_ id: UUID, using central: CBCentralManager) {
        guard session.phase == .opening, session.target == id, device == nil else { return }
        let match = devices.first { $0.identifier == id } ?? central.retrievePeripherals(withIdentifiers: [id]).first
        guard let peripheral = match, peripheral.identifier == id else {
            disconnect("Adapter unbekannt · bitte erneut auswählen")
            return
        }
        devices.removeAll()
        device = peripheral
        peripheral.delegate = self
        status = "Verbinde mit \(peripheral.name ?? "Adapter") …"
        central.connect(peripheral)
        timeout(12)
    }

    func suspend() {
        session.suspend()
        power = .init()
        closeTransport()
        status = "Nicht verbunden"
        if monitorsBattery {
            UIDevice.current.isBatteryMonitoringEnabled = false
            monitorsBattery = false
        }
    }

    func disconnect(_ reason: String = "Nicht verbunden") {
        session.stop()
        closeTransport()
        status = reason
    }

    private func retry(_ reason: String) {
        guard let target = session.target, let delay = session.failed(target, at: uptime) else { return }
        closeTransport()
        status = reason + " · Neuer Versuch in \(delay) s"
    }

    private func closeTransport() {
        stopSearch()
        deadline?.cancel()
        deadline = nil
        if let device {
            device.delegate = nil
            if central?.state == .poweredOn { central?.cancelPeripheralConnection(device) }
        }
        central?.delegate = nil
        central = nil
        devices = []
        device = nil
        rx = nil
        tx = nil
        connected = false
        buffer = ""
        request = ""
        plan = nil
        setup = []
        codec = OBDCodec()
        identity.disconnected()
        supported = []
        clearReadings()
    }

    func clearReadings() {
        lastSample = nil
        faultScan.disconnected()
        history = SensorHistory()
        observed = []
        warnings = CarSensorWarnings()
        activeRegen = [:]
        regen = [:]
    }
    private func timeout(_ seconds: Double) {
        deadline?.cancel()
        let task = DispatchWorkItem { [weak self] in
            if self?.scanning == true { self?.stopSearch() }
            else { self?.retry("Zeitüberschreitung am Adapter") }
        }
        deadline = task
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: task)
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central else { return }
        switch central.state {
        case .unknown: return
        case .poweredOn: break
        case .resetting, .poweredOff:
            if engaged { retry("Bluetooth ist aus oder startet neu") }
            else { disconnect("Bluetooth einschalten") }
            return
        case .unauthorized: disconnect("Bluetooth-Freigabe fehlt"); return
        default: disconnect("Bluetooth LE nicht verfügbar"); return
        }
        if scanning {
            guard !central.isScanning else { return }
            status = "Suche 10 Sekunden …"
            central.scanForPeripherals(withServices: nil)
            timeout(10)
        } else if let id = session.target { attach(id, using: central) }
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard central === self.central, scanning, !devices.contains(where: { $0.identifier == peripheral.identifier }) else { return }
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? "").lowercased()
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        if ["obd","vlink","vgate","elm327","icar"].contains(where: name.contains)
            || Self.serial.contains(where: { services.contains($0.0) }) {
            if name == "ios-vlink" { devices.insert(peripheral, at: 0) }
            else { devices.append(peripheral) }
        }
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === self.central, peripheral === device else { return }
        connected = true
        status = "Bluetooth verbunden · prüfe Dienste"
        timeout(12)
        peripheral.discoverServices(Self.serial.map { $0.0 })
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if central === self.central, peripheral === device { retry("Verbindung fehlgeschlagen") }
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if central === self.central, peripheral === device { retry("Adapter getrennt") }
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === device else { return }
        guard error == nil else { retry("Dienstabfrage fehlgeschlagen"); return }
        for (service, input, output) in Self.serial {
            if let port = peripheral.services?.first(where: { $0.uuid == service }) {
                peripheral.discoverCharacteristics([input, output], for: port)
                return
            }
        }
        disconnect("Kein unterstützter BLE-Seriell-Dienst")
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === device else { return }
        guard error == nil else { retry("Schnittstelle nicht lesbar"); return }
        guard let pair = Self.serial.first(where: { $0.0 == service.uuid }),
              let input = service.characteristics?.first(where: { $0.uuid == pair.1 }),
              let output = service.characteristics?.first(where: { $0.uuid == pair.2 }),
              input.properties.contains(.notify) || input.properties.contains(.indicate),
              output.properties.contains(.write) || output.properties.contains(.writeWithoutResponse)
        else { disconnect("Keine passende Schreib- und Leseschnittstelle"); return }
        rx = input
        tx = output
        peripheral.setNotifyValue(true, for: input)
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === device, characteristic === rx else { return }
        guard characteristic.isNotifying, error == nil else { retry("Empfang nicht verfügbar"); return }
        setup = ["ATE0", "ATL0", "ATS0", "ATH0", "ATSP0", "0100"]
        status = "Prüfe ELM327 …"
        sendNext()
    }
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === device, characteristic === tx, error != nil else { return }
        retry("Übertragung fehlgeschlagen")
    }
    private func sendNext() {
        guard let device, let tx else { return }
        if !setup.isEmpty { request = setup.removeFirst() }
        else if case .queued = faultScan, let command = faultScan.nextRequest(at: uptime) {
            request = command
        } else if (pendingVIN?.device != device.identifier || uptime >= (pendingVIN?.until ?? 0)),
                  let command = identity.next(at: uptime) {
            // A silent Mode 09 request must not starve normal polling after a reconnect.
            pendingVIN = (device.identifier, uptime + 60)
            request = command
        } else {
            guard plan != nil else { retry("Keine unterstützten Messwerte gemeldet"); return }
            let next = plan?.next(at: uptime, includeExtras: pollExtras || exploring)
            guard plan?.lostContact != true else { retry("Keine aktuellen ECU-Daten"); return }
            guard let pid = next else {
                request = ""
                let retry = DispatchWorkItem { [weak self] in self?.sendNext() }
                deadline = retry
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: retry)
                return
            }
            request = String(format: "01%02X", pid)
        }
        buffer = ""
        device.writeValue(Data((request + "\r").utf8), for: tx,
                          type: tx.properties.contains(.write) ? .withResponse : .withoutResponse)
        timeout(request == "0100" ? 15 : request == CarFaults.request ? 8 : 6)
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === device, characteristic === rx, !request.isEmpty,
              let bytes = characteristic.value, error == nil else { return }
        buffer += String(decoding: bytes, as: UTF8.self)
        guard buffer.count < 8192 else { disconnect("Ungültige Adapterantwort"); return }
        guard buffer.contains(">") else { return }
        deadline?.cancel()
        if request.hasPrefix("AT") {
            guard buffer.uppercased().contains("OK") else { retry("ELM327 antwortet nicht wie erwartet"); return }
            if request == "ATSP0" { status = "Adapter antwortet · prüfe Fahrzeug" }
        } else if request == CarFaults.request {
            faultScan.receive(buffer, at: uptime)
        } else if request == CarVINQuery.request {
            pendingVIN = nil
            identity.receive(buffer, from: peripheral.identifier)
            buffer = ""
        } else if request.hasPrefix("01"), let pid = Int(request.suffix(2), radix: 16) {
            if pid % 32 == 0 {
                supported.formUnion(OBDCodec.supported(buffer, base: pid))
                if supported.contains(pid + 32) && pid < 0xA0 {
                    setup.append(String(format: "01%02X", pid + 32))
                } else {
                    codec.expect(supported)
                    for key in [0x4F, 0x50] where supported.contains(key) { setup.append(String(format: "01%02X", key)) }
                    plan = CarSensorPlan(supported: supported)
                    if plan != nil {
                        identity.connected(peripheral.identifier)
                        savedDevice = identity.savedAdapter
                        status = "Fahrzeug erkannt · warte auf Messwerte"
                    }
                }
            } else if pid == 0x8B {
                if let payload = OBDCodec.payloads(buffer, pid: pid).first, payload.count == 7 {
                    for (name, bit): (String, UInt8) in [("DPF", 1), ("NOₓ-Kat", 4)] where payload[0] & bit != 0 {
                        regeneration(name, active: payload[1] & bit != 0, at: Date())
                    }
                    received(pid, valid: true)
                } else { received(pid, valid: false) }
            } else if let value = codec.decode(buffer, pid: pid) {
                received(pid, valid: true)
                let at = Date()
                history.add(value, pid: pid, time: at)
                if pid == 0x0D { onSpeed?(value, at) }
                if !observed.contains(pid) { observed.insert(pid) }
            } else if pid != 0x4F && pid != 0x50 { received(pid, valid: false) }
        }
        sendNext()
    }
    private func received(_ pid: Int, valid: Bool) {
        let now = uptime
        if valid {
            lastSample = now
            if session.phase == .opening, let device {
                session.received(from: device.identifier)
                status = "OBD verbunden · \(device.name ?? "Adapter")"
            }
        }
        plan?.finished(pid, received: valid, at: now)
    }
    private func regeneration(_ name: String, active: Bool, at now: Date) {
        let last = activeRegen[name].flatMap { now.timeIntervalSince($0.last) <= 8 ? $0.since : nil }
        if active {
            let since = last ?? now
            activeRegen[name] = (since, now)
            regen[name] = "\(name) regeneriert · ≥ \(durationLabel(now.timeIntervalSince(since)))"
        } else {
            activeRegen[name] = nil
            if last != nil {
                regen[name] = "\(name) · Regeneration beendet"
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                    if self?.activeRegen[name] == nil { self?.regen[name] = nil }
                }
            }
        }
    }
    func banners(_ now: Date) -> [String] {
        regen.keys.sorted().compactMap { key in
            if let entry = activeRegen[key], now.timeIntervalSince(entry.last) > 8 { return nil }
            return regen[key]
        }
    }
}

struct CarSensors: View {
    @ObservedObject var adapter: CarAdapter
    @EnvironmentObject private var identity: CarIdentity
    @AppStorage("sensorOrder") private var order = ""
    private var ids: [Int] {
        let first = order.split(separator: ",").compactMap { Int($0) }
        let defaults = [0x2F,0x5C,0x5E,0x0D,0x0C,0x05,0x42,0x0B,0x33]
        var seen = Set<Int>()
        return (first + defaults + adapter.observed.sorted()).filter { seen.insert($0).inserted }
    }
    var body: some View {
        List {
            Section {
                Text(adapter.status).foregroundStyle(.secondary)
                CarFaultButton(title: "Fehlercodes")
                CarConnectionActions(adapter: adapter)
                if !adapter.engaged {
                    Button(adapter.scanning ? "Suche stoppen" : "Adapter in der Nähe suchen") {
                        if adapter.scanning { adapter.stopSearch() } else { adapter.search() }
                    }
                    ForEach(adapter.devices, id: \.identifier) { device in
                        Button("Verbinden · \(device.name ?? "BLE") · \(device.identifier.uuidString.prefix(4))") {
                            adapter.connect(device)
                        }
                    }
                }
            } header: { Text("OBD · Bluetooth LE") } footer: {
                Text("Nur einen eigenen ELM327-Adapter wählen. Die Auswahl startet fünf Minuten Testbetrieb. CAR merkt sich den Adapter bei erfolgreicher Einrichtung für das aktuelle Fahrzeug. Bluetooth Classic wird nicht unterstützt.")
            }
            Section {
                CarVINToggle()
                if !identity.status.isEmpty { Text(identity.status).font(.footnote) }
            } footer: {
                Text("Die FIN bleibt im Schlüsselbund dieses iPhones. Unter „Modell und Tankvolumen“ kannst du die Zuordnung prüfen oder löschen.")
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let v = adapter.history.snapshot(at: context.date, live: true)
                VStack(alignment: .leading) {
                    ForEach(adapter.banners(context.date), id: \.self) { Text($0).foregroundStyle(.orange) }
                    LabeledContent("Verbrauch · Minute", value: quantity(v[0x5E].map { $0 / 60 }, 3, " l/min"))
                    LabeledContent("Turbo · Ladedruck", value: quantity(v[11].flatMap { p in v[51].map { (p - $0) / 100 } }, 2, " bar"))
                }
            }
            Section("Live-Sensoren · 60 Sekunden") {
                ForEach(ids, id: \.self) { id in
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let signal = OBDCodec.signals[id]
                        let samples = adapter.history.recent(id, at: context.date)
                        let value = adapter.history.snapshot(at: context.date, live: true)[id]
                        VStack {
                            LabeledContent(signal?.name ?? "Sensor", value: quantity(value, signal?.digits ?? 1, " " + (signal?.unit ?? "")))
                            if samples.count > 1 {
                                Chart(samples, id: \.time) { point in
                                    LineMark(x: .value("Zeit", point.time), y: .value("Wert", point.value))
                                }.chartXAxis(.hidden).frame(height: 52)
                            }
                        }
                    }
                }.onMove { from, to in
                    var updated = ids
                    updated.move(fromOffsets: from, toOffset: to)
                    order = updated.map(String.init).joined(separator: ",")
                }
            }
        }.navigationTitle("Fahrzeug").toolbar { EditButton() }
        .overlay(alignment: .bottom) { CarSensorNotice() }
        .onAppear { adapter.exploring = true }
        .onDisappear { adapter.exploring = false; adapter.stopSearch() }
    }
}
