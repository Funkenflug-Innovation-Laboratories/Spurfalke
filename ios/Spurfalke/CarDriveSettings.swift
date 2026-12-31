import SwiftUI

struct CarDriveSettings: View {
    @AppStorage("trail") private var trail = true
    @AppStorage("roads") private var roads = true
    @AppStorage("simpleNight") private var night = false
    @AppStorage("autoFull") private var full = false
    @AppStorage("obdSpeed") private var compare = false
    @AppStorage("coolant") private var coolant = false
    @AppStorage("voltage") private var voltage = false
    @AppStorage("dual") private var dual = true

    var body: some View {
        Form {
            Section {
                Toggle("Gefahrene Spur im Cockpit und Navi anzeigen", isOn: $trail)
                    .accessibilityIdentifier("drive-trail")
                if CarStreetLabel.available {
                    Toggle("Straßennamen auf der Route", isOn: $roads)
                        .accessibilityIdentifier("drive-roads")
                }
                Toggle("Vollbild bei Fahrtbeginn", isOn: $full)
                    .accessibilityIdentifier("drive-full")
                Toggle("Reduzierte Nachtkarte", isOn: $night)
                    .accessibilityIdentifier("drive-night")
            } header: {
                Text("Karte")
            } footer: {
                Text("Die Spur lässt sich unabhängig vom Fahrtenbuch einblenden. Bei erkanntem Fahrtbeginn öffnet sich die verfügbare Karte einmal im Vollbild. Die reduzierte Nachtkarte blendet Satellitenbilder und Sonderziele von Apple aus.")
                if CarStreetLabel.available {
                    Text("Das Straßenschild nutzt die gemessene Position in Österreich. An Kreuzungen, bei ungenauer Ortung und auf der reduzierten Nachtkarte bleibt es ausgeblendet.")
                }
            }
            Section {
                Toggle("GPS- und OBD-Tempo vergleichen", isOn: $compare)
                    .accessibilityIdentifier("drive-compare")
                Toggle("Kühlmitteltemperatur", isOn: $coolant)
                    .accessibilityIdentifier("drive-coolant")
                Toggle("Bordspannung", isOn: $voltage)
                    .accessibilityIdentifier("drive-voltage")
            } header: {
                Text("OBD im Cockpit")
            } footer: {
                if dual {
                    Text("Der Doppeltacho zeigt beide Geschwindigkeiten bereits an. Beim Einzeltacho erscheint der Vergleich unter den Anzeigen.")
                }
                Text("Bei fehlenden oder veralteten Messwerten erscheint ein Strich.")
            }
        }
        .navigationTitle("Fahransicht")
    }
}

struct CarStreetLabel: View {
    static let available = Bundle.main.url(forResource: "austria.roads", withExtension: "bin") != nil
    let name: String?
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("simpleNight") private var night = false
    @AppStorage("roads") private var roads = true

    var body: some View {
        if roads, !(night && colorScheme == .dark), let name {
            Text(name).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 4)
                .background(CarStyle.night.opacity(0.93), in: Capsule())
                .accessibilityIdentifier("drive-street")
                .allowsHitTesting(false)
        }
    }
}

struct CarDriveReadings: View {
    let gps: Double?
    let values: [Int: Double]
    @AppStorage("dual") private var dual = true
    @AppStorage("obdSpeed") private var compare = false
    @AppStorage("coolant") private var coolant = false
    @AppStorage("voltage") private var voltage = false

    var body: some View {
        let display = CarDriveDisplay(compareSpeed: compare, coolant: coolant, voltage: voltage)
        let items = display.readings(gps: gps, values: values, dual: dual)
        if !items.isEmpty {
            Text(items.joined(separator: "  ·  "))
                .font(.subheadline.monospacedDigit().weight(.medium))
                .foregroundStyle(CarStyle.blue).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .accessibilityIdentifier("drive-readings")
        }
    }
}
