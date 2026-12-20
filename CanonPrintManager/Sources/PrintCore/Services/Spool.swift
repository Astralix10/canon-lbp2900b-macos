import Foundation
import PrinterBridge

public struct Spool {
    public var jobs:[Ticket]=[]
    public var result = -1
    public var matches = false
    public var state = 0
    public var accepting = false
    public var usb = -1
    public var checked:Date?
    public var ready:Bool { result==0 && matches && state != 5 && accepting && usb==1 }
    public var pending:[Ticket] { jobs.filter(\.active) }
    public init() {}
    public var description:String {
        if checked == nil { return "Проверка очереди" }
        if result == -2 { return "Очередь не найдена" }
        if result != 0 { return "CUPS недоступна" }
        if !matches { return "Проверьте драйвер" }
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
        s.result=Int(rc); s.jobs=list; s.state=Int(info.state); s.accepting=info.accepting==1
        s.usb=Int(info.usb); s.matches=info.matches==1; s.checked=Date()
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
