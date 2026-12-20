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
