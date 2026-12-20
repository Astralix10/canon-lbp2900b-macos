import XCTest
@testable import PrintCore

final class CartridgeTests: XCTestCase {
    func testExistingJournalSettingsAndCost() throws {
        let old = #"{"grams":150,"yield":2000,"refillPrice":1200,"packPrice":350,"packCount":500,"externalCoverage":4,"economyDiscount":8,"calibrated":true}"#
        var rate = try JSONDecoder().decode(Calibration.self, from: Data(old.utf8))
        XCTAssertNil(rate.cartridge)
        rate.selectCartridge(Calibration.cactus)
        XCTAssertEqual(rate.cartridge,"Cactus CS-Q2612X-MPSXL")
        XCTAssertEqual(rate.yield,8000)
        XCTAssertEqual(rate.grams,150)
        XCTAssertEqual(rate.externalCoverage,4)
        XCTAssertEqual(rate.economyDiscount,8)
        let cost = rate.calculate(pages:1,coverage:5)
        XCTAssertEqual(cost.toner,0.15,accuracy:0.00001)
        XCTAssertEqual(cost.paper,0.70,accuracy:0.00001)
        let data = try JSONEncoder().encode(rate)
        XCTAssertEqual(try JSONDecoder().decode(Calibration.self,from:data),rate)
    }

    func testCartridgeWithoutMass() {
        var ledger = Ledger()
        ledger.rate.selectCartridge(Calibration.cactus)
        XCTAssertTrue(ledger.rate.valid)
        XCTAssertFalse(ledger.rate.hasMass)
        XCTAssertNil(ledger.left)
        let now=Date()
        ledger.refills.append(Refill(date:now,percent:100,rate:ledger.rate,correction:false))
        ledger.importJobs([Ticket(number:55,created:now,time:now,state:9,pages:80)])
        XCTAssertEqual(ledger.left,99)
        XCTAssertEqual(ledger.pagesLeft,7920)
        XCTAssertEqual(ledger.standardPagesLeft,7920)
        ledger.rate.grams=200
        XCTAssertEqual(ledger.left,99)
        XCTAssertEqual(ledger.current.weight,2)
        ledger.rate.grams = -1
        XCTAssertFalse(ledger.rate.valid)
    }
}
