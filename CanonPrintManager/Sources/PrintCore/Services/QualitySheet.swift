import CoreGraphics
import CoreText
import Foundation

public enum CheckSheet: String, CaseIterable, Identifiable {
    case standard = "Текст и геометрия"
    case levels = "Серый и полосы"
    case lines = "Резкость и масштаб"
    case duplex = "Проверка переворота"
    public var id: String { rawValue }
    public var hint: String {
        switch self {
        case .standard: return "Проверьте текст, четыре угловые метки и шкалу серого."
        case .levels:
            return
                "Сравните ровность полутонов по ширине листа. Повторяющиеся пробелы или тёмные полосы укажут на дефект печати."
        case .lines: return "Измерьте линию 100 мм и сравните тонкие горизонтальные и вертикальные штрихи."
        case .duplex: return "На просвет проверьте совмещение крестов и направление стрелок после переворота."
        }
    }
    public func make() throws -> Data {
        guard self != .standard else { throw PMError.message("Откройте встроенный образец.") }
        return try Render.create { ctx in
            let mm = 72.0 / 25.4
            func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 11, _ light: Bool = false)
            {
                let font = CTFontCreateWithName("HelveticaNeue" as CFString, size, nil)
                let attr: [NSAttributedString.Key: Any] = [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(
                        gray: light ? 1 : 0, alpha: 1),
                ]
                ctx.textMatrix = .identity
                ctx.textPosition = CGPoint(x: x, y: y)
                CTLineDraw(
                    CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attr)), ctx)
            }
            func line(_ x: CGFloat, _ y: CGFloat, _ xx: CGFloat, _ yy: CGFloat, _ width: CGFloat = 0.6) {
                ctx.setStrokeColor(gray: 0, alpha: 1)
                ctx.setLineWidth(width)
                ctx.move(to: CGPoint(x: x, y: y))
                ctx.addLine(to: CGPoint(x: xx, y: yy))
                ctx.strokePath()
            }
            for side in 1...(self == .duplex ? 2 : 1) {
                ctx.beginPDFPage(nil)
                for x: CGFloat in [32, 563] {
                    for y: CGFloat in [32, 810] {
                        line(x - 8, y, x + 8, y)
                        line(x, y - 8, x, y + 8)
                    }
                }
                label("CANON  /  LBP2900B       •       A4     600 DPI", 54, 778, 10)
                label(rawValue, 54, 739, 25)
                switch self {
                case .levels:
                    for i in 0..<10 {
                        ctx.setFillColor(gray: 1 - CGFloat(i + 1) / 10, alpha: 1)
                        ctx.fill(CGRect(x: 54 + i * 49, y: 635, width: 49, height: 65))
                        label("\((i+1)*10)%", CGFloat(62 + i * 49), 660, 10, i >= 5)
                    }
                    for (i, percent) in [5, 15, 30, 50].enumerated() {
                        let y = CGFloat(510 - 130 * i)
                        ctx.setFillColor(gray: 1 - CGFloat(percent) / 100, alpha: 1)
                        ctx.fill(CGRect(x: 30, y: y, width: 535, height: 88))
                        label("Заливка \(percent)%", 54, y - 17, 10)
                    }
                case .lines:
                    label("100 мм", 54, 682)
                    line(54, 650, 54 + 100 * mm, 650)
                    for i in 0...100 {
                        let x = 54 + CGFloat(i) * mm
                        line(x, 650, x, 650 - CGFloat(i % 10 == 0 ? 17 : 6))
                    }
                    for i in 1...5 {
                        let y = CGFloat(552 - 89 * (i - 1))
                        label("\(i) / 600″", 54, y + 9)
                        for j in 0..<54 {
                            let s = CGFloat(j) * 3
                            let w = CGFloat(i) * 72 / 600
                            line(145 + s, y - 14, 145 + s, y + 36, w)
                            if j < 17 { line(337, y - 14 + s, 533, y - 14 + s, w) }
                        }
                    }
                    for i in 0..<4 {
                        label(
                            "Aa Бб Вв 0123456789   •   Образец текста", 54, 148 - CGFloat(i * 21),
                            CGFloat(6 + i * 2))
                    }
                case .duplex:
                    label(side == 1 ? "ЛИЦО" : "ОБОРОТ", 199, 360, 36)
                    label("ВЕРХ ЛИСТА", 222, 630, 21)
                    line(297.5, 454, 297.5, 593, 4)
                    line(270, 560, 297.5, 593, 4)
                    line(325, 560, 297.5, 593, 4)
                    line(267.5, 421, 327.5, 421)
                    line(297.5, 391, 297.5, 451)
                    label("Поверните лист по длинной стороне", 156, 160, 16)
                default: break
                }
                label("Canon Print Manager    /    2.0", 54, 54, 9)
                ctx.endPDFPage()
            }
        }
    }
}
