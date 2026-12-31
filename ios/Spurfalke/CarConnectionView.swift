import CoreLocation
import SwiftUI

struct CarConnectionActions: View {
    @ObservedObject var adapter: CarAdapter
    @State private var removing = false

    var body: some View {
        if let end = adapter.session.testUntil {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let seconds = max(0, Int(ceil(end - ProcessInfo.processInfo.systemUptime)))
                LabeledContent("Test verbleibend", value: String(format: "%d:%02d min", seconds / 60, seconds % 60))
                    .monospacedDigit().accessibilityIdentifier("obd-test-time")
            }
        }
        if let id = adapter.savedDevice {
            LabeledContent("Ausgewählt", value: "BLE · " + id.uuidString.prefix(4))
                .accessibilityIdentifier("obd-selected")
            if !adapter.scanning && (!adapter.engaged || adapter.session.target == id) {
                Button("5 Minuten testen") { adapter.testSaved() }.accessibilityIdentifier("obd-test")
            }
        }
        if adapter.engaged {
            Button("Trennen", role: .destructive) { adapter.disconnect() }
        }
        if adapter.savedDevice != nil && !adapter.scanning {
            Button("Adapter vergessen", role: .destructive) { removing = true }
                .alert("Adapter für dieses Fahrzeug vergessen?", isPresented: $removing) {
                    Button("Vergessen", role: .destructive) { adapter.forgetAdapter() }
                    Button("Abbrechen", role: .cancel) {}
                } message: {
                    Text("CAR trennt die Verbindung und entfernt die Auswahl in diesem Profil. Die FIN und die Auswahl anderer Fahrzeuge bleiben erhalten.")
                }
        }
    }
}

struct CarConnectionView: View {
    @ObservedObject var adapter: CarAdapter
    private let location = CLLocationManager()
    private var gps: String {
        switch location.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: return "GPS freigegeben"
        case .notDetermined: return "Noch keine GPS-Freigabe"
        default: return "GPS-Freigabe fehlt"
        }
    }

    var body: some View {
        List {
            Section {
                if adapter.savedDevice == nil {
                    Label("Kein Adapter ausgewählt", systemImage: "antenna.radiowaves.left.and.right.slash")
                        .foregroundStyle(CarStyle.amber)
                }
                Text(adapter.status).foregroundStyle(adapter.session.phase == .live ? CarStyle.green : CarStyle.muted)
                    .accessibilityIdentifier("obd-status")
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        LabeledContent("Bluetooth LE", value: adapter.bluetoothState)
                        Text(gps)
                        Text(adapter.plugged ? "Ladekabel verbunden" : "Test auch ohne Ladekabel möglich")
                        let count = adapter.history.snapshot(at: Date(), live: true).count
                        LabeledContent("Aktuelle Messwerte", value: String(count))
                    }.font(.subheadline)
                }
            } header: { Text("Verbindungsstatus") }
            Section {
                CarConnectionActions(adapter: adapter)
                NavigationLink("Adapter wählen") { CarSensors(adapter: adapter) }
            } footer: {
                Text("Die Auswahl eines eigenen BLE-Adapters startet einen fünfminütigen Test im Vordergrund. Dafür ist kein GPS-Start nötig. Bei laufendem GPS verbindet sich CAR auch am Ladekabel oder während einer erkannten Fahrt. Trennen setzt die automatische Verbindung bis zum nächsten GPS-Start aus.")
            }
        }.navigationTitle("OBD-Verbindung")
    }
}
