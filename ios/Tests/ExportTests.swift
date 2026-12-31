import Foundation
import XCTest
@testable import SpurfalkeKit

final class ExportTests: XCTestCase {
    let epoch = Date(timeIntervalSince1970: 0)

    func text(_ export: JournalCSV) throws -> String {
        let data = export.encoded()
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
        return try XCTUnwrap(String(data: data.dropFirst(3), encoding: .utf8))
    }

    private func trip(_ vehicle: String, note: String = "intern", business: Bool = false) -> Trip {
        Trip(id: UUID(), start: epoch, end: epoch.addingTimeInterval(3661),
             metres: 1234, vehicle: vehicle, business: business, note: note)
    }

    func testTripUnitsChronologyAndNotesOffByDefault() throws {
        var journal = Journal()
        journal.trips = [trip("Neu"), trip("Älter")]
        let csv = try text(journal.exportTrips())
        XCTAssertEqual(csv, "Beginn (UTC);Ende (UTC);Dauer (s);Strecke (km);Fahrzeug;Zweck;Status\r\n"
            + "1970-01-01T00:00:00Z;1970-01-01T01:01:01Z;3661;1,234;\"Älter\";Privat;Abgeschlossen\r\n"
            + "1970-01-01T00:00:00Z;1970-01-01T01:01:01Z;3661;1,234;\"Neu\";Privat;Abgeschlossen\r\n")
        XCTAssertFalse(csv.contains("intern"))
        XCTAssertEqual(journal.exportTrips(businessOnly: true).count, 0)
    }

    func testFilterAndQuotedMultilineFields() throws {
        var journal = Journal()
        journal.trips = [trip("Geheim"),
            trip("Büro; \"Süd\"", note: "Graz\r\nWien; 42 €", business: true)]
        let selected = journal.exportTrips(businessOnly: true, notes: true)
        XCTAssertEqual(selected.count, 1)
        let csv = try text(selected)
        XCTAssertTrue(csv.contains("\"Büro; \"\"Süd\"\"\";Dienstlich;Abgeschlossen;\"Graz\r\nWien; 42 €\"\r\n"))
        XCTAssertFalse(csv.contains("Geheim"))
        XCTAssertEqual(journal.trips.count, 2)
    }

    func testFormulaLookingContentIsEscapedAsText() throws {
        for value in ["=1+2", "\t@SUM(A1)", " \n+3", "-5", "\u{FEFF}＝1"] {
            var journal = Journal()
            journal.trips = [trip(value, note: value)]
            let csv = try text(journal.exportTrips(notes: true))
            XCTAssertTrue(csv.contains("\"'\(value)\";Privat;Abgeschlossen;\"'\(value)\""))
        }
    }

    func testFillsHaveUnitsAndBlankCostDiffersFromZero() throws {
        var journal = Journal()
        XCTAssertTrue(journal.append(try XCTUnwrap(Fill(date: epoch, odometer: 1200.5,
            litres: 35.675, cost: nil, full: true))))
        XCTAssertTrue(journal.append(try XCTUnwrap(Fill(date: epoch.addingTimeInterval(60),
            odometer: 1210, litres: 2, cost: 0, full: false))))
        let csv = try text(.fills(journal.fills))
        XCTAssertEqual(csv, "Zeitpunkt (UTC);Kilometerstand (km);Menge (l);Gesamtpreis (EUR);Tankung\r\n"
            + "1970-01-01T00:00:00Z;1200,500;35,675;;Voll\r\n"
            + "1970-01-01T00:01:00Z;1210,000;2,000;0,00;Teil\r\n")
    }
}
