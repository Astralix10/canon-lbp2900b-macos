import SwiftUI
import PrintCore
import Charts

struct History:View {
    @EnvironmentObject var m:Manager
    @State private var edit:Entry?
    @State private var query=""
    var matches:[Entry] { m.book.entries.filter { query.isEmpty || String($0.job.number).contains(query) || $0.label.localizedCaseInsensitiveContains(query) } }
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            Panel {
                HStack {
                    Head("Очередь печати")
                    Spacer()
                    Text(m.info.description).foregroundStyle(.secondary)
                }
                if m.info.pending.isEmpty {
                    Text(m.info.result==0 ? "Нет активных заданий" : "Счётчики временно недоступны").foregroundStyle(.secondary)
                }
                ForEach(m.info.pending) { j in
                    HStack {
                        Text("№\(j.number)")
                        Text(j.created.stamp)
                        Spacer()
                        Text(j.state==5 ? "Печатается" : j.state==4 ? "Удерживается" : j.state==6 ? "Остановлено" : "Ожидает")
                        Text("Готово листов - \(j.pages)")
                    }
                }
            }
            HStack {
                Head("Завершённые задания")
                Spacer()
                TextField("Номер или источник",text:$query).textFieldStyle(.roundedBorder).frame(width:195)
            }
            Table(matches) {
                TableColumn("№") { e in Text(String(e.job.number)) }.width(min:36,ideal:42,max:60)
                TableColumn("Дата") { e in Text(e.job.time.stamp) }.width(min:95,ideal:118)
                TableColumn("Источник") { e in Text(e.label).lineLimit(1) }.width(min:115,ideal:154)
                TableColumn("Сторон") { e in Text(e.job.pages>0 ? String(e.job.pages) : "н/д") }.width(min:42,ideal:50,max:60)
                TableColumn("Заполнение") { e in
                    Button { edit=e } label: {
                        Text((e.coverage==nil ? "≈ " : "")+(e.coverage ?? m.book.rate.externalCoverage).fmt()+"%")
                    }.buttonStyle(.link).help(e.method+" · Уточнить заполнение")
                }.width(min:80,ideal:100)
                TableColumn("Тонер") { e in Text(m.book.rate.consumption(m.book.usage(e))) }.width(min:68,ideal:80)
                TableColumn("Затраты") { e in Text(m.book.rate.priced ? m.book.usage(e).total.rub : "Нет цен") }.width(min:64,ideal:78)
            }
            .clipShape(RoundedRectangle(cornerRadius:12))
            .overlay { if matches.isEmpty { Text("Нет записей").foregroundStyle(.secondary) } }
            Text((m.book.rate.calibrated ? "" : "Масса рассчитана по примеру. ")+"Для системной печати ≈ означает среднее заполнение. Нажмите на процент, чтобы его уточнить. В расход включены только завершённые задания.").font(.caption).foregroundStyle(.secondary)
        }.padding(24)
        .sheet(item:$edit) { e in EditCoverage(entry:e,initial:e.coverage ?? m.book.rate.externalCoverage) }
    }
}

struct EditCoverage:View {
    @EnvironmentObject var m:Manager
    @Environment(\.dismiss) var dismiss
    var entry:Entry
    @State var initial:Double
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Head("Задание №\(entry.job.number)")
            Text("Источник расчёта - "+entry.method).foregroundStyle(.secondary)
            NumberRow(name:"Среднее заполнение",value:$initial,unit:"%")
            Text("Значение от 0 до 100% на лист. Для пустого листа укажите 0.").foregroundStyle(.secondary)
            HStack {
                Button("По умолчанию") { apply(nil) }
                Spacer()
                Button("Отмена") { dismiss() }
                Button("Сохранить") { apply(initial) }.buttonStyle(.borderedProminent)
                    .disabled(!(0...100).contains(initial))
            }
        }.frame(width:360).padding(24)
    }
    func apply(_ value:Double?) {
        if let n=m.book.entries.firstIndex(where:{$0.id==entry.id}) {
            m.book.entries[n].manual=value; m.save()
        }
        dismiss()
    }
}

enum Period:String,CaseIterable,Identifiable {
    case day="День",week="Неделя",month="Месяц",year="Год"
    var id:Self {self}
    var part:Calendar.Component { self == .year ? .month : self == .day ? .hour : .day }
    var count:Int {
        switch self { case .day:return 24; case .week:return 7; case .month:return 30; case .year:return 12 }
    }
    var desc:String {
        switch self { case .day:return "24 часа"; case .week:return "7 дней"; case .month:return "30 дней"; case .year:return "12 месяцев" }
    }
}
enum Measure:String,CaseIterable,Identifiable {
    case sheets="Листы",toner="Тонер, г",cost="Затраты, ₽"
    var id:Self {self}
}
struct Sample:Identifiable {
    let date:Date
    let usage:Usage
    let label:String
    var id:Date { date }
}
struct Statistics: View {
    @EnvironmentObject var m:Manager
    @State private var period=Period.week
    @State private var measure=Measure.sheets
    @State private var focus:Date?
    private var points:[Sample] {
        let c=Calendar.current
        let now=m.info.checked ?? Date()
        let fmt=DateFormatter()
        fmt.locale=Locale(identifier:"ru_RU")
        fmt.dateFormat=period == .day ? "HH" : period == .year ? "LLL" : period == .week ? "dd.MM" : "dd"
        return (0..<period.count).reversed().compactMap { offset in
            guard let d=c.date(byAdding:period.part,value:-offset,to:now),
                  let interval=c.dateInterval(of:period.part,for:d) else { return nil }
            let u=m.book.entries.filter { $0.job.time>=interval.start && $0.job.time<interval.end }.reduce(Usage()){ $0 + m.book.usage($1) }
            return Sample(date:interval.start,usage:u,label:fmt.string(from:interval.start))
        }
    }
    private func title(_ measure:Measure)->String {
        measure == .toner && !m.book.rate.hasMass ? "Тонер, %" : measure.rawValue
    }
    private func y(_ p:Sample)->Double {
        switch measure { case .sheets:return Double(p.usage.sheets); case .toner:return m.book.rate.hasMass ? p.usage.weight : p.usage.units*100/m.book.rate.yield; case .cost:return p.usage.total }
    }
    var body:some View {
        let data=points
        let sum=data.reduce(Usage()){ $0 + $1.usage }
        let ticks=data.enumerated().filter { $0.offset % (data.count>20 ? 4 : data.count>10 ? 2 : 1)==0 }.map { $0.element.date }
        PageBody {
            HStack {
                Head("Последние "+period.desc)
                Spacer()
                Picker("Период",selection:$period) { ForEach(Period.allCases) { x in Text(x.rawValue).tag(x) } }
                    .labelsHidden().pickerStyle(.segmented).frame(width:320)
            }
            HStack(spacing:14) {
                Metric(title:"Отпечатано",value:"\(sum.pages) стр.",icon:"doc.on.doc",note:"За выбранный период")
                Metric(title:"Тонер",value:"≈ "+m.book.rate.consumption(sum),icon:"drop",note:m.book.rate.calibrated ? "По текущей калибровке" : "По примерным данным")
                Metric(title:"Затраты",value:m.book.rate.priced ? sum.total.rub : "Нет цен",icon:"rublesign.circle",note:m.book.rate.costNote)
            }
            Panel {
                HStack {
                    Head("Печать за период")
                    Spacer()
                    Picker("Показатель",selection:$measure) { ForEach(Measure.allCases) { x in Text(title(x)).tag(x) } }.labelsHidden().frame(width:146)
                }
                Chart(data) { p in
                    BarMark(x:.value("Дата",p.date,unit:period.part),y:.value(title(measure),y(p)),width:.ratio(0.65))
                        .cornerRadius(5).foregroundStyle(Color.pine.gradient)
                }
                .chartXSelection(value:$focus)
                .chartXAxis {
                    AxisMarks(values:ticks) { value in
                        if let d=value.as(Date.self),let label=data.first(where:{$0.date==d})?.label { AxisValueLabel { Text(label) } }
                    }
                }
                .chartYScale(domain:0...max(0.1,(data.map(y).max() ?? 0)*1.12))
                .frame(height:230)
                if let p=data.first(where:{Calendar.current.isDate($0.date,equalTo:focus ?? Date(),toGranularity:period.part)}) {
                    HStack {
                        Text(p.date.stamp)
                        Spacer(); Text("\(p.usage.pages) стр."); Text(m.book.rate.consumption(p.usage))
                        if m.book.rate.priced { Text(p.usage.total.rub) }
                    }.font(.callout).monospacedDigit()
                }
            }
            Reports()
            if sum.pages>0 && m.book.rate.priced {
                HStack {
                    if m.book.rate.refillPrice>0 { Text("Тонер - "+sum.toner.rub); Spacer() }
                    if m.book.rate.packPrice>0 { Text("Бумага - "+sum.paper.rub); Spacer() }
                    Text("За страницу - "+(sum.total/Double(sum.pages)).rub).fontWeight(.medium)
                }
            } else {
                Text(sum.pages==0 ? "За этот период печати не было." : "Для расчёта затрат добавьте цены в разделе «Картридж».").foregroundStyle(.secondary)
            }
        }
    }
}
