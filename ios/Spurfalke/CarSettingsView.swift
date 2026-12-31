import SwiftUI

private extension CarSetting.Category {
    var symbol: String {
        switch self {
        case .vehicle: return "car.fill"
        case .map: return "location.north.fill"
        case .sensors: return "slider.horizontal.3"
        case .display: return "speedometer"
        case .connections: return "link"
        case .data: return "clock.arrow.circlepath"
        }
    }
    var color: Color {
        switch self {
        case .vehicle, .data: return CarStyle.green
        case .map, .connections: return CarStyle.blue
        case .sensors: return CarStyle.amber
        case .display: return CarStyle.violet
        }
    }
}

struct CarSettingsView<Recognition: View, Row: View>: View {
    @EnvironmentObject private var adapter: CarAdapter
    @EnvironmentObject private var identity: CarIdentity
    @AppStorage("name") private var name = ""
    @CarMileage private var odometer: String
    @AppStorage("capacity") private var capacity = ""
    @State private var open: CarSetting.Category?
    @State private var search = ""
    @FocusState private var focused: Bool
    @ViewBuilder let recognition: () -> Recognition
    @ViewBuilder let row: (CarSetting) -> Row

    private var searching: Bool { !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var distance: String {
        guard let km = Tank.number(odometer), km <= 99_999_999 else { return "Kilometerstand offen" }
        return km.formatted(.number.precision(.fractionLength(0))) + " km"
    }
    private var volume: String {
        guard let value = Tank.number(capacity), value > 0, value <= 2000 else { return "Tankgröße offen" }
        return value.formatted() + " l Tank"
    }
    private var vin: String {
        if identity.unavailable { return "FIN nicht lesbar" }
        return identity.saved == nil ? "FIN offen" : "FIN gespeichert"
    }

    private var version: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        guard let version, let build else { return "Spurfalke CAR" }
        return "Spurfalke CAR · \(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                if !searching && !focused {
                    Section {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(name.isEmpty ? "Mein Auto" : name).font(.headline).foregroundStyle(CarStyle.green)
                            Text("\(distance) · \(volume)").font(.subheadline)
                            Text("\(vin) · \(adapter.status)").font(.footnote).foregroundStyle(CarStyle.muted)
                                .accessibilityIdentifier("settings-status")
                        }
                        NavigationLink("Fahrzeugerkennung") { recognition() }
                    }
                }
                ForEach(CarSetting.Category.allCases) { category in
                    let matches = category.results(for: search)
                    if !matches.isEmpty { group(category, matches) }
                }
                if searching && CarSetting.Category.allCases.allSatisfy({ $0.results(for: search).isEmpty }) {
                    Text("Keine passende Einstellung").foregroundStyle(.secondary)
                }
                if !searching {
                    Text(version).font(.footnote).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { searchBar }
            .listSectionSpacing(.compact)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Einstellungen").navigationBarTitleDisplayMode(.inline)
            .onAppear { identity.refresh() }
        }
    }

    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Suche · FIN, Karte, Sensoren …", text: $search)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .accessibilityIdentifier("settings-search").focused($focused)
                .submitLabel(.search).onSubmit { focused = false }
            if focused || !search.isEmpty {
                Button { search = ""; focused = false } label: {
                    Image(systemName: "xmark.circle.fill").frame(minWidth: 32, minHeight: 32)
                }.accessibilityLabel("Suche löschen").buttonStyle(.borderless)
            }
        }
        .frame(minHeight: 40)
        .padding(.horizontal, 12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 13))
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func group(_ category: CarSetting.Category, _ items: [CarSetting]) -> some View {
        let expanded = searching || open == category
        return Section {
            Button {
                focused = false
                search = ""
                open = open == category ? nil : category
            } label: {
                HStack {
                    Label(category.rawValue, systemImage: category.symbol).font(.headline)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption.bold())
                }.foregroundStyle(category.color).frame(minHeight: 36)
            }
            .accessibilityLabel(category.rawValue)
            .accessibilityValue(expanded ? "Geöffnet" : "Geschlossen")
            if expanded {
                ForEach(items) { item in row(item) }
            }
        } footer: {
            if expanded && items.contains(.background) {
                Text("Hintergrund-GPS funktioniert nach dem Start im Cockpit. iOS zeigt die Standortnutzung an. Die Bluetooth-Verbindung endet im Hintergrund. Bei gesperrten Daten bleiben neue Messungen bis zum Entsperren im Speicher. Ein App-Abbruch kann diese Messungen verwerfen.")
            }
            if expanded && items.contains(.journal) {
                Text("Nach dem GPS-Start beginnt die Fahrt bei Bewegung laut OBD, nach 10 s ab 8 km/h laut GPS oder mit der Zielführung. Sie endet nach 5 min Stillstand ohne Route oder beim GPS-Stopp. Ohne Hintergrund-GPS endet sie auch beim App-Wechsel. GPS-Spur und OBD-Werte sind getrennt wählbar.")
            }
        }
    }
}

struct CarPermissions: View {
    var body: some View {
        List {
            Section("Standort") {
                Text("GPS startet im Cockpit. Die Hintergrundnutzung kannst du unter „Cockpit und Bedienung“ einschalten. Favoriten und Markierungen bleiben unabhängig vom Fahrtenbuch gespeichert.")
                Text("Die Adresssuche für Österreich arbeitet offline. Für die Online-Suche und die Routenberechnung werden Suchanfragen beziehungsweise Start und Ziel an Apple Karten übermittelt.")
            }
            Section("Kompass und Gyroskop") {
                Text("Die Kalibrierung der Halterung bleibt im Fahrzeugprofil. Die Bewegungsmessungen dienen der Anzeige auf der Karte. Sie werden weder in Fahrten gespeichert noch exportiert.")
            }
            Section("Fahrzeug und Bluetooth") {
                Text("Wähle nur eigene BLE-Adapter. CAR merkt sich die lokale Bluetooth-Kennung je Fahrzeug. Mit „Adapter vergessen“ entfernst du die Auswahl. Die App liest Messwerte und auf Wunsch Fehlercodes.")
                Text("Die automatische FIN-Abfrage ist anfangs aktiv. Die FIN bleibt im lokalen Schlüsselbund. Unter „Fahrzeugerkennung“ kannst du sie entfernen und die Abfrage ausschalten.")
            }
            Section("Fahrtenbuch und Export") {
                Text("Die App speichert Fahrten und Tankbelege je Fahrzeug. GPS-Spur und Sensoraufzeichnung sind einzeln wählbar. Wer eine geteilte CSV erhält, kann die enthaltenen Daten im Klartext lesen.")
            }
            Section("Paperless-ngx") {
                Text("CAR verwendet den Token für angeforderte Lesezugriffe auf den angegebenen HTTPS-Server. Die Belegsuche enthält Filter und Fahrzeug-Tag. Beim Abgleich kommen Wartungsbelege hinzu. Die getrennte Preissuche liest zusätzlich Treffer für Kraftstoff und Tankstellen, auch ohne Fahrzeug-Tag.")
                Text("Zuordnungen, Belegnummern, Tag-Nummern, Kennungen für Server und Filter sowie Preisangaben und Korrekturen bleiben lokal. CAR speichert weder Token noch Dokumenttexte oder Titel. Das Preisarchiv kannst du unter „Spritpreise“ entfernen.")
                Text("„Bonfoto öffnen“ lädt die Vorschau des gewählten Belegs. Bei „Bonfotos prüfen“ lädt CAR jeweils den aktuellen Beleg der Liste. Bilder und PDF-Seiten bleiben im Arbeitsspeicher und werden beim Verlassen der Ansicht verworfen.")
            }
            Section("Dawarich") {
                Text("Der Verbindungstest prüft das Konto ohne Standortdaten. Erst nach Auswahl und Bestätigung einer Fahrt überträgt CAR deren GPS-Punkte mit Zeit, Geschwindigkeit, verfügbarer Genauigkeit und einer zufälligen Fahrzeugkennung. Auch die Strecke einer Privatfahrt kann persönliche Orte verraten.")
                Text("Der API-Schlüssel bleibt nur bis zum Verlassen der Ansicht oder dem Wechsel in den Hintergrund im Speicher. CAR merkt sich die Kennung und den Versandstand lokal. Bereits übertragene Punkte bleiben auf dem Server, auch wenn die Fahrt auf dem iPhone gelöscht wird.")
            }
            Section("Kartendaten") {
                Text("Tempolimits, Spuren und Ausfahrten aus dem österreichischen Offline-Index vom 22.12.2026. – bedeutet keine eindeutige Zuordnung des Tempolimits. Beschilderung vor Ort beachten.")
                Text("Die Straßennamen stammen aus dem Österreich-Auszug vom 30.12.2026. CAR ordnet sie lokal den Straßenabschnitten des Tempoindex zu.")
                Text("Österreichische Straßentunnel vom 31.12.2026 über die Overpass API. Die Positionsschätzung dient nur der Kartenanzeige. Sie ergänzt weder Fahrtspur noch Fahrtenbuch.")
                Link("© OpenStreetMap-Mitwirkende · ODbL", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                Link("Österreich-Auszug von Geofabrik", destination: URL(string: "https://download.geofabrik.de/europe/austria.html")!)
            }
        }.navigationTitle("Datenschutz und Lizenzen")
    }
}
