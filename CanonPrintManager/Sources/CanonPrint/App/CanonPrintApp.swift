import SwiftUI
import PrintCore

@main
struct CanonPrintApp: App {
    @StateObject private var store = Manager()
    var body: some Scene {
        Window("Canon Print Manager", id:"main") {
            ContentView()
                .environmentObject(store)
                .task { await store.run() }
                .onOpenURL { store.load($0) }
        }
        .defaultSize(width:1120,height:755)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("Открыть файл...") { store.open() }.keyboardShortcut("o")
                Button("Пробный лист") { store.loadSample() }.keyboardShortcut("t", modifiers:[.command,.shift])
            }
            CommandGroup(replacing:.printItem) {
                Button("Печать...") { store.confirmPrint() }.keyboardShortcut("p").disabled(!store.printable)
            }
        }
    }
}
