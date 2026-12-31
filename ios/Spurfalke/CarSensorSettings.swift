import SwiftUI

struct CarSensorSettings: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var speed: Speed
    @EnvironmentObject private var adapter: CarAdapter
    @AppStorage("handsFree") private var lock = false
    @AppStorage("saveSensors") private var saveSensors = false
    @AppStorage("pollExtras") private var pollExtras = true
    @AppStorage("coolantLimit") private var coolant = 0
    @AppStorage("voltageLimit") private var decivolts = 0
    @State private var record = false
    @State private var extras = true
    @State private var temperature = ""
    @State private var voltage = ""
    @State private var moving = false

    private var limits: CarSensorLimits? { CarSensorLimits(temperature: temperature, voltage: voltage) }
    private func save() {
        guard let limits else { return }
        guard !lock || (adapter.history.snapshot(at: Date(), live: true)[0x0D] ?? speed.value ?? 0) < 3 else {
            moving = true
            return
        }
        if !speed.active { saveSensors = record }
        pollExtras = extras
        coolant = limits.coolant
        decivolts = limits.decivolts
        dismiss()
    }

    var body: some View {
        Form {
            Section {
                Toggle("OBD-Werte im Fahrtenbuch speichern", isOn: $record)
                    .accessibilityIdentifier("record-sensors").disabled(speed.active)
            } footer: {
                Text(speed.active ? "Zum Ändern der Aufzeichnung zuerst GPS stoppen." :
                    "Messwerte bleiben beim Fahrzeug im Fahrtenbuch. Du kannst sie in der Fahrt ansehen und als CSV exportieren. Die GPS-Spur lässt sich getrennt einschalten.")
            }

            Section {
                LabeledContent("Kühlmittel ab °C") {
                    TextField("Aus", text: $temperature).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                        .accessibilityLabel("Kühlmittel ab °C").accessibilityIdentifier("sensor-temperature")
                }
                LabeledContent("Bordnetz unter V") {
                    TextField("Aus", text: $voltage).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        .accessibilityLabel("Bordnetz unter V").accessibilityIdentifier("sensor-voltage")
                }
            } header: { Text("Warnungen") } footer: {
                VStack(alignment: .leading, spacing: 5) {
                    if limits == nil {
                        Text("Grenzwerte prüfen. Erlaubt sind ganze Grad von 0 bis 215 und eine Spannung von 0 bis 60 V.")
                            .foregroundStyle(.red)
                    }
                    Text("Leer oder 0 schaltet den Hinweis aus. Die Spannung wird auf 0,1 V gerundet. Bei aktuellen Messwerten erscheinen Hinweise in der Fahransicht und bei den Live-Sensoren.")
                }
            }

            Section {
                Toggle("Weitere OBD-Werte abfragen", isOn: $extras)
                    .accessibilityIdentifier("sensor-extras")
            } footer: {
                Text("Auch außerhalb der Live-Sensoren zusätzliche Werte wie Lambdasonden und Regeneration lesen, solange die App im Vordergrund ist. Bei einem App-Wechsel trennt CAR die Bluetooth-Verbindung.")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("OBD-Sensoren")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Speichern", action: save).disabled(limits == nil).accessibilityIdentifier("save-sensors")
            }
        }
        .onAppear {
            record = saveSensors
            extras = pollExtras
            temperature = coolant == 0 ? "" : String(coolant)
            voltage = decivolts == 0 ? "" : quantity(Double(decivolts) / 10, 1)
        }
        .alert("Bedienung nur im Stand", isPresented: $moving) { Button("OK") {} }
    }
}

struct CarSensorNotice: View {
    @EnvironmentObject private var adapter: CarAdapter
    @AppStorage("coolantLimit") private var coolant = 0
    @AppStorage("voltageLimit") private var decivolts = 0
    @State private var notice: String?

    private var limits: CarSensorLimits { CarSensorLimits(coolant: coolant, decivolts: decivolts) }

    var body: some View {
        ZStack {
            if let notice, adapter.connected {
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.bold()).foregroundStyle(CarStyle.night)
                    .padding(12).background(CarStyle.amber, in: RoundedRectangle(cornerRadius: 14))
                    .shadow(radius: 3).padding(10)
            }
        }
        .allowsHitTesting(false)
        .task(id: adapter.connected && (coolant > 0 || decivolts > 0)) {
            notice = nil
            guard adapter.connected, coolant > 0 || decivolts > 0 else { return }
            while !Task.isCancelled {
                if let warning = adapter.nextWarning(limits) {
                    switch warning {
                    case let .coolant(t, high):
                        notice = "Kühlmittel " + quantity(t, 0, " °C") + " · Grenze \(high) °C"
                    case let .voltage(v, low):
                        notice = "Bordnetz " + quantity(v, 1, " V") + " · Grenze " + quantity(low, 1, " V")
                    }
                    try? await Task.sleep(for: .seconds(3))
                    if Task.isCancelled { return }
                    notice = nil
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
