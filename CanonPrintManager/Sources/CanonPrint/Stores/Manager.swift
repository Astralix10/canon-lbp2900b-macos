import SwiftUI
import UniformTypeIdentifiers
import PrintCore

enum SectionID: String, CaseIterable, Identifiable {
    case overview="Обзор", preview="Печать", log="История", charts="Статистика", supply="Картридж", settings="Настройки"
    var id:Self { self }
    var symbol:String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .preview: return "doc.text.magnifyingglass"
        case .log: return "clock.arrow.circlepath"
        case .charts: return "chart.bar.xaxis"
        case .supply: return "drop"
        case .settings: return "slider.horizontal.3"
        }
    }
}

struct Notice:Identifiable {
    let id=UUID()
    var title:String
    var detail:String
}
@MainActor final class Manager:ObservableObject {
    @Published var book=Ledger()
    @Published var page:SectionID? = .overview
    @Published var info=Spool()
    @Published var busy=false
    @Published var notice:Notice?
    @Published var profile=Profile()
    @Published var filename=""
    @Published var isTest=false
    @Published var total=0
    @Published var copies=1
    @Published var first=1
    @Published var last=1
    @Published var partial=false
    @Published var proof:Proof?
    @Published var index=0
    @Published var progress=0
    @Published var progressTotal=0
    @Published var rendering=false
    @Published var sending=false
    @Published var printPrompt=false
    @Published var presetName=""
    @Published var serviceEnabled=Integration.installed
    @Published var zoom=1.0
    @Published var problem=""
    var work:Task<Proof, Error>?
    private var scheduler: Task<Void,Never>?
    private var activeID=UUID()
    private var source:Data?
    private var writable=true
    private let storage=Storage()
    var hasFile:Bool { source != nil }
    var printable:Bool {
        page == .preview && info.ready && proof != nil && !rendering && !sending && proof?.profile == profile
    }
    var usage:Usage? {
        guard let proof else { return nil }
        return book.rate.calculate(pages:proof.pages.count*copies,coverage:proof.coverage,economy:profile.economy)
    }
    init() {
        do { book=try storage.read() }
        catch {
            writable=false
            notice=Notice(title:"Журнал оставлен без изменений",detail:"Не удалось открыть журнал. До восстановления файла записи доступны только в памяти. "+error.localizedDescription)
        }
        profile=book.profiles.first(where:{$0.id==book.selected}) ?? book.profiles.first ?? Profile()
    }
    func save() {
        guard writable else { return }
        do { try storage.save(book) }
        catch { notice=Notice(title:"Не удалось записать журнал",detail:error.localizedDescription) }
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

    func run() async {
        while !Task.isCancelled {
            await refresh()
            let idle = info.pending.isEmpty && usbObserver != nil && info.usb >= 0
            try? await Task.sleep(nanoseconds:idle ? 30_000_000_000 : 3_000_000_000)
        }
    }
    func refresh() async {
        guard !busy else { return }
        busy=true
        defer { busy=false }
        let snapshot=await Task.detached(priority:.utility) { Spool.read() }.value
        info=snapshot
        if snapshot.result==0 && snapshot.matches {
            if book.importJobs(snapshot.jobs) || (writable && !FileManager.default.fileExists(atPath:storage.url.path)) { save() }
        }
    }
    func open() {
        let p=NSOpenPanel()
        p.allowsMultipleSelection=false
        p.allowedContentTypes=[.pdf,.jpeg,.png,.tiff,.heic]
        p.prompt="Открыть"
        p.message="Откройте PDF или изображение для расчёта расхода и предпросмотра."
        if p.runModal() == .OK, let url=p.url { load(url) }
    }
    func loadSample() {
        guard let url=Bundle.main.url(forResource:"TestSheet",withExtension:"pdf") else {
            notice=Notice(title:"Пробный лист недоступен",detail:"В пакете приложения отсутствует TestSheet.pdf."); return
        }
        load(url,test:true)
    }
    func load(_ url:URL,test:Bool=false) {
        guard !sending else { return }
        let access=url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let bytes=try Render.read(url)
            let count=try Render.pageCount(bytes)
            source=bytes
            total=count; first=1; last=count; partial=false; copies=1
            zoom=1; index=0; isTest=test
            filename=test ? "Пробный лист" : url.lastPathComponent
            page = .preview
            schedule()
        } catch { notice=Notice(title:"Не удалось открыть файл",detail:error.localizedDescription) }
    }
    func schedule() {
        scheduler?.cancel(); work?.cancel()
        let token=UUID()
        activeID=token
        guard let source else { return }
        proof=nil; problem=""; printPrompt=false
        guard !partial || (first>=1 && first<=last && last<=total) else {
            problem="Проверьте диапазон страниц."; rendering=false; return
        }
        let subset=partial ? first...last : nil
        let config=profile
        progress=0; progressTotal=subset?.count ?? total
        rendering=true
        scheduler=Task {
            try? await Task.sleep(nanoseconds:270_000_000)
            guard !Task.isCancelled else { return }
            let job=Task.detached(priority:.userInitiated) { [weak self] in
                try Render.proof(source:source,profile:config,range:subset) { [weak self] i,n in
                    Task { @MainActor in
                        guard let self, self.activeID==token else { return }
                        self.progress=i; self.progressTotal=n
                    }
                }
            }
            work=job
            do {
                let ready=try await job.value
                guard activeID==token else { return }
                index=min(index,ready.pages.count-1)
                proof=ready
            } catch {
                guard activeID==token else { return }
                problem=error.localizedDescription
            }
            work=nil; rendering=false
        }
    }
    func confirmPrint() { if printable { printPrompt=true } }
    func submit() {
        guard printable,let doc=proof else { return }
        let n=copies, test=isTest
        sending=true
        Task {
            defer { sending=false }
            do {
                let receipt=try await Task.detached(priority:.userInitiated) {
                    try Spool.submit(doc,copies:n,test:test)
                }.value
                book.record(receipt); save()
                notice=Notice(title:"Задание №\(receipt.number) принято",detail:"Очередь приняла задание. Расход появится в истории после завершения печати.")
                await refresh()
            } catch { notice=Notice(title:"Печать",detail:error.localizedDescription) }
        }
    }
    func saveProfile() {
        let clean=presetName.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        var copy=profile
        copy.title=String(clean.prefix(40))
        if book.profiles.contains(where:{$0.title.localizedCaseInsensitiveCompare(copy.title) == .orderedSame}) {
            notice=Notice(title:"Такое имя уже есть",detail:"Укажите другое имя профиля.")
            return
        }
        copy.id=UUID()
        profile=copy; book.profiles.append(copy); book.selected=copy.id; save()
        presetName=""
    }
    func useProfile(_ id:UUID) {
        guard let p=book.profiles.first(where:{$0.id==id}) else { return }
        profile=p; book.selected=id; save()
    }
    func addService() {
        do { try Integration.enable(); serviceEnabled=Integration.installed }
        catch { notice=Notice(title:"Пункт меню не добавлен",detail:error.localizedDescription) }
    }
    func applySettings() {
        let p=profile
        Task {
            do {
                try await Task.detached { try Integration.defaults(p) }.value
                notice=Notice(title:"Параметры переданы в CUPS",detail:"Заново откройте окно печати. Настройки отдельных приложений могут иметь приоритет.")
            } catch { notice=Notice(title:"Настройки",detail:error.localizedDescription) }
        }
    }
}
