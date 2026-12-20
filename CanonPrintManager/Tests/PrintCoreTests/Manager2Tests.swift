import CoreGraphics
import XCTest

@testable import PrintCore

final class Manager2Tests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)
    func ticket(_ n: Int = 12, pages: Int = 2, state: Int = 9) -> Ticket {
        Ticket(number: n, created: now.addingTimeInterval(-15), time: now, state: state, pages: pages)
    }
    func file(_ count: Int) throws -> Data {
        try Render.create { ctx in
            for i in 1...count {
                ctx.beginPDFPage(nil)
                ctx.setFillColor(gray: 0, alpha: 1)
                ctx.fill(CGRect(x: 40, y: 58, width: CGFloat(10 * i), height: 190))
                ctx.endPDFPage()
            }
        }
    }

    func testMeterCupsIdentityAndFallback() throws {
        var job = ticket()
        let row = "CPM1 12 999986 999999 2 120000 2000000 1\n"
        var ledger = Ledger()
        ledger.importJobs([job])
        let report = try XCTUnwrap(MeterReport.parse(row, for: job))
        job.meter = report
        XCTAssertEqual(report.coverage, 6, accuracy: 0.0001)
        XCTAssertTrue(ledger.importJobs([job]))
        XCTAssertEqual(ledger.entries[0].method, "Растр USB")
        XCTAssertEqual(ledger.all.units, 2.4, accuracy: 0.001)
        XCTAssertFalse(ledger.importJobs([ticket()]))
        ledger.entries[0].manual = 10
        XCTAssertEqual(ledger.all.units, 4)
        XCTAssertNil(MeterReport.parse(row, for: ticket(13)))
        XCTAssertNil(MeterReport.parse(row, for: ticket(pages: 1)))
        XCTAssertNil(MeterReport.parse(row, for: ticket(state: 8)))
        XCTAssertNil(MeterReport.parse(row.replacingOccurrences(of: "999986", with: "1234"), for: job))
        XCTAssertNil(MeterReport.parse(row.replacingOccurrences(of: "2000000", with: "10"), for: job))
        XCTAssertNil(MeterReport.parse("CPM1 12", for: job))
        XCTAssertEqual(
            try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger)).entries.first?.job.meter,
            report)
    }

    func testPaperVersusImpressions() {
        var ledger = Ledger()
        ledger.paper = PaperStock(start: now.addingTimeInterval(-100), sheets: 5)
        ledger.rate.packPrice = 400
        var back = Receipt(number: 13, sent: now, coverage: 5, eco: false, expected: 2, test: false)
        back.reversePass = true
        ledger.record(back)
        ledger.importJobs([ticket(), ticket(13), ticket(14, state: 7)])
        XCTAssertEqual(ledger.all.sheets, 2)
        XCTAssertEqual(ledger.all.pages, 4)
        XCTAssertEqual(ledger.all.paper, 1.6, accuracy: 0.0001)
        XCTAssertEqual(ledger.paperLeft, 3)
        XCTAssertEqual(ledger.all.units, 4)
        ledger.paper = PaperStock(start: now.addingTimeInterval(1), sheets: 30)
        XCTAssertEqual(ledger.paperLeft, 30)
    }
    func testCyclesAndPrivateReport() throws {
        var ledger = Ledger()
        ledger.refills = [
            Refill(date: now.addingTimeInterval(-100), percent: 100, rate: ledger.rate, correction: false),
            Refill(date: now.addingTimeInterval(100), percent: 100, rate: ledger.rate, correction: false),
        ]
        ledger.importJobs([ticket(pages: 72)])
        XCTAssertEqual(ledger.cycles.first?.candidate, 72)
        XCTAssertNil(ledger.cycles.last?.candidate)
        XCTAssertEqual(ledger.current.pages, 0)
        let bytes = ledger.csv(in: DateInterval(start: now, duration: 1))
        let rows = String(decoding: bytes, as: UTF8.self).split(whereSeparator: \.isNewline)
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows[1].contains(";12;Среднее;72;72;5,0000;"))
        XCTAssertFalse(rows[1].contains("/Users"))
        XCTAssertEqual(ledger.used(in: DateInterval(start: now.addingTimeInterval(-1), end: now)).pages, 0)
    }
    func testLayoutsAndPaddedBooklet() throws {
        var p = Profile()
        for grid in SheetLayout.allCases {
            p.layout = grid
            for n in 1...41 {
                let plan = Imposition.sides(for: 4...(3 + n), profile: p)
                XCTAssertEqual(plan.flatMap { $0.numbers.compactMap { $0 } }.sorted(), Array(4...(3 + n)))
                if grid == .booklet {
                    XCTAssertEqual(plan.count, 2 * ((n + 3) / 4))
                } else {
                    XCTAssertEqual(plan.count, (n + grid.rawValue - 1) / grid.rawValue)
                }
            }
        }
        p.layout = .booklet
        let plan = Imposition.sides(for: 1...7, profile: p)
        XCTAssertEqual(plan.map(\.numbers), [[nil, 1], [2, 7], [6, 3], [4, 5]])
        XCTAssertEqual(plan.map(\.invert), [false, true, false, true])
    }
    func testDuplexOutputSequence() throws {
        let input = try file(5)
        var p = Profile()
        p.binding = .long
        let proof = try Render.proof(source: input, profile: p)
        XCTAssertTrue(proof.duplex)
        XCTAssertEqual(proof.sheets, 3)
        let front = try proof.pass(back: false)
        let back = try proof.pass(back: true, reverse: true)
        XCTAssertEqual(front.sides.map(\.title), ["1", "3", "5"])
        XCTAssertEqual(back.sides.map(\.title), ["4", "2"])
        let rendered = try Render.proof(source: back.pdf, profile: Profile())
        XCTAssertEqual(rendered.pages.count, 2)
        XCTAssertEqual(rendered.coverage, back.coverage, accuracy: 0.015)
        XCTAssertGreaterThan(rendered.pages[0].dots, rendered.pages[1].dots)
        XCTAssertEqual(try Render.pageCount(front.pdf), 3)
    }
    func testRenderedGrids() throws {
        let src = try file(4)
        for layout in SheetLayout.allCases where layout != .single {
            var p = Profile()
            p.layout = layout
            let proof = try Render.proof(source: src, profile: p)
            XCTAssertTrue(proof.pages.allSatisfy { $0.dots > 0 })
            XCTAssertEqual(try Render.pageCount(proof.pdf), proof.sides.count)
            XCTAssertEqual(proof.sheets, layout == .two ? 2 : 1)
        }
    }
    func testScanAndEconomyComparison() throws {
        let src = try Render.create { ctx in
            ctx.beginPDFPage(nil)
            ctx.setFillColor(gray: 0.92, alpha: 1)
            ctx.fill(CGRect(x: 50, y: 50, width: 495, height: 600))
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(CGRect(x: 60, y: 70, width: 115, height: 180))
            ctx.fill(CGRect(x: 300, y: 680, width: 1, height: 80))
            ctx.endPDFPage()
        }
        var p = Profile()
        p.cleanScan = true
        p.saving = 42
        let optimized = try Render.proof(source: src, profile: p)
        XCTAssertGreaterThan(try XCTUnwrap(optimized.savingEstimate), 30)
        let baseline = try XCTUnwrap(optimized.original?.first)
        XCTAssertLessThan(optimized.pages[0].dots, baseline.dots)
        p.protectInk = false
        let plain = try Render.proof(source: src, profile: p)
        XCTAssertGreaterThan(optimized.pages[0].dots, plain.pages[0].dots)
        XCTAssertEqual(optimized.original?[0].dots, plain.original?[0].dots)
    }
    func testCourseworkAutoFit() throws {
        let src = try Render.create { ctx in
            ctx.beginPDFPage(nil)
            ctx.setStrokeColor(gray: 0, alpha: 1)
            ctx.setLineWidth(0.13)
            ctx.stroke(CGRect(x: 50, y: 14.1, width: 531, height: 814))
            ctx.endPDFPage()
        }
        var p = Profile()
        p.coursework = true
        p.scale = 110
        p.dy = 15
        let proof = try Render.proof(source: src, profile: p)
        let leaf = try XCTUnwrap(proof.pages.first)
        XCTAssertTrue(leaf.frame)
        XCTAssertEqual(leaf.edges & 10, 10)
        XCTAssertGreaterThan(try XCTUnwrap(leaf.inset), 1.35)
        XCTAssertLessThan(leaf.scale, 100)
        XCTAssertEqual(proof.pdf, src)
    }
    func testQualitySheetPDFs() throws {
        for s in CheckSheet.allCases where s != .standard {
            let proof = try Render.proof(source: s.make(), profile: Profile())
            XCTAssertEqual(proof.pages.count, s == .duplex ? 2 : 1)
            XCTAssertTrue(proof.pages.allSatisfy { $0.dots > 0 })
        }
    }
    func testQueueReasonsAndWait() {
        var info = Spool()
        info.checked = now.addingTimeInterval(600)
        info.jobs = [ticket(state: 3)]
        info.accepting = true
        info.state = 3
        info.usb = 1
        info.matches = true
        info.result = 0
        XCTAssertTrue(info.stalled)
        for mask in [1, 2, 4, 8] {
            info.faults = mask
            XCTAssertFalse(info.ready)
            XCTAssertFalse(info.deviceMessages.isEmpty)
        }
        info.faults = 0
        XCTAssertTrue(info.ready)
    }
    func testVersionChecks() throws {
        let stable = try JSONDecoder().decode(
            Release.self, from: Data(#"{"tag_name":"v2.10.0","draft":false,"prerelease":false}"#.utf8))
        XCTAssertTrue(stable.newer(than: "2.9"))
        XCTAssertFalse(stable.newer(than: "2.10"))
        XCTAssertFalse(stable.newer(than: "3.0"))
        XCTAssertNil(Release.version("v3.0-rc"))
        XCTAssertNil(Release.version("2.0.0/extra"))
    }
    func testDecodeExistingProfiles() throws {
        let old = Profile()
        let bytes = try JSONEncoder().encode(old)
        let decoded = try JSONDecoder().decode(Profile.self, from: bytes)
        XCTAssertEqual(decoded.grid, .single)
        XCTAssertEqual(decoded.edge, .off)
        XCTAssertFalse(decoded.advancedTone)
    }
}
