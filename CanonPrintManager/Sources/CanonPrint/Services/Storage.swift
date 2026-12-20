import Foundation
import PrintCore

struct Storage {
    var url:URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("CanonPrintManager").appendingPathComponent("journal.json")
    }
    func read() throws -> Ledger {
        guard FileManager.default.fileExists(atPath:url.path) else { return Ledger() }
        let book=try JSONDecoder().decode(Ledger.self,from:Data(contentsOf:url))
        guard book.rate.valid, !book.profiles.isEmpty,
              book.refills.allSatisfy({ (0...100).contains($0.percent) && $0.rate.valid }),
              book.entries.allSatisfy({(0...1_000_000).contains($0.job.pages) && (0...100).contains($0.coverage ?? 0)}),
              Set(book.entries.map(\.id)).count == book.entries.count else {
            throw PMError.message("В журнале некорректные данные.")
        }
        return book
    }
    func save(_ book:Ledger) throws {
        let dir=url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let data=try JSONEncoder().encode(book)
        try data.write(to:url,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
}

enum Integration {
    static var service:URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/PDF Services/Canon Print Manager.app")
    }
    static var installed:Bool { FileManager.default.fileExists(atPath:service.path) }
    static func enable() throws {
        let fm=FileManager.default
        try fm.createDirectory(at:service.deletingLastPathComponent(),withIntermediateDirectories:true)
        try fm.createSymbolicLink(at:service,withDestinationURL:Bundle.main.bundleURL)
    }
    static func defaults(_ profile:Profile) throws {
        let p=Process()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/lpoptions")
        p.arguments=["-p","LBP2900B_USB","-o","captTonerSave="+(profile.economy ? "True":"False"),
                     "-o","MediaType="+profile.stock.rawValue]
        p.standardOutput=FileHandle.nullDevice
        p.standardError=FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus==0 else { throw PMError.message("macOS не сохранила параметры для очереди.") }
    }
}
