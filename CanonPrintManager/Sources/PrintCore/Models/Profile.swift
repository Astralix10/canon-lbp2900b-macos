import Foundation

public enum Stock: String, CaseIterable, Codable, Identifiable {
    case plain = "Plain", light = "PlainL", heavy = "Heavy", extra = "HeavyH"
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .plain: return "Обычная"
        case .light: return "Тонкая"
        case .heavy: return "Плотная"
        case .extra: return "Повышенной плотности"
        }
    }
}

public enum Quality: String, CaseIterable, Codable, Identifiable {
    case draft = "Черновик", normal = "Стандарт", fine = "Детально"
    public var id: Self { self }
}
public struct Profile: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var title = "Основной"
    public var stock = Stock.plain
    public var economy = false
    public var quality = Quality.normal
    public var density: Double = 100
    public var brightness: Double = 0
    public var contrast: Double = 0
    public var scale: Double = 100
    public var dx: Double = 0
    public var dy: Double = 0
    public var margin: Double = 0
    // Optional keys preserve profiles written by Canon Print Manager 1.x.
    public var layout: SheetLayout?
    public var binding: BindingEdge?
    public var coursework: Bool?
    public var saving: Double?
    public var cleanScan: Bool?
    public var protectInk: Bool?
    public var grid:SheetLayout { layout ?? .single }
    public var edge:BindingEdge { grid == .booklet ? .short : binding ?? .off }
    public var savings:Double { min(50,max(0,saving ?? 0)) }
    public var advancedTone:Bool { savings>0 || cleanScan==true }
    public var reference:Profile {
        var p=self
        p.saving=nil; p.cleanScan=nil; p.quality = .normal
        p.density=100; p.brightness=0; p.contrast=0; p.economy=false
        return p
    }
    public var safe:Profile {
        var p=self
        if coursework==true { p.dx=0; p.dy=0; p.scale=100; p.margin=0 }
        return p
    }
    public init() {}
    public static var presets: [Profile] {
        let base=Profile()
        var eco=Profile()
        eco.title="Черновик"; eco.economy=true; eco.quality = .draft
        var crisp=Profile()
        crisp.title="Чёткий текст"; crisp.quality = .fine; crisp.contrast=16
        return [base,eco,crisp]
    }
    public var adjustment: [UInt8] {
        (0...255).map { v in
            if v == 255 { return 255 }
            let ink = 1 - Double(v)/255
            let a = (ink - 0.5) * (1 + contrast/100) + 0.5 - brightness/100
            let value = pow(max(0, min(1,a)), quality == .fine ? 0.84 : 1)
            let k = value * density/100 * (quality == .draft ? 0.72 : 1)
            return UInt8(clamping: Int(((1-k)*255).rounded()))
        }
    }
    public var transformsTone: Bool {
        advancedTone || quality != .normal || brightness != 0 || contrast != 0 || density != 100
    }
    public var transformsLayout: Bool { scale != 100 || margin != 0 || dx != 0 || dy != 0 }
}

public enum PMError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case let .message(s)=self { return s }; return nil }
}
