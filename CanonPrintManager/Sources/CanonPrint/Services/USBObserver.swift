import Foundation
import IOKit

// Only observe IOKit events. Never open a USB interface being used by CUPS.
final class USBObserver {
    static let changed = Notification.Name("CanonPrint.usbDevicesChanged")
    private let port: IONotificationPortRef
    private var iterators = [io_iterator_t]()

    init?() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return nil }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)
        for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            guard let match = IOServiceMatching("IOUSBHostDevice") else { return nil }
            let result = IOServiceAddMatchingNotification(port, event, match, { _, iterator in
                USBObserver.drain(iterator)
                NotificationCenter.default.post(name: USBObserver.changed, object: nil)
            }, nil, &iterator)
            guard result == KERN_SUCCESS else { return nil }
            iterators.append(iterator)
            Self.drain(iterator)
        }
    }

    private static func drain(_ iterator: io_iterator_t) {
        while true {
            let item = IOIteratorNext(iterator)
            if item == 0 { break }
            IOObjectRelease(item)
        }
    }

    deinit {
        for iterator in iterators { IOObjectRelease(iterator) }
        IONotificationPortDestroy(port)
    }
}
