import PrintCore
import SwiftUI

struct LayoutControls: View {
    @EnvironmentObject var m: Manager
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(
                "Макет",
                selection: Binding(
                    get: { m.profile.grid },
                    set: { v in
                        m.profile.layout = v
                        if v != .single { m.profile.coursework = false }
                    })
            ) {
                ForEach(SheetLayout.allCases) { Text($0.title).tag($0) }
            }
            if m.profile.grid != .booklet {
                Picker(
                    "Переворот", selection: Binding(get: { m.profile.edge }, set: { m.profile.binding = $0 })
                ) {
                    ForEach(BindingEdge.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            if m.profile.edge != .off {
                Label(
                    m.profile.grid == .booklet
                        ? "Макет под сгиб A5. Пустые страницы добавятся до кратности четырём. Переворот по короткому краю."
                        : "Два прохода, по одному комплекту. Перед оборотами менеджер подскажет, как перевернуть бумагу.",
                    systemImage: "arrow.triangle.2.circlepath"
                )
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Toggle(
                isOn: Binding(
                    get: { m.profile.coursework == true },
                    set: { enabled in
                        m.profile.coursework = enabled
                        if enabled { m.profile.layout = .single }
                    })
            ) { Label("Курсовая", systemImage: "rectangle.dashed") }
            .toggleStyle(.switch).controlSize(.small)
            if m.profile.coursework == true {
                Text(
                    "Проверка рамок на каждом листе. Ручной сдвиг и масштаб временно отключены. Пропорции сохраняются."
                ).font(.caption).foregroundStyle(.secondary)
                if let p = m.proof {
                    let affected = p.pages.indices.filter { p.pages[$0].edges != 0 }
                    let frames = p.pages.filter { $0.frame }.count
                    LabeledContent("Найдено рамок", value: "\(frames) из \(p.pages.count)").font(.callout)
                    if !affected.isEmpty {
                        Button("Показать следующий край (\(affected.count))") {
                            m.index = affected.first { $0 > m.index } ?? affected[0]
                            m.showEdges = true
                        }.buttonStyle(.link)
                    }
                    if frames < p.pages.count {
                        Button("Проверить лист без рамки") {
                            let indices = p.pages.indices.filter { !p.pages[$0].frame }
                            m.index = indices.first { $0 > m.index } ?? indices.first ?? 0
                        }.buttonStyle(.link)
                    }
                }
            }
        }
    }
}

struct ToneControls: View {
    @EnvironmentObject var m: Manager
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Экономия на изображении")
                Spacer()
                Text(m.profile.savings.fmt(0) + "%").fontWeight(.semibold).foregroundStyle(Color.pine)
                    .monospacedDigit()
            }
            Slider(
                value: Binding(get: { m.profile.savings }, set: { m.profile.saving = $0.rounded() }), in: 0...50
            )
            .accessibilityLabel("Экономия на изображении").controlSize(.small)
            if m.profile.savings > 0 {
                Toggle(
                    "Сохранять тёмные штрихи текста",
                    isOn: Binding(get: { m.profile.protectInk != false }, set: { m.profile.protectInk = $0 }))
            }
            Toggle(
                "Убрать серый фон сканов",
                isOn: Binding(get: { m.profile.cleanScan == true }, set: { m.profile.cleanScan = $0 }))
            if let saving = m.proof?.savingEstimate {
                let text = saving >= 0 ? "Меньше чёрных точек" : "Больше чёрных точек"
                LabeledContent(text, value: abs(saving).fmt(1) + "%").font(.callout.weight(.medium))
                    .foregroundStyle(Color.pine)
            }
            Text(
                "Ползунок осветляет изображение до печати. Для тонких деталей проверьте результат в режиме «До / После»."
            ).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct FlipInstructions: View {
    @EnvironmentObject var m: Manager
    @State private var leave = false
    let proof: Proof
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Второй проход", systemImage: "arrow.triangle.2.circlepath").font(.title3.bold())
            if m.turn?.failed == true {
                Text(
                    "Первый проход прерван или количество листов не совпало. Проверьте стопку. Автоматического повтора не будет."
                ).foregroundStyle(.orange)
            } else if !m.readyToTurn {
                ProgressView().controlSize(.small)
                Text(
                    "Завершите печать лицевых сторон и дождитесь освобождения очереди. Не закрывайте приложение до конца второго прохода."
                )
                Button("Показать очередь") { m.page = .log }
            } else {
                let backs = proof.pages.count / 2
                let index = m.reverseOrder ? (backs - 1) * 2 : 0
                Text(
                    "1. Возьмите \(backs) листов. "
                        + (proof.pages.count % 2 == 1
                            ? "Отложите последнюю непарную страницу." : "Сохраните порядок листов."))
                Text(
                    "2. Переверните стопку "
                        + (proof.profile.edge == .long
                            ? "по длинному краю, как страницу книги." : "по короткому краю, как в блокноте."))
                Text("3. Положите бумагу чистой стороной вверх. Сверьте порядок с первым листом.")
                Picker("Стопка", selection: $m.reverseOrder) {
                    Text("С начала").tag(false)
                    Text("С конца").tag(true)
                }.pickerStyle(.segmented)
                Text(
                    "Сначала лицевая сторона \(proof.sides[index].title), на обороте \(proof.sides[index+1].title)."
                ).fontWeight(.medium)
                Button("Показать этот оборот") { m.index = index + 1 }.buttonStyle(.link)
                if proof.profile.grid == .booklet {
                    Text("После печати вложите листы один в другой и согните посередине.").foregroundStyle(
                        .secondary)
                }
            }
            Divider()
            Button("Выйти без печати оборотов...") { leave = true }.buttonStyle(.link)
        }
        .fixedSize(horizontal: false, vertical: true)
        .alert("Завершить работу с оборотами?", isPresented: $leave) {
            Button("Остаться", role: .cancel) {}
            Button("Выйти") {
                m.turn = nil
                m.reverseOrder = false
            }
        } message: {
            Text("Уже переданное задание останется в очереди.")
        }
    }
}

struct EdgeOverlay: View {
    let mask: Int
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let values = [
                (1, CGRect(x: 0, y: 0, width: w * 0.03, height: h)),
                (2, CGRect(x: 0, y: 0, width: w, height: h * 0.022)),
                (4, CGRect(x: w * 0.97, y: 0, width: w * 0.03, height: h)),
                (8, CGRect(x: 0, y: h * 0.978, width: w, height: h * 0.022)),
            ]
            for (bit, rect) in values where mask & bit != 0 {
                context.fill(Path(rect), with: .color(.red.opacity(0.23)))
            }
            let area = CGRect(x: w * 0.03, y: h * 0.022, width: w * 0.94, height: h * 0.956)
            context.stroke(
                Path(area), with: .color(.teal.opacity(0.92)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }.allowsHitTesting(false)
    }
}
