import XCTest
@testable import SpurfalkeKit

final class CarDestinationTests: XCTestCase {
    let point = CarDestination.place(47.0717, 15.4312)

    func testCoordinatesIndependentOfPhoneLocale() {
        XCTAssertEqual(CarDestination.parse("  47.0717, 15.4312\n"), .coordinate(47.0717, 15.4312))
        XCTAssertEqual(CarDestination.parse("-85, +180"), .coordinate(-85, 180))
        XCTAssertEqual(CarDestination.parse("85,-180"), .coordinate(85, -180))
        XCTAssertEqual(CarDestination.parse("0,0"), .coordinate(0, 0))
        XCTAssertEqual(point.title, "47.07170, 15.43120")
        XCTAssertEqual(CarDestination.parse(point.title), .coordinate(point.latitude, point.longitude))
    }

    func testRangeAndNonNumericTerms() {
        for input in ["85.00001,0", "-86,0", "0,-180.00001", "0,181", "0,inf", "NaN,2"] {
            XCTAssertEqual(CarDestination.parse(input), .invalidCoordinates, input)
        }
        for input in ["Graz Hauptplatz 1", "Wien, Österreich", "8010, Hauptplatz 1", "47,1,15,4", "47", "47,"] {
            XCTAssertEqual(CarDestination.parse(input), .search, input)
        }
    }

    func testProfileNamesAndMarkerSeparation() {
        var journal = Journal()
        XCTAssertEqual(journal.storePlace(point, name: " \n "), .missingName)
        for name in ["Radar", "GEFAHR", " parken "] {
            XCTAssertEqual(journal.storePlace(point, name: name), .reservedName)
        }
        XCTAssertEqual(journal.storePlace(CarPlace(title: "X", latitude: .nan, longitude: 0), name: "X"), .invalidPoint)
        XCTAssertTrue(journal.places?.isEmpty ?? true)
        XCTAssertEqual(journal.storePlace(point, name: "  zuhause "), .saved)
        XCTAssertEqual(journal.storePlace(point, name: "ARBEIT"), .saved)
        XCTAssertEqual(journal.storePlace(point, name: "\nMeine Werkstatt "), .saved)
        XCTAssertEqual(journal.places?.map(\.title), ["Zuhause", "Arbeit", "Meine Werkstatt"])
    }

    func testConfirmationReplacesOnlyTheSelectedFavourite() throws {
        var journal = Journal()
        let other = CarDestination.place(48, 16)
        let now = Date(timeIntervalSinceReferenceDate: 42)
        XCTAssertEqual(journal.storePlace(point, name: "Werkstatt"), .saved)
        XCTAssertEqual(journal.storePlace(point, name: "Verein"), .saved)
        let old = try XCTUnwrap(journal.places?.first)
        let untouched = journal.places?.last
        XCTAssertEqual(journal.storePlace(other, name: " werkstatt "), .confirm(old))
        XCTAssertEqual(journal.places?.first, old)
        XCTAssertEqual(journal.storePlace(other, name: "Werkstatt", replacing: old, now: now), .saved)
        XCTAssertEqual(journal.places?.count, 2)
        XCTAssertEqual(journal.places?.first?.id, old.id)
        XCTAssertEqual(journal.places?.first?.latitude, 48)
        XCTAssertEqual(journal.places?.first?.date, now)
        XCTAssertEqual(journal.places?.last, untouched)
    }

    func testStaleConfirmationCannotOverwriteOrRestoreAPlace() throws {
        var journal = Journal()
        XCTAssertEqual(journal.storePlace(point, name: "Büro"), .saved)
        let old = try XCTUnwrap(journal.places?.first)
        let next = CarDestination.place(48, 16)
        XCTAssertEqual(journal.storePlace(next, name: "Büro", replacing: old), .saved)
        XCTAssertEqual(journal.storePlace(point, name: "Büro", replacing: old), .changed)
        XCTAssertEqual(journal.places?.first?.latitude, 48)
        journal.places = []
        XCTAssertEqual(journal.storePlace(point, name: "Büro", replacing: old), .changed)
        XCTAssertEqual(journal.places?.count, 0)
    }

    func testAmbiguousLegacyNamesStayUntouched() {
        var journal = Journal()
        let places = [CarPlace(title: "Büro", latitude: 47, longitude: 15),
                      CarPlace(title: "BÜRO", latitude: 48, longitude: 16)]
        journal.places = places
        XCTAssertEqual(journal.storePlace(point, name: "Büro"), .changed)
        XCTAssertEqual(journal.places, places)
    }
}
