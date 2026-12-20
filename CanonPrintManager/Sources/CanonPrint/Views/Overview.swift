import PrintCore
import SwiftUI

struct Metric: View {
    let title: String, value: String, icon: String, note: String
    var accent: Color { icon == "drop" ? .pine : icon == "rublesign.circle" ? .indigo : .blue }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
                    .frame(width: 26, height: 26).background(accent.opacity(0.115), in: Circle())
                Text(title).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            Text(value).font(.system(size: 27, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.58).contentTransition(.numericText())
            Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.78)
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.primary.opacity(0.08)))
    }
}

struct Overview: View {
    @EnvironmentObject var m: Manager
    @State private var today = false
    private var entries: [Entry] {
        today ? m.book.entries.filter { Calendar.current.isDateInToday($0.job.time) } : m.book.entries
    }
    var body: some View {
        let book = m.book
        let info = m.info
        let u = entries.reduce(Usage()) { $0 + book.usage($1) }
        PageBody {
            hero
            if !info.ready && info.checked != nil || m.turn != nil {
                HStack {
                    Label(
                        m.turn == nil ? info.printHint : "Двусторонняя печать в процессе",
                        systemImage: "info.circle")
                    Spacer()
                    Button(m.turn == nil ? "Диагностика" : "К оборотам") {
                        m.page = m.turn == nil ? .health : .preview
                    }.buttonStyle(.link)
                }.padding(.horizontal, 4)
            }
            VStack(spacing: 12) {
                HStack {
                    Head("Сводка")
                    Spacer()
                    Picker("Период", selection: $today) {
                        Text("Сегодня").tag(true)
                        Text("Всё время").tag(false)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 176)
                }
                HStack(spacing: 14) {
                    Metric(
                        title: "Отпечатано", value: "\(u.pages) стр.", icon: "doc.on.doc",
                        note: "Заданий - \(entries.count)   ·   Листов - \(u.sheets)")
                    Metric(
                        title: "Расход тонера", value: "≈ " + book.rate.consumption(u), icon: "drop",
                        note: "\(u.units.fmt(1)) стр. при 5% заполнения")
                    Metric(
                        title: "Затраты", value: book.rate.priced ? "≈ " + u.total.rub : "Нет цен",
                        icon: "rublesign.circle", note: book.rate.costNote)
                }
            }
            HStack(alignment: .top, spacing: 14) {
                supplies
                recent
            }
            HStack {
                Label(
                    info.pending.isEmpty ? "Нет активных заданий" : "В очереди - \(info.pending.count)",
                    systemImage: "tray")
                Spacer()
                if let t = info.checked { Text("Обновлено в " + t.formatted(date: .omitted, time: .standard)) }
                Button("Открыть очередь") { m.page = .log }.buttonStyle(.link)
            }.font(.callout).foregroundStyle(.secondary)
        }
    }

    private var supplies: some View {
        let book = m.book
        return Panel {
            HStack {
                Head("Картридж")
                Spacer()
                Button("Настроить") { m.page = .supply }.buttonStyle(.link)
            }
            HStack(spacing: 15) {
                GaugeRing(level: book.left).frame(width: 86, height: 86)
                VStack(alignment: .leading, spacing: 5) {
                    if let name = book.rate.cartridge {
                        Text(name).font(.callout).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(
                            0.75)
                    }
                    if let remain = book.standardPagesLeft {
                        Text("≈ \(remain) стр.").font(.system(size: 22, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text("При заполнении листа на 5%").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Укажите остаток").font(.headline)
                        Text("Начните с текущего уровня или с новой заправки.").foregroundStyle(.secondary)
                    }
                }.fixedSize(horizontal: false, vertical: true)
            }.frame(minHeight: 90)
            Divider()
            HStack {
                Label("Бумага A4", systemImage: "square.stack.3d.up").foregroundStyle(.secondary)
                Spacer()
                Button(book.paperLeft.map { "≈ \($0) л." } ?? "Задать запас") { m.page = .materials }
                    .buttonStyle(.link)
            }.font(.callout)
        }
    }
    private var recent: some View {
        Panel {
            HStack {
                Head("Последние задания")
                Spacer()
                Button("История") { m.page = .log }.buttonStyle(.link)
            }
            VStack(spacing: 12) {
                ForEach(m.book.entries.prefix(4)) { e in
                    HStack(spacing: 9) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.pine)
                        Text("№\(e.job.number)").fontWeight(.medium)
                        Text(e.job.time.stamp).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(e.job.pages > 0 ? "\(e.job.pages) стр." : "Без счётчика").monospacedDigit()
                    }.help(e.method)
                }
                if m.book.entries.isEmpty {
                    Text("Здесь появятся завершённые задания.").foregroundStyle(.secondary)
                }
            }.frame(minHeight: 134, alignment: .top)
        }
    }
    private var hero: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 13) {
                Button {
                    m.page = .health
                } label: {
                    HStack(spacing: 7) {
                        Circle().fill(m.info.ready ? Color.green : Color.orange).frame(width: 8, height: 8)
                        Text(m.info.connection).fontWeight(.medium)
                        Text("·  " + m.info.description).foregroundStyle(.secondary)
                    }.font(.callout).lineLimit(1).minimumScaleFactor(0.82)
                        .padding(.vertical, 6).padding(.horizontal, 11)
                        .background(.background.opacity(0.56), in: Capsule())
                }.buttonStyle(.plain).help("Проверить состояние принтера")
                VStack(alignment: .leading, spacing: 5) {
                    Text("Canon LBP2900B").font(.system(size: 34, weight: .bold, design: .rounded)).lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(
                        m.info.matches
                            ? "A4    ·    600 dpi    ·    Драйвер " + m.info.version
                            : "A4    ·    600 dpi    ·    USB"
                    ).foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Button {
                        m.open()
                    } label: {
                        Label("Открыть файл", systemImage: "folder")
                    }.printPrimary()
                    Button {
                        m.loadSample()
                    } label: {
                        Label("Пробный лист", systemImage: "doc.text")
                    }
                    .printSecondary().help("Посмотреть лист до печати")
                }.controlSize(.large).printerControls().padding(.top, 5).fixedSize().disabled(
                    m.turn != nil || m.sending)
            }.layoutPriority(1)
            Spacer(minLength: 2)
            if let img = NSImage(named: "Printer") {
                Image(nsImage: img).resizable().scaledToFit().frame(maxWidth: 292, maxHeight: 195)
                    .shadow(color: .black.opacity(0.13), radius: 12, y: 9).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 26).padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 211)
        .background { PrinterBackdrop() }
        .clipShape(RoundedRectangle(cornerRadius: 23))
        .overlay(RoundedRectangle(cornerRadius: 23).stroke(.primary.opacity(0.06)))
    }
}

struct PrinterBackdrop: View {
    @Environment(\.colorScheme) var theme
    private var palette: [Color] {
        if theme == .dark {
            return [
                Color(red: 0.065, green: 0.166, blue: 0.18), Color(red: 0.085, green: 0.255, blue: 0.26),
                Color(red: 0.1, green: 0.22, blue: 0.32),
            ]
        }
        return [
            Color(red: 0.87, green: 0.97, blue: 0.945), Color(red: 0.76, green: 0.93, blue: 0.92),
            Color(red: 0.76, green: 0.86, blue: 0.96),
        ]
    }
    var body: some View {
        LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                Canvas { ctx, size in
                    let center = CGPoint(x: size.width - 175, y: size.height * 0.52)
                    for d: CGFloat in [235, 302, 391, 514] {
                        let ring = Path(
                            ellipseIn: CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d))
                        ctx.stroke(
                            ring, with: .color(.white.opacity(theme == .dark ? 0.095 : 0.46)), lineWidth: 1)
                    }
                    let pad = CGRect(x: center.x - 116, y: center.y - 116, width: 232, height: 232)
                    ctx.fill(Path(ellipseIn: pad), with: .color(.white.opacity(0.11)))
                }.accessibilityHidden(true)
            }
    }
}
struct GaugeRing: View {
    let level: Double?
    var body: some View {
        let accent: Color = (level ?? 100) <= 10 ? .orange : .pine
        ZStack {
            Circle().stroke(.secondary.opacity(0.13), lineWidth: 8)
            Circle().trim(from: 0, to: max(0, min(1, (level ?? 0) / 100)))
                .stroke(accent.gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(
                    .degrees(-90))
            if let level {
                Text(level.fmt(1) + "%").font(
                    .system(size: 16, weight: .bold, design: .rounded).monospacedDigit()
                )
                .minimumScaleFactor(0.66).lineLimit(1).padding(5)
            } else {
                Image(systemName: "drop").font(.system(size: 28, weight: .light)).foregroundStyle(.secondary)
            }
        }.padding(5)
    }
}
