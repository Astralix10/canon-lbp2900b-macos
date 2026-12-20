import PrintCore
import SwiftUI

struct QuickMenu: View {
    @EnvironmentObject var m: Manager
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "printer.fill").font(.title2).foregroundStyle(Color.pine)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Canon LBP2900B").font(.headline)
                    HStack(spacing: 5) {
                        Circle().fill(m.info.ready ? Color.green : .orange).frame(width: 7, height: 7)
                        Text(m.info.ready ? m.info.description : m.info.connection).font(.caption)
                    }
                }
                Spacer()
                Button {
                    Task { await m.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless).disabled(m.busy).help("Обновить")
            }
            if !m.info.ready { Text(m.info.printHint).font(.callout).foregroundStyle(.secondary) }
            Divider()
            HStack {
                Text("Тонер").fontWeight(.medium)
                Spacer()
                Text(m.book.left.map { $0.fmt(1) + "%" } ?? "Нет отметки").monospacedDigit()
            }
            if let level = m.book.left {
                ProgressView(value: level, total: 100).tint(.pine)
                if let pages = m.book.standardPagesLeft {
                    Text("Около \(pages) стр. при 5%").foregroundStyle(.secondary).font(.callout)
                }
            }
            let today = m.book.entries.filter { Calendar.current.isDateInToday($0.job.time) }.reduce(0) {
                $0 + $1.job.pages
            }
            LabeledContent("Сегодня", value: "\(today) стр.")
            LabeledContent("В очереди", value: "\(m.info.queued)")
            if let paper = m.book.paperLeft { LabeledContent("Бумага", value: "≈ \(paper) л.") }
            Divider()
            if m.turn != nil { action("Переворот листов", "arrow.triangle.2.circlepath", .preview) }
            action("Открыть менеджер", "macwindow", .overview)
            action("Пробная страница", "doc.text", .preview, true).disabled(m.turn != nil)
            action("Очередь печати", "tray", .log)
            action("Диагностика", "stethoscope", .health)
            Divider()
            Button("Завершить менеджер") { NSApp.terminate(nil) }.buttonStyle(.plain).foregroundStyle(
                .secondary
            ).disabled(m.sending || m.turn != nil)
        }.padding(17).frame(width: 290).tint(.pine)
            .task {
                m.start()
                await m.refresh()
            }
    }
    func action(_ name: String, _ icon: String, _ page: SectionID, _ sample: Bool = false) -> some View {
        Button {
            m.page = page
            if sample { m.loadSample() }
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        } label: {
            Label(name, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading).contentShape(
                Rectangle())
        }.buttonStyle(.plain)
    }
}
