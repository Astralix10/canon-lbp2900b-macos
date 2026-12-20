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
            statusCard
            HStack(alignment:.top,spacing:16) {
                calibrationCard
                costCard
            }
            refillCard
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
    private var statusCard: some View {
        Panel {
            HStack(spacing:24) {
                GaugeRing(level:m.book.left).frame(width:112,height:112)
                VStack(alignment:.leading,spacing:9) {
                    Head(m.book.rate.cartridge ?? "Остаток тонера")
                    if let left=m.book.left {
                        let mass = m.book.rate.hasMass ? "   ·   ≈ " + (m.book.rate.grams*left/100).mass : ""
                        Text("≈ " + String(m.book.standardPagesLeft ?? 0) + " стр. при 5%" + mass)
                            .font(.title2.weight(.semibold))
                        if let pages = m.book.pagesLeft, pages != m.book.standardPagesLeft {
                            Text("При текущем заполнении - около \(pages) стр.").foregroundStyle(.secondary)
                        }
                        if let date=m.book.predictedDate(now:Date()) {
                            Text("Прогноз следующей заправки - "+date.formatted(date:.long,time:.omitted)).foregroundStyle(.secondary)
                        } else { Text("Для прогноза даты нужен хотя бы день печати после отметки.").foregroundStyle(.secondary) }
                    } else {
                        Text("Выберите модель или задайте ресурс, затем укажите текущий уровень. Если он неизвестен, начните учёт со следующей заправки.")
                            .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                }
                Spacer()
            }
        }
    }

    private var calibrationCard: some View {
        Panel {
            Head("Калибровка")
            Picker("Модель",selection:Binding(
                get:{ form.cartridge ?? "" },
                set:{ form.selectCartridge($0.isEmpty ? nil : $0) }
            )) {
                Text("Свои параметры").tag("")
                Text(Calibration.cactus).tag(Calibration.cactus)
            }
            if form.cartridge == Calibration.cactus {
                VStack(alignment:.leading,spacing:4) {
                    Text("Чёрный  ·  С чипом  ·  8 000 страниц").font(.callout.weight(.medium))
                    Text("Ресурс по данным Cactus. За основу расчёта принято 5% заполнения A4. Чип не передаёт показания в приложение.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    if form.yield != Calibration.cactusYield {
                        Button("Вернуть ресурс 8 000 стр.") { form.yield = Calibration.cactusYield }.buttonStyle(.link)
                    }
                }
            } else if !m.book.rate.calibrated {
                Label("Начальные значения даны для примера.",systemImage:"info.circle").foregroundStyle(.secondary)
            }
            NumberRow(name:"Ресурс при 5%",value:$form.yield,unit:"стр.")
            NumberRow(name:"Масса тонера",value:$form.grams,unit:"г")
            Text(form.hasMass ? "Масса введена вручную. Указывайте вес порошка без корпуса картриджа." : "При массе 0 г расход показывается в процентах от ресурса.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            NumberRow(name:"Заполнение из других программ",value:$form.externalCoverage,unit:"%")
            NumberRow(name:"Снижение расхода в режиме экономии",value:$form.economyDiscount,unit:"%")
            Divider()
            Text("Для калибровки по факту умножьте число отпечатанных листов на среднее заполнение в процентах и разделите на 5. Полученное число укажите как ресурс одной полной заправки.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }

    private var costCard: some View {
        Panel {
            Head("Стоимость")
            NumberRow(name:"Картридж или заправка",value:$form.refillPrice,unit:"₽")
            NumberRow(name:"Пачка бумаги",value:$form.packPrice,unit:"₽")
            NumberRow(name:"Листов в пачке",value:$form.packCount,unit:"шт.")
            Divider()
            if form.valid {
                LabeledContent("Страница при 5%",value:form.priced ? form.calculate(pages:1,coverage:5).total.rub : "Нет цен").font(.headline)
                Text(form.costNote).font(.caption).foregroundStyle(.secondary)
            }
            Text("Нулевая цена исключает статью из расчёта. Изменения пересчитают оценки в истории.").font(.caption).foregroundStyle(.secondary)
            if !form.valid { Text("Проверьте значения. Задайте положительный ресурс и массу от 0 до 5000 г. Допустимая экономия от 0 до 95%.").foregroundStyle(.orange).font(.caption) }
            HStack {
                Button("Сохранить параметры") { save() }.disabled(!form.valid).buttonStyle(.borderedProminent)
                if saved && form==m.book.rate { Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.pine) }
            }
        }
    }

    private var refillCard: some View {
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
            ForEach(Array(m.book.refills.reversed())) { r in
                Divider()
                HStack {
                    Text(r.date.stamp).foregroundStyle(.secondary)
                    Text(r.correction ? "Корректировка" : "Заправка")
                    Spacer()
                    Text(refillAmount(r))
                    if !r.correction && r.rate.refillPrice>0 { Text(r.rate.refillPrice.rub) }
                }
            }
        }
    }

    private func refillAmount(_ r: Refill) -> String {
        let percent = r.percent.fmt(0)+"%"
        guard r.rate.hasMass else { return percent }
        let grams = r.percent * r.rate.grams / 100
        return percent + "   ·   " + grams.mass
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
                    ProfileControls().disabled(m.turn != nil || m.sending)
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
                        Text("Драйвер 1.1.0 оставляет до 1 024 записей с номерами, временем и суммарными счётчиками точек. Менеджер учитывает только ваши завершённые задания.").fixedSize(horizontal:false,vertical:true)
                        Text("Журнал обновляется при запуске и во время работы. Пока приложение закрыто, задания хранит macOS. Если система очистит старые записи до запуска менеджера, эти задания не попадут в историю.").fixedSize(horizontal:false,vertical:true)
                        Text("Сохраняются счётчики и настройки. Имена файлов, страницы и изображения в журнал не записываются.").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                }
            }
            SystemPreferences()
            Panel {
                Head("Canon Print Manager 2.0")
                Text("Независимое приложение для Canon LBP2900B USB. Базовое разрешение 600 dpi. Драйвер 1.1.0 добавляет учёт по растру. «Черновик» осветляет изображение, «Детально» усиливает полутона. Стандартный режим сохраняет исходный PDF A4 при нейтральных настройках.")
                Text("Тонер оценивается по площади чёрного. Наличие USB и состояние очереди определяются отдельно. Фактический уровень в картридже приложение не измеряет.").foregroundStyle(.secondary)
            }
        }
        .alert("Изменить параметры для вашей учётной записи?",isPresented:$confirm) {
            Button("Отмена",role:.cancel) {}
            Button("Применить") { m.applySettings() }
        } message: { Text("Очередь LBP2900B_USB. Бумага - \(m.profile.stock.title.lowercased()). Экономия тонера - \(m.profile.economy ? "включена" : "выключена").") }
    }
}
