import SwiftUI
import PrintCore

struct NumberRow:View {
    var name:String
    @Binding var value:Double
    var unit:String
    @State private var draft=""
    @FocusState private var focused:Bool
    private var number:Double? { Double(draft.replacingOccurrences(of:",",with:".").replacingOccurrences(of:" ",with:"")) }
    var body:some View {
        HStack {
            Text(name).fixedSize(horizontal:false,vertical:true)
            Spacer()
            TextField("0",text:$draft).textFieldStyle(.roundedBorder)
                .monospacedDigit().multilineTextAlignment(.trailing).frame(width:84).focused($focused)
                .accessibilityLabel(name)
                .onAppear { draft=String(value).replacingOccurrences(of:".0$",with:"",options:.regularExpression).replacingOccurrences(of:".",with:",") }
                .onChange(of:value) { _,v in
                    if !focused { draft=String(v).replacingOccurrences(of:".0$",with:"",options:.regularExpression).replacingOccurrences(of:".",with:",") }
                }
                .onChange(of:draft) { _,_ in if focused { value=number ?? -1 } }
            Text(unit).foregroundStyle(.secondary).frame(width:28,alignment:.leading)
        }
    }
}

struct Cartridge:View {
    @EnvironmentObject var m:Manager
    @State private var form=Calibration()
    @State private var level=100.0
    @State private var confirm=false
    @State private var correction=false
    @State private var saved=false
    @State private var opened=false
    var body:some View {
        PageBody {
            Panel {
                HStack(spacing:24) {
                    GaugeRing(level:m.book.left).frame(width:112,height:112)
                    VStack(alignment:.leading,spacing:9) {
                        Head("Остаток тонера")
                        if let left=m.book.left {
                            Text("Около "+(m.book.rate.grams*left/100).mass+(m.book.pagesLeft.map { "   ·   \($0) стр." } ?? ""))
                                .font(.title2.weight(.semibold))
                            if let date=m.book.predictedDate(now:Date()) {
                                Text("Прогноз следующей заправки - "+date.formatted(date:.long,time:.omitted)).foregroundStyle(.secondary)
                            } else { Text("Для прогноза даты нужен хотя бы день печати после отметки.").foregroundStyle(.secondary) }
                        } else {
                            Text("Введите объём заправки и ресурс, затем укажите текущий уровень. Если он неизвестен, начните учёт со следующей заправки.")
                                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        }
                    }
                    Spacer()
                }
            }
            HStack(alignment:.top,spacing:16) {
                Panel {
                    Head("Калибровка")
                    if !m.book.rate.calibrated {
                        Label("Начальные значения даны для примера.",systemImage:"info.circle").foregroundStyle(.secondary)
                    }
                    NumberRow(name:"Полная заправка",value:$form.grams,unit:"г")
                    NumberRow(name:"Ресурс при 5%",value:$form.yield,unit:"стр.")
                    NumberRow(name:"Заполнение из других программ",value:$form.externalCoverage,unit:"%")
                    NumberRow(name:"Снижение расхода в режиме экономии",value:$form.economyDiscount,unit:"%")
                    Divider()
                    Text("Для калибровки по факту умножьте число отпечатанных листов на среднее заполнение в процентах и разделите на 5. Полученное число укажите как ресурс одной полной заправки.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                Panel {
                    Head("Стоимость")
                    NumberRow(name:"Заправка",value:$form.refillPrice,unit:"₽")
                    NumberRow(name:"Пачка бумаги",value:$form.packPrice,unit:"₽")
                    NumberRow(name:"Листов в пачке",value:$form.packCount,unit:"шт.")
                    Divider()
                    if form.valid {
                        LabeledContent("Страница при 5%",value:form.priced ? form.calculate(pages:1,coverage:5).total.rub : "Нет цен").font(.headline)
                    }
                    Text("Нулевая цена исключает статью из расчёта. Изменения пересчитают оценки в истории.").font(.caption).foregroundStyle(.secondary)
                    if !form.valid { Text("Проверьте значения. Масса и ресурс должны быть положительными. Допустимая экономия от 0 до 95%.").foregroundStyle(.orange).font(.caption) }
                    HStack {
                        Button("Сохранить параметры") { save() }.disabled(!form.valid).buttonStyle(.borderedProminent)
                        if saved && form==m.book.rate { Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.pine) }
                    }
                }
            }
            Panel {
                Head("Заправка и корректировка")
                HStack {
                    Text("Уровень").foregroundStyle(.secondary)
                    Slider(value:$level,in:0...100,step:1).accessibilityLabel("Текущий уровень")
                    Text(level.fmt(0)+"%").monospacedDigit().frame(width:50)
                    Button("Указать остаток") { correction=true; confirm=true }.disabled(!form.valid)
                    Button("Новая заправка") { correction=false; confirm=true }.disabled(!form.valid)
                }
                Text("Корректировка учитывает выбранный остаток с текущего момента. Новая заправка устанавливает 100%. История печати сохраняется.").font(.caption).foregroundStyle(.secondary)
                ForEach(m.book.refills.reversed()) { r in
                    Divider()
                    HStack {
                        Text(r.date.stamp).foregroundStyle(.secondary)
                        Text(r.correction ? "Корректировка" : "Заправка")
                        Spacer()
                        Text(r.percent.fmt(0)+"%   ·   "+(r.percent*r.rate.grams/100).mass)
                        if !r.correction && r.rate.refillPrice>0 { Text(r.rate.refillPrice.rub) }
                    }
                }
            }
        }
        .onAppear {
            if !opened { form=m.book.rate; level=m.book.left ?? 100; opened=true }
        }
        .alert(correction ? "Задать остаток \(level.fmt(0))%?" : "Записать полную заправку?",isPresented:$confirm) {
            Button("Отмена",role:.cancel) {}
            Button("Сохранить") {
                save()
                if !correction { level=100 }
                m.book.refills.append(Refill(date:Date(),percent:level,rate:m.book.rate,correction:correction))
                m.save()
            }
        } message: { Text("Будут сохранены текущие параметры картриджа и новая отметка в журнале.") }
    }
    func save() {
        guard form.valid else { return }
        form.calibrated=true
        m.book.rate=form; m.save(); saved=true
    }
}
struct Preferences:View {
    @EnvironmentObject var m:Manager
    @State private var confirm=false
    var body:some View {
        PageBody {
            HStack(alignment:.top,spacing:16) {
                Panel {
                    Head("Профили печати")
                    ProfileControls()
                    Text("Кнопка «+» сохраняет новый профиль. Изменения со звёздочкой временные.").font(.caption).foregroundStyle(.secondary)
                }
                VStack(spacing:16) {
                    Panel {
                        Head("Другие программы")
                        Text("Для Word, Safari и других программ можно передать в CUPS тип бумаги и экономию тонера. Яркость, качество и поля применяются при печати из менеджера.").fixedSize(horizontal:false,vertical:true)
                        Button("Передать параметры в CUPS...") { confirm=true }.disabled(!m.info.matches)
                        Divider()
                        Text("В Word нажмите ⌘P и выберите Canon Print Manager в меню PDF. Откроется предпросмотр без отправки на принтер.").fixedSize(horizontal:false,vertical:true)
                        Button(m.serviceEnabled ? "Пункт PDF добавлен" : "Добавить в меню PDF") { m.addService() }.disabled(m.serviceEnabled)
                    }
                    Panel {
                        Head("Локальная история")
                        Text("Журнал обновляется при запуске и во время работы. Пока приложение закрыто, задания хранит macOS. Если система очистит старые записи до запуска менеджера, эти задания не попадут в историю.").fixedSize(horizontal:false,vertical:true)
                        Text("Сохраняются счётчики и настройки. Имена файлов, страницы и изображения в журнал не записываются.").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                }
            }
            Panel {
                Head("Canon Print Manager 1.0")
                Text("Независимое приложение для Canon LBP2900B USB. Драйвер 1.0.2 работает при 600 dpi. «Черновик» осветляет изображение, «Детально» усиливает полутона. Стандартный режим сохраняет исходный PDF A4 при нейтральных настройках.")
                Text("Тонер оценивается по площади чёрного. Наличие USB и состояние очереди определяются отдельно. Фактический уровень в картридже приложение не измеряет.").foregroundStyle(.secondary)
            }
        }
        .alert("Изменить параметры для вашей учётной записи?",isPresented:$confirm) {
            Button("Отмена",role:.cancel) {}
            Button("Применить") { m.applySettings() }
        } message: { Text("Очередь LBP2900B_USB. Бумага - \(m.profile.stock.title.lowercased()). Экономия тонера - \(m.profile.economy ? "включена" : "выключена").") }
    }
}
