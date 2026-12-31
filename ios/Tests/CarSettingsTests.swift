import XCTest
@testable import SpurfalkeKit

final class CarSettingsTests: XCTestCase {
    private func search(_ query: String) -> [CarSetting] {
        CarSetting.Category.allCases.flatMap { $0.results(for: query) }
    }

    func testEverySettingOccursOnceInDisplayOrder() {
        XCTAssertEqual(search(" \n "), CarSetting.allCases)
        XCTAssertTrue(CarSetting.Category.allCases.allSatisfy { !$0.rows.isEmpty })
        XCTAssertTrue(search("NichtVorhanden").isEmpty)
    }

    func testGroupAndRowMatching() {
        XCTAssertEqual(search("  obd "), [.driveView] + CarSetting.Category.sensors.rows)
        XCTAssertEqual(search("karte"), [.navigation, .voice, .tunnel, .zoom, .center, .mount, .driveView, .markers])
        XCTAssertEqual(search("Parkposition"), [.markers])
        XCTAssertEqual(search("Heizöl"), [.prices])
        XCTAssertEqual(search("Preisarchiv"), [.prices])
        XCTAssertEqual(search("Verbindungen"), [.paperless, .dawarich])
        XCTAssertEqual(search("GPS-Punkte"), [.dawarich])
        for word in ["Paperless", "Dokumente", "Fahrzeug-Tag", "Bonfoto", "Wartungsbelege"] {
            XCTAssertEqual(search(word), [.paperless])
        }
        for word in ["Vollbild", "Nachtkarte", "Bordspannung", "Fahrtbeginn", "Tempo vergleichen"] {
            XCTAssertEqual(search(word), [.driveView], word)
        }
        XCTAssertEqual(search("Halterung"), [.mount])
        XCTAssertEqual(search("0°"), [.mount])
        XCTAssertEqual(search("Zoom"), [.zoom])
        XCTAssertEqual(search("Verzögerung"), [.center])
        XCTAssertEqual(search("Tunnel"), [.tunnel])
        XCTAssertEqual(search("signalverlust"), [.tunnel])
        XCTAssertEqual(search("km"), [.meter])
        XCTAssertEqual(search("Fahrtenbuch"), [.journal, .trips])
        XCTAssertEqual(search("dTc"), [.faults])
        XCTAssertEqual(search("OLWechsel"), [.garage, .meter])
        XCTAssertEqual(search("  FIN\n"), [.model])
        XCTAssertEqual(search("vin"), [.model])
        XCTAssertEqual(search("Fahrzeugerkennung"), [.model])
    }
}
