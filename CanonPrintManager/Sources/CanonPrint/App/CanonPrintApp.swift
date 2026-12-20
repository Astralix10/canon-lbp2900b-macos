import PrintCore
import SwiftUI

@main
struct CanonPrintApp: App {
    @StateObject private var store = Manager()
    @AppStorage("showPrinterMenu") private var showMenu = true
    @AppStorage("cpmTheme") private var theme = "Системная"
    var body: some Scene {
        Window("Canon Print Manager", id: "main") {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(theme == "Светлая" ? .light : theme == "Тёмная" ? .dark : nil)
                .task { store.start() }
                .onOpenURL { store.load($0) }
        }
        .defaultSize(width: 1150, height: 775)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Открыть файл...") { store.open() }.keyboardShortcut("o").disabled(
                    store.turn != nil || store.sending)
                Button("Пробный лист") { store.loadSample() }.keyboardShortcut(
                    "t", modifiers: [.command, .shift]
                ).disabled(store.turn != nil || store.sending)
            }
            CommandGroup(replacing: .printItem) {
                Button("Печать...") { store.confirmPrint() }.keyboardShortcut("p").disabled(!store.printable)
            }
        }
        MenuBarExtra("Canon LBP2900B", systemImage: "printer", isInserted: $showMenu) {
            QuickMenu().environmentObject(store)
                .preferredColorScheme(theme == "Светлая" ? .light : theme == "Тёмная" ? .dark : nil)
        }.menuBarExtraStyle(.window)
    }
}
