import SwiftUI
import CoreBluetooth

final class AdapterSearch: NSObject, ObservableObject, CBCentralManagerDelegate {
    private var central: CBCentralManager?
    private var timeout: DispatchWorkItem?
    @Published private(set) var scanning = false
    @Published private(set) var status = "Suche nur auf Anfrage"
    @Published private(set) var names = Set<String>()

    func search() {
        guard !scanning else { return }
        names.removeAll()
        scanning = true
        status = "Bluetooth wird vorbereitet …"
        if let central { centralManagerDidUpdateState(central) }
        else { central = CBCentralManager(delegate: self, queue: .main) }
    }

    func stop() {
        guard scanning else { return }
        timeout?.cancel()
        scanning = false
        if central?.isScanning == true { central?.stopScan() }
        status = names.isEmpty ? "Kein passender BLE-Name gefunden" : "Suche beendet"
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard scanning else { return }
        if central.state == .unknown || central.state == .resetting { return }
        guard central.state == .poweredOn else {
            stop()
            status = "Bluetooth und Freigabe prüfen"
            return
        }
        central.scanForPeripherals(withServices: nil)
        status = "Suche 10 Sekunden …"
        timeout?.cancel()
        let deadline = DispatchWorkItem { [weak self] in self?.stop() }
        timeout = deadline
        DispatchQueue.main.asyncAfter(deadline: .now()+10, execute: deadline)
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String : Any], rssi RSSI: NSNumber) {
        guard scanning else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? ""
        if ["obd","vlink","vgate","elm327","icar"].contains(where: { name.lowercased().contains($0) }) {
            names.insert(name)
        }
    }
}

struct AdapterView: View {
    @StateObject private var ble = AdapterSearch()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            Form {
                Section("Bluetooth Low Energy") {
                    Button(ble.scanning ? "Suche stoppen" : "Adapter in der Nähe suchen") {
                        if ble.scanning { ble.stop() } else { ble.search() }
                    }
                    Text(ble.status)
                    ForEach(ble.names.sorted(), id: \.self) { Text($0) }
                    Text("Die Suche filtert nach Gerätenamen. Ein Treffer bestätigt keine OBD-Verbindung. Dieser Prototyp sendet keine Fahrzeugbefehle.").font(.footnote)
                }
            }.navigationTitle("Adapter")
        }
        .onDisappear { ble.stop() }
        .onChange(of: phase) { _, next in if next == .background { ble.stop() } }
    }
}
