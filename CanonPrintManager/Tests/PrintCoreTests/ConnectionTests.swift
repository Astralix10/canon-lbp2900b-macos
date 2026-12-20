import XCTest
@testable import PrintCore

final class ConnectionTests: XCTestCase {
    func testDetectedQueueReadyAndDisconnect() {
        var info = Spool()
        info.checked = Date()
        info.result = 0
        info.accepting = true
        info.matches = true
        info.state = 3
        for code in [-1, 0, 2, 3] {
            info.usb = code
            XCTAssertFalse(info.ready)
            XCTAssertNotEqual(info.printHint, "Очередь свободна")
        }
        info.usb = 1
        XCTAssertTrue(info.ready)
        XCTAssertEqual(info.connection, "USB подключён")
        info.state = 5
        XCTAssertFalse(info.ready)
        info.state = 3
        info.matches = false
        XCTAssertFalse(info.ready)
    }

    func testCompletedJobFromInstalledFilter() throws {
        guard let input=ProcessInfo.processInfo.environment["CPM_TEST_METER_JOB"],
              let number=Int(input),number>0 else {throw XCTSkip("No completed system job requested")}
        let queue=Spool.read()
        let job=try XCTUnwrap(queue.jobs.last{$0.number==number && $0.completed})
        let report=try XCTUnwrap(job.meter)
        XCTAssertEqual(report.pages,job.pages)
        XCTAssertEqual(queue.driver,110)
        XCTAssertTrue(queue.matches)
        var old=job
        old.meter=nil
        var book=Ledger()
        XCTAssertTrue(book.importJobs([old]))
        XCTAssertTrue(book.importJobs([job]))
        XCTAssertFalse(book.importJobs([job]))
        XCTAssertEqual(book.entries.count,1)
        XCTAssertEqual(book.entries[0].method,"Растр USB")
        XCTAssertEqual(book.entries[0].coverage,report.coverage)
        print("Verified local CUPS filter record and idempotent import")
    }

    func testAttachedDeviceOnlyWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["CPM_TEST_CONNECTED"] == "1" else {
            throw XCTSkip("No hardware check requested")
        }
        let info = Spool.read()
        XCTAssertTrue(info.matches)
        XCTAssertEqual(info.usb, 1)
        XCTAssertTrue(info.ready)
    }
}
