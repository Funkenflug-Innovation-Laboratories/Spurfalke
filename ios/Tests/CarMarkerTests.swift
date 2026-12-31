import XCTest
@testable import SpurfalkeKit

final class CarMarkerTests: XCTestCase {
    let now = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private func fix(_ metres: Double = 0, age: Double = 0) -> Fix {
        let lat = 47 + metres / 6_371_000 * 180 / .pi
        return Fix(time: now.addingTimeInterval(-age), latitude: lat, longitude: 15, kmh: 50, accuracy: 3)
    }

    private func place(_ kind: CarMark, metres: Double = 0, age: Double = 1) -> CarPlace {
        let point = fix(metres, age: age)
        return CarPlace(title: kind.rawValue, latitude: point.latitude, longitude: point.longitude, date: point.time)
    }

    func testMultipleParkingPositionsRetainTheirOwnDatesAndIDs() throws {
        var journal = Journal()
        journal.mark(.parking, at: fix(10, age: 2), now: now)
        journal.mark(.parking, at: fix(50), now: now)
        let saved = journal.marks(.parking)
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.first?.date, now)
        XCTAssertEqual(saved.last?.date, now.addingTimeInterval(-2))
        XCTAssertNotEqual(saved.first?.id, saved.last?.id)
        let previous = try XCTUnwrap(saved.last)
        XCTAssertTrue(journal.removeMark(previous))
        XCTAssertFalse(journal.removeMark(previous))
        XCTAssertEqual(journal.marks(.parking), Array(saved.prefix(1)))
    }

    func testNoInvalidOrStaleMarkAndNoDeletionOfFavourites() {
        var journal = Journal()
        journal.mark(.parking, at: fix(age: 5), now: now)
        journal.mark(.hazard, at: fix(age: -1), now: now)
        journal.mark(.radar, at: fix(.nan), now: now)
        XCTAssertTrue(journal.places?.isEmpty ?? true)
        let home = CarPlace(title: "Zuhause", latitude: 47, longitude: 15)
        journal.places = [home]
        XCTAssertFalse(journal.removeMark(home))
        XCTAssertEqual(journal.places, [home])
    }

    func testOldWarningsExpireWithoutErasingParkingPlacesOrSavedPoints() {
        let old = place(.radar, age: CarMarkers.week)
        let recent = place(.hazard, age: CarMarkers.week - 1)
        let parked = place(.parking, age: 365 * 86400)
        let shop = CarPlace(title: "Werkstatt", latitude: 47, longitude: 15, date: parked.date)
        let items = [old, recent, parked, shop]
        let markers = CarMarkers(items, now: now)
        XCTAssertEqual(markers.visible, [shop, recent, parked])
        XCTAssertEqual(markers.expiry, now.addingTimeInterval(1))
        let later = CarMarkers(items, now: now.addingTimeInterval(1))
        XCTAssertEqual(later.visible, [shop, parked])
        XCTAssertNil(later.expiry)
        XCTAssertNil(markers.nearby(fix(), now: now.addingTimeInterval(1)))
    }

    func testClosestWarningAndTenMetreRounding() {
        let set = CarMarkers([place(.parking), place(.radar, metres: 199),
                              place(.hazard, metres: 124.9)], now: now)
        XCTAssertEqual(set.nearby(fix(), now: now), "Gefahr-Markierung ca. 120 m (ungeprüft)")
        XCTAssertEqual(set.nearby(fix(163), now: now), "Radar-Markierung ca. 40 m (ungeprüft)")
        XCTAssertNil(set.nearby(fix(1000), now: now))
    }

    func testSearchRadiusAndTimeBoundaries() {
        let set = CarMarkers([place(.radar, metres: 500.9)], now: now)
        XCTAssertEqual(set.nearby(fix(age: 10), now: now), "Radar-Markierung ca. 500 m (ungeprüft)")
        XCTAssertNil(set.nearby(fix(age: 10.01), now: now))
        XCTAssertNil(set.nearby(fix(age: -1), now: now))
        XCTAssertNil(set.nearby(nil, now: now))
        XCTAssertNil(set.nearby(fix(-0.2), now: now))
        XCTAssertNil(CarMarkers([place(.hazard, age: -1)], now: now).nearby(fix(), now: now))
    }

    func testListLimitDoesNotHideTheNearestWarningOrAFavourite() {
        let hazard = place(.hazard, metres: 34, age: 100)
        let office = CarPlace(title: "Arbeit", latitude: 47, longitude: 15)
        let parking = (0...1000).map { place(.parking, metres: Double($0)) }
        let markers = CarMarkers([hazard, office] + parking, now: now)
        XCTAssertEqual(markers.visible.count, 1001)
        XCTAssertEqual(markers.visible.first, office)
        XCTAssertEqual(markers.visible.dropFirst().first, parking.last)
        XCTAssertFalse(markers.visible.contains(hazard))
        XCTAssertEqual(markers.nearby(fix(), now: now), "Gefahr-Markierung ca. 30 m (ungeprüft)")
    }
}
