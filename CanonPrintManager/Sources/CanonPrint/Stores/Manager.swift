import Combine
import PrintCore
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

enum SectionID: String, CaseIterable, Identifiable {
    case overview = "Обзор"
    case preview = "Печать"
    case log = "История"
    case charts = "Статистика"
    case supply = "Картридж"
    case settings = "Настройки"
    case health = "Диагностика"
    case materials = "Бумага и ресурс"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .preview: return "doc.text.magnifyingglass"
        case .log: return "clock.arrow.circlepath"
        case .charts: return "chart.bar.xaxis"
        case .supply: return "drop"
        case .settings: return "slider.horizontal.3"
        case .health: return "stethoscope"
        case .materials: return "square.stack.3d.up"
        }
    }
}

struct Notice: Identifiable {
    let id = UUID()
    var title: String
    var detail: String
}
@MainActor final class Manager: ObservableObject {
    @Published var book = Ledger()
    @Published var page: SectionID? = .overview
    @Published var info = Spool()
    @Published var busy = false
    @Published var notice: Notice?
    @Published var profile = Profile()
    @Published var filename = ""
    @Published var isTest = false
    @Published var total = 0
    @Published var copies = 1
    @Published var first = 1
    @Published var last = 1
    @Published var partial = false
    @Published var proof: Proof?
    @Published var index = 0
    @Published var progress = 0
    @Published var progressTotal = 0
    @Published var rendering = false
    @Published var sending = false
    @Published var printPrompt = false
    @Published var frozenJob = false
    private var lastProgress: [String: (pages: Int, stamp: Date)] = [:]
    @Published var presetName = ""
    @Published var serviceEnabled = Integration.installed
    @Published var zoom = 1.0
    @Published var problem = ""
    @Published var turn: Turn?
    @Published var reverseOrder = false
    @Published var showOriginal = false
    @Published var showEdges = false
    @Published var checking = false
    @Published var recovering = false
    @Published var available = false
    @Published var updateMessage = "Проверка по запросу"
    @Published var notify = UserDefaults.standard.bool(forKey: "cpmAlerts") {
        didSet { UserDefaults.standard.set(notify, forKey: "cpmAlerts") }
    }
    @Published var autoUpdates = UserDefaults.standard.bool(forKey: "autoUpdates") {
        didSet { UserDefaults.standard.set(autoUpdates, forKey: "autoUpdates") }
    }
    var lastCheck = UserDefaults.standard.double(forKey: "lastCheck") {
        didSet { UserDefaults.standard.set(lastCheck, forKey: "lastCheck") }
    }
    private var observer: AnyCancellable?
    private var monitor: Task<Void, Never>?
    var work: Task<Proof, Error>?
    private var scheduler: Task<Void, Never>?
    private var activeID = UUID()
    private var source: Data?
    private var writable = true
    private let storage = Storage()
    var hasFile: Bool { source != nil }
    var printable: Bool {
        page == .preview && info.ready && proof != nil && !rendering && !sending && proof?.profile == profile
            && (proof?.duplex != true || copies == 1) && (turn == nil || readyToTurn)
    }
    var usage: Usage? {
        guard let proof else { return nil }
        var usage = book.rate.calculate(
            pages: proof.pages.count * copies, coverage: proof.coverage, economy: profile.economy)
        usage.sheets = proof.sheets * copies
        usage.paper = Double(usage.sheets) * book.rate.packPrice / book.rate.packCount
        return usage
    }
    init() {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--snapshots") {
                writable = false
                book.rate.selectCartridge(Calibration.cactus)
                book.rate.calibrated = true
                book.refills = [Refill(date: Date(), percent: 83, rate: book.rate, correction: true)]
                profile = book.profiles[0]
                return
            }
        #endif
        do { book = try storage.read() } catch {
            writable = false
            notice = Notice(
                title: "Журнал оставлен без изменений",
                detail: "Не удалось открыть журнал. До восстановления файла записи доступны только в памяти. "
                    + error.localizedDescription)
        }
        profile = book.profiles.first(where: { $0.id == book.selected }) ?? book.profiles.first ?? Profile()
    }
    func save() {
        guard writable else { return }
        do { try storage.save(book) } catch {
            notice = Notice(title: "Не удалось записать журнал", detail: error.localizedDescription)
        }
    }
    private let usbObserver = USBObserver()
    private var pendingUSBRefresh: Task<Void, Never>?

    func usbChanged() {
        pendingUSBRefresh?.cancel()
        pendingUSBRefresh = Task {
            // Let the device publish its descriptors, coalescing hub changes.
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            await refresh()
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    func start() {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--snapshots") {
                info.checked = Date()
                info.result = 0
                info.state = 3
                info.accepting = true
                info.driver = 110
                info.usb = 1
                info.matches = true
                return
            }
        #endif
        guard monitor == nil else { return }
        UNUserNotificationCenter.current().delegate = Alerts.shared
        observer = NotificationCenter.default.publisher(for: USBObserver.changed).receive(on: RunLoop.main).sink
        { [weak self] _ in
            self?.usbChanged()
        }
        monitor = Task { await run() }
    }
    func run() async {
        while !Task.isCancelled {
            await refresh()
            if autoUpdates && Date().timeIntervalSince1970 - lastCheck >= 86400 {
                Task { await checkVersion(automatic: true) }
            }
            let idle = info.pending.isEmpty && usbObserver != nil && info.usb >= 0 && turn == nil
            try? await Task.sleep(nanoseconds: idle ? 12_000_000_000 : 2_500_000_000)
        }
    }
    func refresh() async {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--snapshots") { return }
        #endif
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let snapshot = await Task.detached(priority: .utility) { Spool.read() }.value
        let tick = Date()
        var next = [String: (pages: Int, stamp: Date)]()
        for job in snapshot.pending where job.state == 5 {
            if let prev = lastProgress[job.id], prev.pages == job.pages {
                next[job.id] = prev
            } else {
                next[job.id] = (job.pages, tick)
            }
        }
        lastProgress = next
        frozenJob = next.values.contains { tick.timeIntervalSince($0.stamp) > 300 }
        info = snapshot
        if let t = turn, !t.completed, let job = snapshot.jobs.first(where: { t.matches($0) }) {
            if job.completed && (job.pages == t.front.expected || job.pages == 0) {
                turn?.completed = true
                if notify {
                    Alerts.shared.post(
                        "Переверните стопку", "Откройте менеджер, чтобы подтвердить печать оборотов.")
                }
            } else if [7, 8, 9].contains(job.state) {
                turn?.failed = true
            }
        }
        if snapshot.result == 0 && snapshot.matches {
            if book.importJobs(snapshot.jobs)
                || (writable && !FileManager.default.fileExists(atPath: storage.url.path))
            {
                save()
            }
        }
        Alerts.shared.update(snapshot, book: book, enabled: notify, frozen: frozenJob)
    }
    func open() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = false
        p.allowedContentTypes = [.pdf, .jpeg, .png, .tiff, .heic]
        p.prompt = "Открыть"
        p.message = "Откройте PDF или изображение для расчёта расхода и предпросмотра."
        if p.runModal() == .OK, let url = p.url { load(url) }
    }
    func prepare(_ bytes: Data, name: String, test: Bool) throws {
        guard turn == nil else {
            throw PMError.message("Сначала завершите двустороннюю печать или выйдите из неё.")
        }
        let count = try Render.pageCount(bytes)
        source = bytes
        total = count
        first = 1
        last = count
        partial = false
        copies = 1
        zoom = 1
        index = 0
        isTest = test
        filename = name
        page = .preview
        schedule()
    }
    func loadSample() {
        guard let url = Bundle.main.url(forResource: "TestSheet", withExtension: "pdf") else {
            notice = Notice(
                title: "Пробный лист недоступен", detail: "В пакете приложения отсутствует TestSheet.pdf.")
            return
        }
        load(url, test: true)
    }
    func load(_ url: URL, test: Bool = false) {
        guard !sending else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let bytes = try Render.read(url)
            try prepare(bytes, name: test ? "Пробный лист" : url.lastPathComponent, test: test)
        } catch { notice = Notice(title: "Не удалось открыть файл", detail: error.localizedDescription) }
    }
    func schedule() {
        guard turn == nil else { return }
        if profile.edge != .off { copies = 1 }
        showOriginal = false
        showEdges = profile.coursework == true
        scheduler?.cancel()
        work?.cancel()
        let token = UUID()
        activeID = token
        guard let source else { return }
        proof = nil
        problem = ""
        printPrompt = false
        guard !partial || (first >= 1 && first <= last && last <= total) else {
            problem = "Проверьте диапазон страниц."
            rendering = false
            return
        }
        let subset = partial ? first...last : nil
        let config = profile
        progress = 0
        progressTotal = subset?.count ?? total
        rendering = true
        scheduler = Task { [self] in
            try? await Task.sleep(nanoseconds: 270_000_000)
            guard !Task.isCancelled else { return }
            let job = Task.detached(priority: .userInitiated) { [weak self] in
                try Render.proof(source: source, profile: config, range: subset) { [weak self] i, n in
                    Task { @MainActor in
                        guard let self, self.activeID == token else { return }
                        self.progress = i
                        self.progressTotal = n
                    }
                }
            }
            work = job
            do {
                let ready = try await job.value
                guard activeID == token else { return }
                index = min(index, ready.pages.count - 1)
                proof = ready
            } catch {
                guard activeID == token else { return }
                problem = error.localizedDescription
            }
            work = nil
            rendering = false
        }
    }
    func saveProfile() {
        let clean = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        var copy = profile
        copy.title = String(clean.prefix(40))
        if book.profiles.contains(where: {
            $0.title.localizedCaseInsensitiveCompare(copy.title) == .orderedSame
        }) {
            notice = Notice(title: "Такое имя уже есть", detail: "Укажите другое имя профиля.")
            return
        }
        copy.id = UUID()
        profile = copy
        book.profiles.append(copy)
        book.selected = copy.id
        save()
        presetName = ""
    }
    func useProfile(_ id: UUID) {
        guard let p = book.profiles.first(where: { $0.id == id }) else { return }
        profile = p
        book.selected = id
        save()
    }
    func addService() {
        do {
            try Integration.enable()
            serviceEnabled = Integration.installed
        } catch { notice = Notice(title: "Пункт меню не добавлен", detail: error.localizedDescription) }
    }
    func applySettings() {
        let p = profile
        Task {
            do {
                try await Task.detached { try Integration.defaults(p) }.value
                notice = Notice(
                    title: "Параметры переданы в CUPS",
                    detail: "Заново откройте окно печати. Настройки отдельных приложений могут иметь приоритет."
                )
            } catch { notice = Notice(title: "Настройки", detail: error.localizedDescription) }
        }
    }
}
