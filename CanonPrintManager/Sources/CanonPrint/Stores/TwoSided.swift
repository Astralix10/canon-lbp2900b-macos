import PrintCore
import SwiftUI

extension Manager {
    struct Turn {
        let front: Receipt
        var completed = false
        var failed = false
        func matches(_ t: Ticket) -> Bool {
            t.number == front.number && abs(t.created.timeIntervalSince(front.sent)) < 180
        }
    }
    var readyToTurn: Bool {
        turn?.completed == true && turn?.failed == false && info.pending.isEmpty && info.queued == 0
    }
    var printAction: String {
        if sending { return "Отправка..." }
        if turn != nil { return readyToTurn ? "Печатать обороты..." : "Ожидание первой стороны" }
        return proof?.duplex == true ? "Печатать лицевые стороны..." : "Печать..."
    }
    var printSummary: String {
        guard let proof else { return "" }
        let description: String
        if proof.duplex {
            if turn != nil {
                description =
                    "Оборотных сторон - \(proof.pages.count/2). Убедитесь, что стопка перевёрнута и первый лист соответствует подсказке."
            } else {
                description =
                    "Сначала будут напечатаны только лицевые стороны на \(proof.sheets) листах. Для оборотов потребуется перевернуть стопку."
            }
        } else {
            description = "Копий - \(copies). Всего листов - \(proof.sheets*copies)."
        }
        return "\(filename)\nA4, 600 dpi. \(description)"
    }
    func confirmPrint() {
        if printable {
            showOriginal = false
            printPrompt = true
        }
    }
    func submit() {
        guard printable, let doc = proof else { return }
        let n = copies
        let test = isTest
        let back = turn != nil
        let reverse = reverseOrder
        sending = true
        Task {
            defer { sending = false }
            do {
                let receipt = try await Task.detached(priority: .userInitiated) {
                    let part = doc.duplex ? try doc.pass(back: back, reverse: back && reverse) : doc
                    if back {
                        let queue = Spool.read()
                        guard queue.ready && queue.queued == 0 && queue.pending.isEmpty else {
                            throw PMError.message("Дождитесь освобождения очереди перед печатью оборотов.")
                        }
                    }
                    var receipt = try Spool.submit(part, copies: n, test: test)
                    receipt.reversePass = back
                    return receipt
                }.value
                book.record(receipt)
                save()
                if doc.duplex && !back {
                    reverseOrder = false
                    turn = Turn(front: receipt)
                } else {
                    turn = nil
                    notice = Notice(
                        title: "Задание №\(receipt.number) принято",
                        detail: "Расход появится в истории после завершения печати.")
                }
                await refresh()
            } catch { notice = Notice(title: "Печать", detail: error.localizedDescription) }
        }
    }
}
