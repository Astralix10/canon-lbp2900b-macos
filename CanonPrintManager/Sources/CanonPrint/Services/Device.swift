import PrintCore
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

@MainActor final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Alerts()
    private var ready = false
    private var known = Set<String>()
    private var failed = Set<String>()
    private var condition = ""
    private var low = false
    private var newPaper = false
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }
    func update(_ info: Spool, book: Ledger, enabled: Bool, frozen: Bool) {
        let completed = Set(book.entries.map(\.id))
        let count = completed.subtracting(known).count
        let errors = Set(info.jobs.filter { $0.state == 8 }.map(\.id))
        let fault =
            info.stalled || frozen
            ? "Проверьте ожидающее задание в очереди." : info.ready && info.faults == 0 ? "" : info.printHint
        let toner = (book.left ?? 100) <= 10
        let paper = (book.paperLeft ?? 100) <= 10
        if enabled && ready {
            if !errors.subtracting(failed).isEmpty {
                post("Ошибка печати", "Задание прервано. Проверьте очередь и состояние принтера.")
            }
            if count > 0 {
                post("Завершено заданий - \(count)", "Сведения об отпечатанных страницах добавлены в историю.")
            }
            if fault != condition && !fault.isEmpty { post("Проверьте Canon LBP2900B", fault) }
            if toner && !low { post("Осталось мало тонера", "Расчётный остаток картриджа не превышает 10%.") }
            if paper && !newPaper { post("Заканчивается бумага", "По счётчику осталось не более 10 листов.") }
        }
        if info.result == 0 { failed = errors }
        condition = fault
        low = toner
        newPaper = paper
        known = completed
        ready = true
    }
    func post(_ title: String, _ message: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = message
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}
enum Recovery {
    static func resume() throws {
        let state = Spool.read()
        guard state.matches, state.usb == 1, state.result == 0, state.faults & 15 == 0,
            state.state == 5 || !state.accepting
        else {
            throw PMError.message("Состояние изменилось. Проверьте подключение и очередь.")
        }
        for tool in [state.accepting ? nil : "cupsaccept", state.state == 5 ? "cupsenable" : nil].compactMap({
            $0
        }) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/" + tool)
            process.arguments = ["LBP2900B_USB"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw PMError.message(
                    "У macOS нет разрешения возобновить очередь. Проверьте её в настройках принтеров.")
            }
        }
    }
}

extension Manager {
    func openCheck(_ sheet: CheckSheet) {
        guard !sending && turn == nil else { return }
        if sheet == .standard {
            loadSample()
            return
        }
        do {
            let data = try sheet.make()
            if let base = book.profiles.first {
                var neutral = Profile()
                neutral.id = base.id
                neutral.title = base.title
                if sheet == .duplex { neutral.binding = .long }
                profile = neutral
            }
            try prepare(data, name: sheet.rawValue, test: true)
        } catch { notice = Notice(title: "Тестовый лист", detail: error.localizedDescription) }
    }
    func exportReport(year: Bool, date: Date) {
        guard let range = Calendar.current.dateInterval(of: year ? .year : .month, for: date) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        let stamp = date.formatted(.dateTime.year().month(.twoDigits)).replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue =
            "LBP2900B-" + (year ? String(Calendar.current.component(.year, from: date)) : stamp) + ".csv"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do { try book.csv(in: range).write(to: destination, options: .atomic) } catch {
            notice = Notice(title: "Не удалось сохранить CSV", detail: error.localizedDescription)
        }
    }
    func requestAlerts(_ active: Bool) {
        if !active {
            notify = false
            return
        }
        Task {
            do {
                notify = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                if !notify {
                    notice = Notice(
                        title: "Уведомления выключены",
                        detail: "Разрешите уведомления Canon Print Manager в системных настройках macOS.")
                }
            } catch { notice = Notice(title: "Уведомления недоступны", detail: error.localizedDescription) }
        }
    }
    func checkVersion(automatic: Bool = false) async {
        guard !checking else { return }
        if automatic && (!autoUpdates || Date().timeIntervalSince1970 - lastCheck < 86400) { return }
        checking = true
        defer { checking = false }
        lastCheck = Date().timeIntervalSince1970
        do {
            let item = try await Release.fetch()
            available = item.newer(
                than: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0")
            updateMessage = available ? "Доступно обновление \(item.tag_name)" : "Установлена актуальная версия"
            if available && automatic && notify { Alerts.shared.post("Обновление менеджера", updateMessage) }
        } catch { updateMessage = "Не удалось проверить версию. Проверьте интернет или откройте GitHub." }
    }
    func resumeQueue() {
        guard !recovering else { return }
        recovering = true
        Task {
            do { try await Task.detached { try Recovery.resume() }.value } catch {
                notice = Notice(title: "Возобновление очереди", detail: error.localizedDescription)
            }
            recovering = false
            await refresh()
        }
    }
}
