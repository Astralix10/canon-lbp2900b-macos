import PrintCore
import SwiftUI
import UniformTypeIdentifiers

extension Color {
    static let pine = Color(
        nsColor: NSColor(name: "Pine") { appearance in
            if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                return NSColor(srgbRed: 0.22, green: 0.84, blue: 0.73, alpha: 1)
            }
            return NSColor(srgbRed: 0.015, green: 0.47, blue: 0.43, alpha: 1)
        })
}
extension Double {
    func fmt(_ places: Int = 2) -> String {
        formatted(.number.locale(Locale(identifier: "ru_RU")).precision(.fractionLength(0...places)))
    }
    var mass: String { self > 0 && self < 0.001 ? "< 0,001 г" : fmt(3) + " г" }
    var rub: String { fmt() + " ₽" }
}
extension Calibration {
    func consumption(_ usage: Usage) -> String {
        if hasMass { return usage.weight.mass }
        let percent = usage.units * 100 / yield
        return percent > 0 && percent < 0.001 ? "< 0,001%" : percent.fmt(3) + "%"
    }
    var costNote: String {
        if !priced { return "Укажите цены в «Картридже»" }
        if refillPrice == 0 { return "Только бумага" }
        if packPrice == 0 { return "Только картридж" }
        return "Бумага и картридж"
    }
}
extension Date {
    var stamp: String {
        formatted(.dateTime.locale(Locale(identifier: "ru_RU")).day().month(.abbreviated).hour().minute())
    }
}
struct Panel<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.095), lineWidth: 1))
    }
}
struct Head: View {
    var text: String
    var body: some View { Text(text).font(.system(size: 16, weight: .semibold)) }
    init(_ text: String) { self.text = text }
}
struct PageBody<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18, content: content)
                .frame(maxWidth: 1060, alignment: .leading).padding(24)
                .frame(maxWidth: .infinity)
        }
    }
}
struct ContentView: View {
    @EnvironmentObject var m: Manager
    @Environment(\.scenePhase) var phase
    @State private var dropping = false
    var body: some View {
        NavigationSplitView {
            List(selection: $m.page) {
                Section("Принтер") {
                    link(.overview)
                    link(.preview)
                    link(.log)
                    link(.health)
                }
                Section("Расход") {
                    link(.charts)
                    link(.supply)
                    link(.materials)
                }
                Section { link(.settings) }
            }
            .listStyle(.sidebar)
            .symbolRenderingMode(.hierarchical)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("LBP2900B USB", systemImage: "printer.fill").font(.headline)
                    HStack(spacing: 6) {
                        Circle().fill(m.info.usb == 1 ? Color.green : Color.secondary).frame(
                            width: 7, height: 7)
                        Text(m.info.connection)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 192, max: 225)
        } detail: {
            Group {
                switch m.page ?? .overview {
                case .overview: Overview()
                case .preview: PrintView()
                case .log: History()
                case .charts: Statistics()
                case .supply: Cartridge()
                case .settings: Preferences()
                case .health: HealthView()
                case .materials: StockView()
                }
            }
            .navigationTitle(m.page?.rawValue ?? "Canon Print Manager")
            .toolbar {
                if m.turn != nil && m.page != .preview {
                    ToolbarItem { Button("К оборотам") { m.page = .preview } }
                }
            }
            .toolbar {
                ToolbarItemGroup {
                    Button {
                        Task { await m.refresh() }
                    } label: {
                        Label("Обновить", systemImage: "arrow.clockwise")
                    }
                    .keyboardShortcut("r").disabled(m.busy).help("Обновить очередь")
                    Button {
                        m.open()
                    } label: {
                        Label("Открыть файл", systemImage: "folder")
                    }
                    .disabled(m.turn != nil || m.sending).help("Открыть PDF или изображение")
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 965, minHeight: 650)
        .tint(Color.pine)
        .onChange(of: phase) { _, v in if v == .active { Task { await m.refresh() } } }
        .onChange(of: m.profile) { _, _ in m.schedule() }
        .alert(item: $m.notice) { n in
            Alert(title: Text(n.title), message: Text(n.detail), dismissButton: .default(Text("Понятно")))
        }
        .alert("Отправить на Canon LBP2900B?", isPresented: $m.printPrompt) {
            Button("Отмена", role: .cancel) {}
            Button("Напечатать") { m.submit() }
        } message: {
            Text(m.printSummary)
        }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropping) { items in
            guard let item = items.first else { return false }
            item.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                if let data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    Task { @MainActor in m.load(url) }
                }
            }
            return true
        }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 18).stroke(
                    Color.pine, style: StrokeStyle(lineWidth: 3, dash: [8])
                ).padding(10).allowsHitTesting(false)
            }
        }
        .background(WindowReader().frame(width: 0, height: 0))
    }
    func link(_ page: SectionID) -> some View {
        Label(page.rawValue, systemImage: page.symbol).tag(page)
    }
}
struct WindowReader: NSViewRepresentable {
    @EnvironmentObject var m: Manager
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let win = v.window else { return }
            win.isReleasedWhenClosed = false
            NSApp.activate(ignoringOtherApps: true)
            #if DEBUG
                Demo.startIfRequested(win, m)
            #endif
        }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}
