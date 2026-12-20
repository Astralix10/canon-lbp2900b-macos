import SwiftUI
import PrintCore

struct Metric:View {
    let title:String, value:String, icon:String, note:String
    var body:some View {
        Panel {
            Label(title,systemImage:icon).foregroundStyle(.secondary).font(.callout.weight(.medium))
            VStack(alignment:.leading,spacing:4) {
                Text(value).font(.system(size:27,weight:.semibold,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }
}
struct Overview:View {
    @EnvironmentObject var m:Manager
    @Environment(\.colorScheme) var theme
    var body:some View {
        let book=m.book, info=m.info, u=book.all
        PageBody {
            hero
            HStack(spacing:14) {
                Metric(title:"Отпечатано",value:"\(u.pages) стр.",icon:"doc.on.doc",note:"Завершено заданий - \(book.entries.count)")
                Metric(title:"Расход тонера",value:"≈ "+book.rate.consumption(u),icon:"drop",note:book.rate.calibrated ? "По вашей калибровке" : "По примерным данным")
                Metric(title:"Затраты",value:book.rate.priced ? "≈ "+u.total.rub : "Нет цен",icon:"rublesign.circle",note:book.rate.costNote)
            }
            HStack(alignment:.top,spacing:14) {
                Panel {
                    HStack {
                        Head("Картридж")
                        Spacer()
                        Button("Настроить") { m.page = .supply }.buttonStyle(.link)
                    }
                    HStack(spacing:14) {
                        GaugeRing(level:book.left).frame(width:94,height:94)
                        VStack(alignment:.leading,spacing:6) {
                            if let name=book.rate.cartridge {
                                Text(name).font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
                            }
                            if let remain=book.standardPagesLeft {
                                Text("≈ \(remain) стр. при 5%").font(.headline)
                                Text("С последней отметки израсходовано около \(book.rate.consumption(book.current)).")
                                    .font(.callout).foregroundStyle(.secondary)
                            } else {
                                Text("Укажите остаток").font(.headline)
                                Text("Для прогноза нужны начальный уровень и данные заправки.").foregroundStyle(.secondary)
                            }
                        }.fixedSize(horizontal:false,vertical:true)
                    }.frame(minHeight:104)
                }
                Panel {
                    HStack {
                        Head("Последние задания")
                        Spacer()
                        Button("История") { m.page = .log }.buttonStyle(.link)
                    }
                    VStack(spacing:11) {
                        ForEach(book.entries.prefix(4)) { e in
                            HStack {
                                Text("№\(e.job.number)").fontWeight(.medium)
                                Text(e.job.time.stamp).foregroundStyle(.secondary)
                                Spacer()
                                Text(e.job.pages>0 ? "\(e.job.pages) стр." : "Без счётчика").monospacedDigit()
                            }
                        }
                        if book.entries.isEmpty { Text("Здесь появятся завершённые задания.").foregroundStyle(.secondary) }
                    }.frame(minHeight:104,alignment:.top)
                }
            }
            HStack {
                Label(info.pending.isEmpty ? "Нет активных заданий" : "В очереди - \(info.pending.count)",systemImage:"tray")
                Spacer()
                if let t=info.checked { Text("Обновлено в "+t.formatted(date:.omitted,time:.standard)) }
                Button("Открыть очередь") { m.page = .log }.buttonStyle(.link)
            }.font(.callout).foregroundStyle(.secondary)
        }
    }
    var hero:some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:14) {
                HStack(spacing:7) {
                    Circle().fill(m.info.ready ? Color.green : Color.orange).frame(width:8,height:8)
                    Text(m.info.connection).fontWeight(.medium)
                    Text("·  "+m.info.description).foregroundStyle(.secondary)
                }.font(.callout).lineLimit(1).minimumScaleFactor(0.85)
                VStack(alignment:.leading,spacing:6) {
                    Text("Canon LBP2900B").font(.system(size:33,weight:.bold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.85)
                    Text(m.info.matches ? "A4   /   600 dpi   /   Драйвер 1.0.2" : "A4   /   600 dpi   /   USB").foregroundStyle(.secondary)
                }
                HStack(spacing:10) {
                    Button { m.open() } label: { Label("Открыть файл",systemImage:"folder") }
                        .buttonStyle(.borderedProminent)
                    Button { m.loadSample() } label: { Label("Пробный лист",systemImage:"doc.text") }
                        .help("Посмотреть лист до печати")
                }.controlSize(.large).padding(.top,6).fixedSize()
            }.layoutPriority(1)
            Spacer(minLength:5)
            if let img=NSImage(named:"Printer") {
                Image(nsImage:img).resizable().scaledToFit().frame(maxWidth:316,maxHeight:210).accessibilityHidden(true)
            }
        }.padding(.horizontal,26).padding(.vertical,14)
            .frame(maxWidth:.infinity,minHeight:222)
            .background(LinearGradient(colors:[.pine.opacity(0.11),.cyan.opacity(0.16),.blue.opacity(0.15)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:21))
            .overlay(RoundedRectangle(cornerRadius:21).stroke(.primary.opacity(0.06)))
    }
}
struct GaugeRing:View {
    let level:Double?
    var body:some View {
        ZStack {
            Circle().stroke(.secondary.opacity(0.14),lineWidth:10)
            Circle().trim(from:0,to:max(0,min(1,(level ?? 0)/100)))
                .stroke(Color.pine,style:StrokeStyle(lineWidth:10,lineCap:.round)).rotationEffect(.degrees(-90))
            if let level { Text(level.fmt(0)+"%").font(.title2.bold().monospacedDigit()) }
            else { Image(systemName:"drop").font(.system(size:31,weight:.light)).foregroundStyle(.secondary) }
        }.padding(6)
    }
}
