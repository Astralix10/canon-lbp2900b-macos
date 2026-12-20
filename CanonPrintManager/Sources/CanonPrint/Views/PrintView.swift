import PrintCore
import SwiftUI

struct PrintView: View {
    @State private var showPages = false
    @EnvironmentObject var m: Manager
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 14) {
                if m.hasFile { bar }
                ZStack {
                    if m.rendering {
                        VStack(spacing: 12) {
                            ProgressView(value: Double(m.progress), total: Double(max(1, m.progressTotal)))
                                .frame(width: 195)
                            Text("Подготовка страниц   \(m.progress) / \(m.progressTotal)").foregroundStyle(
                                .secondary)
                        }
                    } else if let proof = m.proof, proof.pages.indices.contains(m.index) {
                        let output = proof.pages[m.index]
                        let leaf = m.showOriginal ? proof.original?[m.index] ?? output : output
                        preview(leaf)
                    } else if !m.problem.isEmpty {
                        ContentUnavailableView {
                            Label("Ошибка обработки", systemImage: "exclamationmark.triangle")
                        } description: {
                            Text(m.problem)
                        } actions: {
                            Button("Повторить") { m.schedule() }
                        }
                    } else {
                        empty
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                if let p = m.proof, p.pages.indices.contains(m.index) { controls(p) }
            }
            .padding(16).background(.primary.opacity(0.045))
            Divider()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if m.turn != nil, let proof = m.proof {
                            FlipInstructions(proof: proof)
                        } else {
                            HStack {
                                Head("Параметры A4")
                                Spacer()
                                Stepper("Копий   \(m.copies)", value: $m.copies, in: 1...99).fixedSize()
                                    .disabled(m.profile.edge != .off)
                            }
                            if m.total > 1 { range }
                            Divider()
                            LayoutControls()
                            Divider()
                            ProfileControls()
                        }
                        Divider()
                        estimate
                    }.padding(17)
                }
                Divider()
                VStack(alignment: .leading, spacing: 9) {
                    if !m.info.ready {
                        Label(m.info.printHint, systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        m.confirmPrint()
                    } label: {
                        Text(m.printAction).frame(maxWidth: .infinity)
                    }.printPrimary().controlSize(.large).disabled(!m.printable)
                }.padding(15)
            }.frame(width: 346).disabled(m.sending)
        }
        .sheet(isPresented: $showPages) { if let p = m.proof { SheetNavigator(proof: p) } }
    }
    var empty: some View {
        VStack(spacing: 15) {
            Image(systemName: "doc.viewfinder").font(.system(size: 45, weight: .light)).foregroundStyle(
                Color.pine)
            Text("Предпросмотр печати").font(.title2.bold())
            Text("Перетащите PDF или изображение сюда.\nДокумент останется на Mac.").multilineTextAlignment(
                .center
            ).foregroundStyle(.secondary)
            HStack {
                Button("Открыть файл...") { m.open() }.buttonStyle(.borderedProminent)
                Button("Пробный лист") { m.loadSample() }
            }.controlSize(.large)
        }
    }
    var bar: some View {
        HStack {
            Text(m.filename).font(.headline).lineLimit(1).truncationMode(.middle)
            Spacer()
            if m.proof?.original != nil {
                Picker("Сравнение", selection: $m.showOriginal) {
                    Text("До").tag(true)
                    Text("После").tag(false)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 116)
            }
            Button {
                showPages = true
            } label: {
                Image(systemName: "square.grid.2x2")
            }
            .disabled(m.proof == nil).help("Все стороны и проверка полей")
            Button {
                m.showEdges.toggle()
            } label: {
                Image(systemName: m.showEdges ? "viewfinder.circle.fill" : "viewfinder.circle")
                    .foregroundStyle(m.showEdges ? Color.pine : .secondary)
            }.help("Показать поля и края с риском обрезки")
            Button {
                m.zoom = 1
            } label: {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
            }.help("По размеру окна")
            Button {
                m.zoom = max(1, m.zoom - 0.5)
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }.disabled(m.zoom <= 1)
            Button {
                m.zoom = min(4, m.zoom + 0.5)
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }.disabled(m.zoom >= 4)
        }.buttonStyle(.borderless)
    }
    func preview(_ leaf: Leaf) -> some View {
        GeometryReader { geo in
            let w: CGFloat = min(geo.size.width - 22, (geo.size.height - 22) * 595 / 842) * CGFloat(m.zoom)
            ScrollView([.horizontal, .vertical], showsIndicators: m.zoom > 1) {
                if let image = NSImage(data: leaf.preview) {
                    Image(nsImage: image).resizable().interpolation(.high)
                        .frame(width: w, height: w * 842 / 595)
                        .overlay { if m.showEdges { EdgeOverlay(mask: leaf.edges) } }
                        .shadow(color: .black.opacity(0.19), radius: 6, y: 3)
                        .padding(10).frame(minWidth: geo.size.width, minHeight: geo.size.height)
                        .onTapGesture(count: 2) { m.zoom = m.zoom > 1 ? 1 : 2 }
                        .accessibilityLabel("Лист A4, страница \(m.index+1)")
                }
            }.id(m.index)
        }
    }
    func controls(_ p: Proof) -> some View {
        let leaf = m.showOriginal ? p.original?[m.index] ?? p.pages[m.index] : p.pages[m.index]
        let side = p.sides[m.index]
        return VStack(spacing: 9) {
            if p.pages.count > 3 {
                Slider(
                    value: Binding(
                        get: { Double(m.index) },
                        set: { m.index = max(0, min(p.pages.count - 1, Int($0.rounded()))) }),
                    in: 0...Double(p.pages.count - 1)
                ).controlSize(.small).accessibilityLabel("Страница")
            }
            HStack(spacing: 14) {
                Button {
                    m.index = max(0, m.index - 1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(m.index == 0).keyboardShortcut(.leftArrow, modifiers: [])
                Text("Сторона \(m.index+1) из \(p.pages.count)").monospacedDigit()
                Button {
                    m.index = min(p.pages.count - 1, m.index + 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(m.index + 1 == p.pages.count).keyboardShortcut(.rightArrow, modifiers: [])
            }
            if m.profile.coursework == true {
                Button("Проверить все стороны") { showPages = true }.buttonStyle(.link)
            }
            if m.profile.grid != .single || m.partial || p.duplex {
                Text((p.duplex ? (side.back ? "Оборот" : "Лицо") + "   ·   " : "") + "Страницы   " + side.title)
                    .font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            if m.showEdges {
                Text(
                    leaf.edges == 0
                        ? "Края в безопасной зоне"
                        : "Красным отмечены исходные зоны риска " + leaf.edgeNames
                            + ". Драйвер вписал изображение."
                )
                .multilineTextAlignment(.center).font(.caption).foregroundStyle(
                    leaf.edges == 0 ? Color.pine : .primary)
            }
            HStack(spacing: 12) {
                Text("Заполнение " + leaf.coverage.fmt() + "%")
                Text("Драйвер " + leaf.scale.fmt() + "%")
                if let inset = leaf.inset { Text("Запас " + inset.fmt() + " мм") }
            }.font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.78)
        }
    }
    var range: some View {
        VStack(spacing: 10) {
            Picker("Страницы", selection: $m.partial) {
                Text("Все (\(m.total))").tag(false)
                Text("Диапазон").tag(true)
            }.pickerStyle(.segmented)
            if m.partial {
                HStack {
                    Stepper("С \(m.first)", value: $m.first, in: 1...m.last)
                    Divider()
                    Stepper("По \(m.last)", value: $m.last, in: m.first...m.total)
                }
            }
        }
        .onChange(of: m.first) { _, _ in m.schedule() }
        .onChange(of: m.last) { _, _ in m.schedule() }
        .onChange(of: m.partial) { _, _ in m.schedule() }
    }
    @ViewBuilder var estimate: some View {
        if let u = m.usage, let proof = m.proof {
            Group {
                Head("Расчёт на \(u.sheets) л.")
                if proof.duplex { LabeledContent("Печатных сторон", value: String(u.pages)) }
                LabeledContent("Среднее заполнение", value: proof.coverage.fmt() + "%")
                LabeledContent("В пересчёте на 5%", value: u.units.fmt(1) + " стр.")
                LabeledContent(
                    m.book.rate.calibrated ? "Тонер" : "Тонер по примеру",
                    value: "≈ " + m.book.rate.consumption(u))
                if m.book.rate.refillPrice > 0 { LabeledContent("Цена тонера", value: u.toner.rub) }
                if m.book.rate.packPrice > 0 { LabeledContent("Бумага", value: u.paper.rub) }
                if m.book.rate.priced {
                    LabeledContent(m.book.rate.costNote, value: "≈ " + u.total.rub).font(.headline)
                }
                if !m.book.rate.calibrated || m.book.rate.refillPrice == 0 || m.book.rate.packPrice == 0 {
                    Button("Указать данные картриджа и цены") { m.page = .supply }.buttonStyle(.link)
                }
                Text(
                    m.profile.economy
                        ? "Экономия выполняется в принтере. Поправка расхода - \(m.book.rate.economyDiscount.fmt())%."
                        : "Оценка по чёрным точкам, без учёта потерь при прогреве."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct ProfileControls: View {
    @EnvironmentObject var m: Manager
    @State private var advanced = false
    @State private var saving = false
    var changed: Bool { !m.book.profiles.contains(m.profile) }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Picker("Профиль", selection: Binding(get: { m.profile.id }, set: { m.useProfile($0) })) {
                    ForEach(m.book.profiles) { p in
                        Text(p.title + (changed && m.profile.id == p.id ? " *" : "")).tag(p.id)
                    }
                }
                Button {
                    m.useProfile(m.profile.id)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .disabled(!changed).help("Восстановить профиль")
                Button {
                    saving = true
                } label: {
                    Image(systemName: "plus")
                }.help("Сохранить новый профиль")
            }
            Picker("Качество", selection: $m.profile.quality) {
                ForEach(Quality.allCases) { mode in Text(mode.rawValue).tag(mode) }
            }.pickerStyle(.segmented).labelsHidden()
            Picker("Бумага", selection: $m.profile.stock) {
                ForEach(Stock.allCases) { s in Text(s.title).tag(s) }
            }
            ToneControls()
            Toggle("Экономия в принтере", isOn: $m.profile.economy).toggleStyle(.switch).controlSize(.small)
            DisclosureGroup("Настройка тонов") {
                VStack(spacing: 12) {
                    tune("Плотность", $m.profile.density, 50...125, "%")
                    tune("Яркость", $m.profile.brightness, -40...40, "%")
                    tune("Контраст", $m.profile.contrast, -50...50, "%")
                }.padding(.top, 10)
            }
            DisclosureGroup("Поля и положение", isExpanded: $advanced) {
                VStack(spacing: 12) {
                    tune("Масштаб", $m.profile.scale, 75...110, "%")
                    tune("Поля", $m.profile.margin, 0...25, " мм", 0.5)
                    tune("Вправо", $m.profile.dx, -15...15, " мм", 0.5)
                    tune("Вниз", $m.profile.dy, -15...15, " мм", 0.5)
                    if m.profile.scale > 100 || m.profile.dx != 0 || m.profile.dy != 0 {
                        Text(
                            "Проверьте края листа. Увеличение и сдвиг могут вывести часть изображения за границы A4."
                        ).font(.caption).foregroundStyle(.orange)
                    }
                }.padding(.top, 10)
            }.disabled(m.profile.coursework == true)
        }
        .alert("Новый профиль", isPresented: $saving) {
            TextField("Название", text: $m.presetName)
            Button("Отмена", role: .cancel) {}
            Button("Сохранить") { m.saveProfile() }.disabled(
                m.presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
    func tune(
        _ name: String, _ value: Binding<Double>, _ bounds: ClosedRange<Double>, _ units: String,
        _ step: Double = 1
    ) -> some View {
        HStack {
            Text(name).frame(width: 75, alignment: .leading)
            Slider(value: value, in: bounds, step: step).controlSize(.small).accessibilityLabel(name)
            Text(value.wrappedValue.fmt(1) + units).monospacedDigit().frame(width: 56, alignment: .trailing)
        }
    }
}
