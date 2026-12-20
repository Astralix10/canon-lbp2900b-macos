import PrintCore
import SwiftUI

struct StatusRow: View {
    let title: String, message: String, icon: String
    let ok: Bool?
    init(_ title: String, _ message: String, _ icon: String, _ ok: Bool?) {
        self.title = title
        self.message = message
        self.icon = icon
        self.ok = ok
    }
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Color.pine).frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.medium)
                Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(
                    horizontal: false, vertical: true)
            }
            Spacer()
            Image(
                systemName: ok == nil
                    ? "minus.circle" : ok == true ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
            )
            .foregroundStyle(ok == nil ? Color.secondary : ok == true ? Color.pine : .orange)
            .accessibilityLabel(ok == nil ? "Нет данных" : ok == true ? "Норма" : "Требуется проверка")
        }
    }
}

struct HealthView: View {
    @EnvironmentObject var m: Manager
    @State private var resume = false
    @State private var sheet = CheckSheet.standard
    private var info: Spool { m.info }
    private var canResume: Bool {
        info.matches && info.result == 0 && info.usb == 1 && info.faults & 15 == 0
            && (info.state == 5 || !info.accepting)
    }
    var body: some View {
        PageBody {
            HStack(spacing: 16) {
                Image(systemName: info.ready ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 36, weight: .medium)).foregroundStyle(info.ready ? Color.pine : .orange)
                VStack(alignment: .leading, spacing: 5) {
                    Text(info.ready ? "Принтер подключён" : "Проверьте принтер").font(.title2.bold())
                    Text(info.printHint).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await m.refresh() }
                } label: {
                    Label("Проверить", systemImage: "arrow.clockwise")
                }
                .disabled(m.busy).controlSize(.large)
            }.padding(.horizontal, 4)
            HStack(alignment: .top, spacing: 16) {
                Panel {
                    Head("Соединение")
                    StatusRow("USB", info.connection, "cable.connector", info.usb < 0 ? nil : info.usb == 1)
                    Divider()
                    StatusRow(
                        "Драйвер",
                        info.matches ? "LBP2900B USB   ·   " + info.version : "Проверьте очередь LBP2900B_USB",
                        "cpu", info.matches)
                    Divider()
                    StatusRow(
                        "Очередь CUPS", info.description, "tray.2",
                        info.result == 0 && info.state != 5 && info.accepting)
                    Divider()
                    StatusRow(
                        "Движение заданий",
                        info.stalled || m.frozenJob
                            ? "Есть задержка. Проверьте бумагу и статус задания."
                            : "В очереди - \(info.queued)", "clock",
                        info.result == 0 ? !info.stalled && !m.frozenJob : nil)
                    HStack {
                        Button("Открыть очередь") { m.page = .log }
                        if canResume {
                            Button("Возобновить...") { resume = true }.disabled(m.recovering)
                        }
                    }
                }
                VStack(spacing: 16) {
                    Panel {
                        Head("Сигналы принтера")
                        if info.result == 0 && info.matches && info.usb == 1 {
                            if info.deviceMessages.isEmpty {
                                Label("Система не сообщает об ошибках", systemImage: "checkmark.circle")
                                    .foregroundStyle(Color.pine)
                            }
                            ForEach(info.deviceMessages, id: \.self) { message in
                                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                            }
                        } else {
                            Text("Сейчас сигналов нет. Подключите устройство и проверьте очередь.")
                        }
                        Text(
                            "Драйвер сообщает об отсутствии бумаги во время задания. Замятие, крышку и картридж можно проверить, только если CUPS передаёт эти события."
                        )
                        .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                    Panel {
                        Head("Расход из других программ")
                        let cache = FileManager.default.isReadableFile(atPath: MeterReport.directory.path)
                        let enabled = info.driver == 110 && cache
                        StatusRow(
                            "Подсчёт чёрных точек",
                            enabled
                                ? "Драйвер 1.1.0 и папка счётчиков доступны."
                                : "Нужен драйвер 1.1.0 с доступом к счётчикам для этого пользователя.",
                            "circle.lefthalf.filled", enabled ? true : nil)
                        Text(
                            "Заданий с данными драйвера - \(m.book.entries.filter{$0.job.meter != nil}.count). Для остальных используется предпросмотр или заданное среднее."
                        ).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            Panel {
                Head("Проверка качества")
                Picker("Лист", selection: $sheet) {
                    ForEach(CheckSheet.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
                HStack(spacing: 20) {
                    Text(sheet.hint).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
                    Spacer()
                    Button("Предпросмотр") { m.openCheck(sheet) }.buttonStyle(.borderedProminent)
                        .disabled(m.turn != nil || m.sending)
                }
                Text("Открытие листа не запускает печать. Для тестов используются стандартные параметры.").font(
                    .caption
                ).foregroundStyle(.secondary)
            }
        }
        .alert("Возобновить очередь LBP2900B_USB?", isPresented: $resume) {
            Button("Отмена", role: .cancel) {}
            Button("Возобновить") { m.resumeQueue() }
        } message: {
            Text(
                "Ожидающие задания могут начать печататься. Менеджер не удаляет задания и не отправляет их повторно."
            )
        }
    }
}
