#if DEBUG
import SwiftUI
import PrintCore

// Local QA captures the application's own content view. No screen access and no print calls.
@MainActor enum Demo {
    static func startIfRequested(_ window:NSWindow,_ m:Manager) {
        let args=ProcessInfo.processInfo.arguments
        guard let i=args.firstIndex(of:"--snapshots"),args.indices.contains(i+1) else { return }
        let folder=URL(fileURLWithPath:args[i+1],isDirectory:true)
        Task {
            func pause(_ duration:UInt64=600) async { try? await Task.sleep(nanoseconds:duration*1_000_000) }
            @MainActor func shot(_ name:String) {
                guard let v=window.contentView else {return}
                v.layoutSubtreeIfNeeded()
                guard let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds) else { return }
                v.cacheDisplay(in:v.bounds,to:rep)
                try? rep.representation(using:.png,properties:[:])?.write(to:folder.appendingPathComponent(name+".png"))
            }
            await pause(1500)
            m.page = .overview
            await pause(); shot("overview")
            m.loadSample()
            for _ in 0..<90 where m.rendering { await pause(180) }
            await pause(); shot("proof")
            m.profile.saving=28; m.profile.cleanScan=true
            await pause()
            for _ in 0..<90 where m.rendering {await pause(180)}
            await pause();shot("tone")
            m.profile=m.book.profiles[0]
            m.openCheck(.duplex)
            await pause()
            for _ in 0..<90 where m.rendering {await pause(180)}
            await pause();shot("duplex")
            for (p,name) in [(SectionID.supply,"ink"),(.log,"history"),(.charts,"stats"),(.settings,"settings"),(.materials,"paper"),(.health,"health")] {
                m.page=p; await pause(); shot(name)
            }
            window.setContentSize(NSSize(width:965,height:655))
            m.page = .overview; await pause(); shot("small")
            m.page = .preview; await pause(); shot("preview-small")
            window.setContentSize(NSSize(width:1120,height:755))
            m.page = .overview
            await pause(150)
            NSApp.terminate(nil)
        }
    }
}
#endif
