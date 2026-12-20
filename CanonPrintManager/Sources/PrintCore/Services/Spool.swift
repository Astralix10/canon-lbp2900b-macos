import Foundation
import PrinterBridge

public struct Spool {
    public var driver = 0
    public var faults = 0
    public var queued = 0
    public var version:String { driver == 110 ? "1.1.0" : driver == 102 ? "1.0.2" : "не определён" }
    public var jobs:[Ticket]=[]
    public var result = -1
    public var matches = false
    public var state = 0
    public var accepting = false
    public var usb = -1
    public var checked:Date?
    public var ready:Bool { result==0 && matches && state != 5 && accepting && usb==1 && faults & 15 == 0 }
    public var pending:[Ticket] { jobs.filter(\.active) }
    public init() {}
    public var connection: String {
        if checked == nil { return "Проверка USB" }
        switch usb {
        case 0: return "USB не подключён"
        case 1: return "USB подключён"
        case 2: return "Номер USB не совпал"
        case 3: return "Несколько принтеров"
        default: return "USB не проверен"
        }
    }
    public var printHint: String {
        if checked == nil || result != 0 || !matches { return description }
        switch usb {
        case 0: return "Включите принтер и подключите кабель USB."
        case 1: return description
        case 2: return "Серийный номер не подтверждён. Проверьте, что подключён принтер этой очереди."
        case 3: return "Подключите один LBP2900 или уточните очередь."
        default: return "Не удалось проверить USB. Нажмите «Обновить»."
        }
    }
    public var description:String {
        if checked == nil { return "Проверка очереди" }
        if result == -2 { return "Очередь не найдена" }
        if result != 0 { return "CUPS недоступна" }
        if !matches { return "Проверьте драйвер" }
        if let message = deviceMessages.first { return message }
        if state==5 { return "Очередь остановлена" }
        if !accepting { return "Приём приостановлен" }
        if state==4 { return "Печать" }
        return "Очередь свободна"
    }
    public static func read() -> Spool {
        var s=Spool()
        var info=CPMStatus()
        var list=[Ticket]()
        let rc = withUnsafeMutablePointer(to:&list) { ptr in
            cpm_history(&info,ptr) { raw,j in
                guard j.created>0, let raw else { return }
                let t=Date(timeIntervalSince1970:Double(j.created))
                let done=j.completed>0 ? Date(timeIntervalSince1970:Double(j.completed)) : t
                raw.assumingMemoryBound(to:[Ticket].self).pointee.append(
                    Ticket(number:Int(j.id),created:t,time:done,state:Int(j.state),
                           pages:Int(max(0,j.sheets,j.impressions)),eco:j.eco != 0))
            }
        }
        s.driver=Int(info.driver); s.faults=Int(info.faults); s.queued=Int(info.queued)
        s.usb=Int(info.usb); s.matches=info.matches==1; s.checked=Date()
        if rc==0 && s.matches {
            for i in list.indices where list[i].completed {
                if let stat = MeterReport.read(for: list[i]) {
                    list[i].meter=stat
                    if list[i].pages == 0 { list[i].pages=stat.pages }
                }
            }
        }
        s.result=Int(rc); s.jobs=list; s.state=Int(info.state); s.accepting=info.accepting==1
        return s
    }
    public static func submit(_ document:Proof,copies:Int,test:Bool) throws -> Receipt {
        guard (1...99).contains(copies),document.pages.count>0 else { throw PMError.message("Проверьте число копий и страниц.") }
        let sent=Date()
        let id=document.pdf.withUnsafeBytes { b in
            cpm_submit(b.bindMemory(to:UInt8.self).baseAddress,b.count,Int32(copies),document.profile.economy ? 1 : 0,document.profile.stock.rawValue)
        }
        if id == -2 { throw PMError.message("Проверьте USB и состояние очереди LBP2900B_USB. Задание не отправлено.") }
        guard id>0 else { throw PMError.message("Служба печати не подтвердила приём. Проверьте очередь перед повторной отправкой.") }
        return Receipt(number:Int(id),sent:sent,coverage:document.coverage,eco:document.profile.economy,
                       expected:document.pages.count*copies,test:test)
    }
}
