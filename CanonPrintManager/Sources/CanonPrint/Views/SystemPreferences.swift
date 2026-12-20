import PrintCore
import SwiftUI

struct SystemPreferences: View {
    @EnvironmentObject var m: Manager
    @AppStorage("showPrinterMenu") private var showMenu = true
    @AppStorage("cpmTheme") private var theme = "Системная"
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Panel {
                Head("Менеджер и macOS")
                Picker("Оформление", selection: $theme) {
                    ForEach(["Системная", "Светлая", "Тёмная"], id: \.self) { Text($0).tag($0) }
                }
                Toggle("Показывать принтер в строке меню", isOn: $showMenu)
                Toggle("Уведомления о печати", isOn: Binding(get: { m.notify }, set: { m.requestAlerts($0) }))
                Text(
                    "Когда менеджер запущен, он может сообщать о завершении заданий, проблемах и низком остатке тонера или бумаги."
                )
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Panel {
                Head("Обновления")
                Toggle("Проверять GitHub раз в день", isOn: $m.autoUpdates)
                Text(m.checking ? "Проверяем GitHub..." : m.updateMessage).foregroundStyle(.secondary)
                HStack {
                    Button("Проверить сейчас") { Task { await m.checkVersion() } }.disabled(m.checking)
                    Link(m.available ? "Скачать обновление" : "Релизы", destination: Release.url)
                }
                Text(
                    "При проверке менеджер запрашивает номер выпуска в GitHub. Документы и журнал остаются на Mac. Установка по вашему подтверждению."
                )
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension View {
    @ViewBuilder func printPrimary() -> some View {
        if #available(macOS 26, *) {
            self.buttonStyle(.glassProminent).tint(.pine)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }
    @ViewBuilder func printSecondary() -> some View {
        if #available(macOS 26, *) { self.buttonStyle(.glass) } else { self.buttonStyle(.bordered) }
    }
    @ViewBuilder func printerControls() -> some View {
        if #available(macOS 26, *) { GlassEffectContainer(spacing: 10) { self } } else { self }
    }
}
