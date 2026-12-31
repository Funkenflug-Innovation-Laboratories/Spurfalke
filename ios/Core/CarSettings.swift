import Foundation

/// Settings shown by CAR. Group names are searchable alongside the row labels
/// and the vocabulary used in the other CAR edition.
enum CarSetting: String, CaseIterable, Identifiable {
    enum Category: String, CaseIterable, Identifiable {
        case vehicle = "Fahrzeug und Tank"
        case map = "Karte und Navigation"
        case sensors = "OBD und Sensoren"
        case display = "Cockpit und Bedienung"
        case connections = "Verbindungen"
        case data = "Daten und Hilfe"
        var id: Self { self }

        var rows: [CarSetting] { CarSetting.allCases.filter { $0.category == self } }
        func results(for text: String) -> [CarSetting] {
            let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if query.isEmpty || rawValue.localizedStandardContains(query) { return rows }
            return rows.filter {
                $0.rawValue.localizedStandardContains(query) || $0.keywords.localizedStandardContains(query)
            }
        }
    }

    case profile = "Profil und Kilometerstand"
    case switchCar = "Fahrzeuge wechseln"
    case model = "Modell und Tankvolumen"
    case garage = "Garage"
    case meter = "Taxometer · Kilometerkosten"
    case prices = "Spritpreise"
    case navigation = "Navigation und gespeicherte Orte"
    case voice = "Sprachansagen"
    case tunnel = "Bei GPS-Ausfall Position auf der Route schätzen"
    case zoom = "Automatischer Zoom"
    case center = "Automatisch wieder zentrieren"
    case mount = "Kompass & Gyroskop"
    case driveView = "Fahransicht"
    case markers = "Markierungen"
    case adapter = "Adapter und Live-Sensoren"
    case connection = "Verbindung testen"
    case sensors = "Sensoraufzeichnung und Warnungen"
    case faults = "Fahrzeugstatus und Fehlercodes"
    case lock = "Bedienung nur im Stand"
    case background = "GPS im Hintergrund"
    case design = "Cockpit gestalten"
    case shortcuts = "Schnellaktionen sortieren"
    case paperless = "Paperless-ngx"
    case dawarich = "Dawarich"
    case journal = "Fahrtenbuch"
    case route = "GPS-Spur speichern"
    case trips = "Fahrten"
    case information = "Datenschutz, Berechtigungen und Lizenzen"

    var id: Self { self }
    var category: Category {
        switch self {
        case .profile, .switchCar, .model, .garage, .meter, .prices: return .vehicle
        case .navigation, .voice, .tunnel, .zoom, .center, .mount, .driveView, .markers: return .map
        case .adapter, .connection, .sensors, .faults: return .sensors
        case .lock, .background, .design, .shortcuts: return .display
        case .paperless, .dawarich: return .connections
        case .journal, .route, .trips, .information: return .data
        }
    }

    private var keywords: String {
        switch self {
        case .profile: return "Name Kennzeichen Tacho Tageszähler Tankstand Verbrauch Reichweite Zähler abgleichen Sync"
        case .switchCar: return "Profil hinzufügen Auto wechseln"
        case .model: return "Fahrzeugerkennung FIN VIN Datenbank Golf VW Tankgröße"
        case .garage: return "Wartung Service Pickerl Reifen Ölwechsel Termine Kosten Ausgaben Jahresübersicht"
        case .meter: return "Kaufpreis Wertverlust Wartung Ölwechsel Service Fixkosten Tank Verbrauch km Lambda"
        case .prices: return "Diesel Benzin Super Preis Kraftstoff Tankkosten Heizöl Heizölbelege Literpreis Preisarchiv"
        case .navigation: return "Route Ziel Adresse Radar Gefahr Parken Markierungen Zuhause Arbeit Offline Österreich"
        case .voice: return "Stimme Route GPS Ton"
        case .tunnel: return "Tunnel Positionsschätzung Signalverlust Zielführung"
        case .zoom: return "Kartenausschnitt Maßstab Geschwindigkeit Abbiegung"
        case .center: return "Zurück zur Position Verzögerung Sekunden Folgen"
        case .mount: return "Halterung Kalibrierung Geradeausfahrt 0° Nullsetzen Fahrtrichtung"
        case .driveView: return "Spur einblenden Vollbild Fahrtbeginn Nachtkarte Straßennamen OBD GPS Tempo vergleichen Kühlmitteltemperatur Bordspannung"
        case .markers: return "Radar Gefahr Parken Parkposition Gespeicherte Punkte"
        case .adapter: return "Bluetooth BLE koppeln Verbindung ELM327 Öl Temperatur Verbrauch"
        case .connection: return "Bluetooth BLE Adapter Diagnose Freigabe Ladekabel 5 Minuten"
        case .sensors: return "Grenzwerte Spannung Kühlmittel Temperatur Zusatzabfragen"
        case .faults: return "Diagnose DTC Motor"
        case .lock: return "Sperre Stillstand"
        case .background: return "Bildschirmsperre Aufzeichnung Standort"
        case .design: return "Farben Tempoanzeige Geschwindigkeit Layout Tacho"
        case .shortcuts: return "Reihenfolge Leiste"
        case .paperless: return "Dokumente Tankbeleg Archiv Fahrzeug-Tag Belege importieren Bonfoto Bonfotos prüfen Vorschau Wartungsbelege Wartung und Abgleich"
        case .dawarich: return "GPS-Punkte übertragen Fahrt senden Tracker"
        case .journal: return "Aufzeichnung automatisch"
        case .route: return "Aufzeichnung Strecke GPS Verlauf"
        case .trips: return "Statistik Export CSV Wiedergabe Kilometer Ziele Arbeitsweg Fahrtenbuch"
        case .information: return "Rechte Standort Bluetooth Quellen OpenStreetMap ODbL Version"
        }
    }
}
