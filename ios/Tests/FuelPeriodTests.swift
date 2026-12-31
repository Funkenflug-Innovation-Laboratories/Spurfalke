import Foundation
import XCTest
@testable import SpurfalkeKit

final class FuelPeriodTests: XCTestCase {
    private func fill(_ km: Double, _ litres: Double, price: Double? = nil, full: Bool = true) throws -> Fill {
        try XCTUnwrap(Fill(date: Date(timeIntervalSince1970: km), odometer: km, litres: litres,
                           cost: price, full: full))
    }

    func testCostAndVolumeOnlyIncludeCompletedPeriod() throws {
        var book = Journal()
        for item in try [fill(100, 40), fill(250, 10, price: 18, full: false),
                         fill(600, 20, price: 32), fill(700, 8, price: 10, full: false)] {
            XCTAssertTrue(book.append(item))
        }
        let period = try XCTUnwrap(book.lastFuelPeriod)
        XCTAssertEqual(period.start.odometer, 100)
        XCTAssertEqual(period.end.odometer, 600)
        XCTAssertEqual(period.kilometres, 500)
        XCTAssertEqual(period.litres, 30)
        XCTAssertEqual(period.consumption, 6)
        XCTAssertEqual(period.cost, 50)
        XCTAssertEqual(period.costPer100, 10)
        let proposal = FuelProfileProposal(latest: book.fills[0], period: period,
                                           odometer: "", rate: "", distance: "44")
        XCTAssertEqual(proposal.odometer, "700")
        XCTAssertEqual(proposal.rate, "6,0")
        XCTAssertFalse(proposal.canReset)
    }

    func testIncompletePricesDoNotCreateArtificiallyLowCosts() throws {
        let initial = try fill(50, 30)
        let end = try fill(550, 20, price: 0)
        let partial = try fill(300, 10, full: false)
        let missing = try XCTUnwrap(FuelPeriod(fills: [end, partial, initial]))
        XCTAssertNil(missing.costPer100)
        XCTAssertEqual(missing.consumption, 6)
        XCTAssertEqual(FuelPeriod(fills: [end, initial])?.costPer100, 0)
        XCTAssertNil(FuelPeriod(fills: [end, end]))
        XCTAssertNil(FuelPeriod(fills: [end]))
    }

    func testProfileDoesNotGoBackOrRepeatChanges() throws {
        let end = try fill(12500.5, 38.52)
        let period = try XCTUnwrap(FuelPeriod(fills: [end, fill(12000.5, 20)]))
        let proposed = FuelProfileProposal(latest: end, period: period,
                                           odometer: "10000", rate: "5", distance: "500")
        XCTAssertEqual(proposed.odometer, "12500,5")
        XCTAssertEqual(proposed.rate, "7,7")
        XCTAssertTrue(proposed.canReset)
        let applied = FuelProfileProposal(latest: end, period: period,
                                         odometer: "12500.50", rate: "7.70", distance: "0")
        XCTAssertNil(applied.odometer)
        XCTAssertNil(applied.rate)
        XCTAssertFalse(applied.canReset)
        let older = FuelProfileProposal(latest: end, period: period,
                                       odometer: "13000", rate: "", distance: "40")
        XCTAssertNil(older.odometer)
        XCTAssertFalse(older.canReset)
    }

    func testValuesOutsideProfileLimitsAreNotOffered() throws {
        for amount in [0.001, 1500] {
            let end = try fill(600, amount)
            let period = try XCTUnwrap(FuelPeriod(fills: [end, fill(100, 40)]))
            XCTAssertNil(FuelProfileProposal(latest: end, period: period,
                                             odometer: "", rate: "", distance: "").rate)
        }
    }
}
