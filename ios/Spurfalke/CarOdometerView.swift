import SwiftUI

private struct CarDistanceKey: EnvironmentKey {
    static let defaultValue: Double? = nil
}

extension EnvironmentValues {
    var carTripKilometres: Double? {
        get { self[CarDistanceKey.self] }
        set { self[CarDistanceKey.self] = newValue }
    }
}

@propertyWrapper
struct CarMileage: DynamicProperty {
    @AppStorage("odometer") private var entered = ""
    @AppStorage("carOdometerAt") private var baseline = -1.0
    @Environment(\.carTripKilometres) private var travelled

    var wrappedValue: String {
        get { CarOdometer.text(entered, baseline: baseline, travelled: travelled) }
        nonmutating set {
            baseline = travelled ?? -1
            entered = newValue
        }
    }
    var projectedValue: Binding<String> {
        Binding(get: { wrappedValue }, set: { wrappedValue = $0 })
    }
}

struct CarOdometerView: View {
    @EnvironmentObject private var adapter: CarAdapter
    @EnvironmentObject private var speed: Speed
    @Environment(\.carTripKilometres) private var travelled
    @AppStorage("activeCar", store: .standard) private var profile = ""
    @AppStorage("handsFree") private var lock = false
    @CarMileage private var odometer: String
    @State private var proposed: CarOdometer.Reading?
    @State private var result: String?

    private func reading(_ now: Date) -> CarOdometer.Reading? {
        guard travelled != nil, adapter.connected else { return nil }
        return CarOdometer.Reading(profile: profile, selected: adapter.savedDevice,
                                   connected: adapter.identity.adapter, history: adapter.history, now: now)
    }

    private func locked(_ now: Date) -> Bool {
        adapter.controlsLocked(lock, gps: speed.position, now: now)
    }

    var body: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let current = Tank.number(odometer)
                let value = reading(context.date)
                let blocked = locked(context.date)
                VStack(alignment: .leading, spacing: 9) {
                    LabeledContent("GPS", value: current == nil ? "Nicht kalibriert" : quantity(current, 1, " km"))
                    LabeledContent("OBD", value: value == nil ? "Kein aktueller Kilometerstand" : quantity(value?.km, 1, " km"))
                    if let current, let value {
                        let delta = value.km - current
                        LabeledContent("Differenz (OBD − GPS)", value: (delta > 0 ? "+" : "") + quantity(delta, 1, " km"))
                    }
                    if blocked { Text("Sync bei 0 km/h laut OBD").foregroundStyle(CarStyle.amber) }
                }.monospacedDigit().padding(.bottom, 8)
                Button("Sync · OBD → GPS") {
                    let now = Date()
                    guard let value, reading(now) == value, !locked(now) else {
                        result = "Werte geändert. Bitte erneut prüfen."
                        return
                    }
                    result = nil
                    proposed = value
                }
                .buttonStyle(.bordered)
                .disabled(value == nil || blocked).accessibilityIdentifier("odometer-sync")
            }
            if let result { Text(result).font(.footnote).accessibilityIdentifier("odometer-result") }
        } header: {
            Text("Kilometerstand abgleichen")
        } footer: {
            Text("Ab dem eingetragenen Stand zählt die App die Fahrten im Fahrtenbuch mit. Der Abgleich ändert nur den Zähler der App.")
        }
        .alert("GPS-Zähler abgleichen?", isPresented: Binding(get: { proposed != nil },
            set: { if !$0 { proposed = nil } }), presenting: proposed) { expected in
            Button("Übernehmen") {
                let now = Date()
                guard reading(now) == expected, !locked(now) else {
                    result = "Werte geändert. Bitte erneut prüfen."
                    return
                }
                odometer = CarOdometer.decimal(expected.km)
                result = "GPS-Zähler abgeglichen"
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { expected in
            Text("GPS-Zähler der App auf \(quantity(expected.km, 1, " km")) setzen? Fahrten und Fahrzeug bleiben unverändert.")
        }
    }
}
