import PrintCore
import SwiftUI

struct StockView: View {
    @EnvironmentObject var m: Manager
    @State private var paper = 500.0
    @State private var calibration: Double?
    var body: some View {
        let cycles = m.book.cycles
        PageBody {
            HStack(alignment: .top, spacing: 16) {
                Panel {
                    Label("Бумага A4", systemImage: "square.stack.3d.up").font(.headline)
                    if let left = m.book.paperLeft, let stock = m.book.paper {
                        Text("≈ \(left) листов").font(.title.bold().monospacedDigit())
                        ProgressView(value: Double(left), total: Double(max(1, stock.sheets))).tint(.pine)
                        Text("В начале - \(stock.sheets) л.   ·   \(stock.start.stamp)").font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Укажите фактический запас, чтобы начать отсчёт.").foregroundStyle(.secondary)
                    }
                    NumberRow(name: "Сейчас в запасе", value: $paper, unit: "л.")
                    HStack {
                        Button("Задать остаток") {
                            m.book.paper = PaperStock(sheets: Int(paper))
                            m.save()
                        }
                        .disabled(!(0...1_000_000).contains(paper) || paper.rounded() != paper)
                        Button("+ \(Int(m.book.rate.packCount)) л.") {
                            let new = min(1_000_000, (m.book.paperLeft ?? 0) + Int(m.book.rate.packCount))
                            m.book.paper = PaperStock(sheets: new)
                            paper = Double(new)
                            m.save()
                        }
                    }
                    Text(
                        "Счётчик вычитает листы из завершённых заданий. Второй проход двусторонней печати в менеджере не расходует новую бумагу."
                    ).font(.caption).foregroundStyle(.secondary)
                }
                Panel {
                    Label("Ресурс при 5%", systemImage: "drop").font(.headline)
                    Text("\(Int(m.book.rate.yield)) стр.").font(.title.bold().monospacedDigit())
                    Text(m.book.rate.cartridge ?? "Свои параметры").foregroundStyle(.secondary)
                    Text(
                        "При установке полного картриджа нажмите «Новая заправка». После его полного расхода и следующей заправки менеджер предложит ресурс по истории."
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    Button("Открыть картридж") { m.page = .supply }.buttonStyle(.link)
                }
            }
            Panel {
                Head("История картриджей и заправок")
                if cycles.isEmpty {
                    Text("Записи появятся после первой отметки уровня.").foregroundStyle(.secondary)
                }
                ForEach(Array(cycles.enumerated().reversed()), id: \.element.id) { index, c in
                    Divider()
                    HStack(spacing: 18) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(c.refill.rate.cartridge ?? "Свои параметры").fontWeight(.medium)
                            Text(c.refill.date.stamp + " - " + (c.end?.stamp ?? "сейчас")).font(.caption)
                                .foregroundStyle(.secondary)
                            Text(
                                c.refill.correction ? "Остаток \(c.refill.percent.fmt(1))%" : "Полная заправка"
                            ).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        column("Сторон", String(c.usage.pages))
                        column("При 5%", c.usage.units.fmt(1))
                        column("Ресурс", String(Int(c.refill.rate.yield)))
                        if let candidate = c.candidate, index + 1 < cycles.count,
                            !cycles[index + 1].refill.correction
                        {
                            Button("Калибровать...") { calibration = candidate }
                        }
                    }
                }
                Text(
                    "Калибровка доступна между двумя полными заправками. Применяйте её только если предыдущий картридж был израсходован до конца."
                ).foregroundStyle(.secondary).font(.caption)
            }
        }.onAppear { paper = Double(m.book.paperLeft ?? Int(m.book.rate.packCount)) }
            .alert(
                "Применить ресурс \(Int(calibration ?? 0)) стр.?",
                isPresented: Binding(get: { calibration != nil }, set: { if !$0 { calibration = nil } })
            ) {
                Button("Отмена", role: .cancel) {}
                Button("Применить") {
                    if let value = calibration {
                        m.book.rate.yield = value
                        m.book.rate.calibrated = true
                        m.save()
                    }
                }
            } message: {
                Text("Менеджер пересчитает текущий остаток и оценки расхода по этому ресурсу.")
            }
    }
    func column(_ label: String, _ value: String) -> some View {
        VStack(alignment: .trailing, spacing: 5) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }.frame(minWidth: 62, alignment: .trailing)
    }
}
struct Reports: View {
    @EnvironmentObject var m: Manager
    @State private var date = Date()
    @State private var annual = false
    var body: some View {
        Panel {
            HStack(spacing: 14) {
                Head("Отчёт")
                Picker("Период", selection: $annual) {
                    Text("Месяц").tag(false)
                    Text("Год").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 162)
                DatePicker("Дата", selection: $date, in: ...Date(), displayedComponents: .date).labelsHidden()
                Spacer()
                Button {
                    m.exportReport(year: annual, date: date)
                } label: {
                    Label("Сохранить CSV", systemImage: "square.and.arrow.down")
                }
            }
            Text(
                "За весь выбранный " + (annual ? "год" : "месяц")
                    + ". В отчёте только счётчики и расчёты без имён файлов."
            ).font(.caption).foregroundStyle(.secondary)
        }
    }
}
