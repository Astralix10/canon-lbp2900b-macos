import XCTest
@testable import PrintCore
import CoreGraphics

final class CoreTests:XCTestCase {
    let now=Date(timeIntervalSince1970:1700000000)
    func ticket(_ n:Int,_ state:Int=9,_ pages:Int=1)->Ticket {
        Ticket(number:n,created:now,time:now,state:state,pages:pages)
    }
    func testImport() {
        var l=Ledger()
        let jobs=[ticket(75),ticket(77),ticket(78),ticket(79,9,6),ticket(80,7),ticket(81,8),ticket(82,5)]
        XCTAssertTrue(l.importJobs(jobs))
        XCTAssertFalse(l.importJobs(jobs))
        XCTAssertEqual(l.all.pages,9)
        XCTAssertEqual(l.entries.count,4)
        l.importJobs([ticket(79,9,8)])
        XCTAssertEqual(l.all.pages,11)
    }
    func testReceipt() {
        var l=Ledger()
        l.record(Receipt(number:2,sent:now,coverage:10,eco:false,expected:3,test:false))
        l.importJobs([ticket(2,5,1)])
        XCTAssertEqual(l.all.pages,0)
        l.importJobs([ticket(2,9,3)])
        XCTAssertEqual(l.all.weight,0.3,accuracy:0.0001)
        var repeatJob=ticket(2); repeatJob.created=now.addingTimeInterval(3600)
        l.importJobs([repeatJob])
        XCTAssertEqual(l.all.weight,0.35,accuracy:0.0001)
    }
    func testCalibration() throws {
        var l=Ledger()
        l.rate.refillPrice=500; l.rate.packPrice=300; l.rate.economyDiscount=25
        let u=l.rate.calculate(pages:20,coverage:10,economy:true)
        XCTAssertEqual(u.toner,7.5); XCTAssertEqual(u.paper,12); XCTAssertEqual(u.weight,1.5)
        XCTAssertNil(l.left)
        l.refills.append(Refill(date:now,percent:50,rate:l.rate,correction:false))
        l.importJobs([ticket(4,9,200)])
        XCTAssertEqual(l.left,40)
        XCTAssertEqual(l.pagesLeft,800)
        l.refills.append(Refill(date:now.addingTimeInterval(1),percent:100,rate:l.rate,correction:false))
        XCTAssertEqual(l.left,100); XCTAssertEqual(l.all.pages,200)
        let encoded=try JSONEncoder().encode(l)
        XCTAssertEqual(try JSONDecoder().decode(Ledger.self,from:encoded).left,100)
    }
    func testInvalidRate() {
        var r=Calibration(); r.yield=0
        XCTAssertFalse(r.valid)
        r.yield=2000; r.packCount=0
        XCTAssertFalse(r.valid)
    }
    func testTone() {
        var p=Profile()
        XCTAssertEqual(p.adjustment,Array(UInt8.min...UInt8.max))
        p.quality = .draft
        XCTAssertGreaterThan(p.adjustment[0],0); XCTAssertEqual(p.adjustment[255],255)
    }
    func sample() throws -> Data {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf:root.appendingPathComponent("Assets/TestSheet.pdf"))
    }
    func testSheet() throws {
        let source=try sample()
        let doc=try Render.proof(source:source,profile:Profile())
        XCTAssertEqual(doc.pdf,source)
        XCTAssertEqual(doc.pages.count,1)
        XCTAssertGreaterThan(doc.coverage,0)
        XCTAssertLessThan(doc.coverage,50)
        XCTAssertEqual(doc.pages[0].scale,100)
        print("sample area",doc.coverage,doc.pages[0].dots)
    }
    func testQuality() throws {
        var p=Profile()
        let source=try sample()
        let normal=try Render.proof(source:source,profile:p)
        p.quality = .draft; p.economy=true
        let draft=try Render.proof(source:source,profile:p)
        XCTAssertLessThan(draft.coverage,normal.coverage)
        p.quality = .fine; p.contrast=16; p.dx=1; p.scale=97; p.margin=2
        let fine=try Render.proof(source:source,profile:p)
        XCTAssertGreaterThan(fine.coverage,draft.coverage)
    }
    func testInvalidFile() {
        XCTAssertThrowsError(try Render.proof(source:Data(),profile:Profile()))
    }
    func testThinFramesBlankRange() throws {
        let src=try Render.create { ctx in
            for i in 0..<3 {
                ctx.beginPDFPage(nil)
                if i != 1 {
                    ctx.setStrokeColor(gray:0,alpha:1)
                    ctx.setLineWidth(0.13)
                    ctx.stroke(CGRect(x:50,y:14.1,width:531,height:814))
                }
                ctx.endPDFPage()
            }
        }
        let proof=try Render.proof(source:src,profile:Profile())
        XCTAssertEqual(proof.pages.count,3)
        XCTAssertEqual(proof.pages[1].dots,0)
        // 814 pt plus the rasterized strokes occupy 6786 rows. The safe height is 6716.
        let expected = Double(6716 * 10000 / 6786) / 100
        XCTAssertEqual(proof.pages[0].scale,expected)
        XCTAssertEqual(proof.pages[0].dots,proof.pages[2].dots)
        XCTAssertGreaterThan(try XCTUnwrap(proof.pages[2].inset),1.35)
        let excerpt=try Render.proof(source:src,profile:Profile(),range:2...3)
        XCTAssertEqual(excerpt.pages.count,2); XCTAssertEqual(excerpt.pages[0].dots,0)
        XCTAssertThrowsError(try Render.proof(source:src,profile:Profile(),range:2...4))
    }
    func testReferenceFileIfProvided() throws {
        guard let path=ProcessInfo.processInfo.environment["CPM_TEST_PDF"] else { throw XCTSkip("No local reference selected") }
        let src=try Data(contentsOf:URL(fileURLWithPath:path))
        let proof=try Render.proof(source:src,profile:Profile())
        XCTAssertEqual(proof.pdf,src)
        XCTAssertEqual(proof.pages.count,36)
        for page in proof.pages {
            XCTAssertEqual(page.scale,99)
            XCTAssertGreaterThan(try XCTUnwrap(page.inset),1.35)
        }
        XCTAssertTrue(proof.pages.allSatisfy{ $0.frame && $0.edges != 0 })
        print("actual frames",proof.pages.filter{$0.frame}.count,"edges",proof.pages.filter{$0.edges != 0}.count)
        print("verified 36 pages, mean %",proof.coverage,"black dots",proof.pages.reduce(0){$0+$1.dots})
    }
}
