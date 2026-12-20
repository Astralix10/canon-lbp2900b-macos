import CoreGraphics
import Foundation

public enum SheetLayout: Int, Codable, CaseIterable, Identifiable {
    case single = 1
    case two = 2
    case four = 4
    case six = 6
    case eight = 8
    case sixteen = 16
    case booklet = 0
    public var id: Int { rawValue }
    public var title: String {
        switch self {
        case .single: return "По одной странице"
        case .booklet: return "Брошюра A5"
        default: return "\(rawValue) на стороне"
        }
    }
    var cells: (cols: Int, rows: Int) {
        switch self {
        case .single: return (1, 1)
        case .booklet, .two: return (2, 1)
        case .four: return (2, 2)
        case .six: return (3, 2)
        case .eight: return (4, 2)
        case .sixteen: return (4, 4)
        }
    }
}
public enum BindingEdge: String, Codable, CaseIterable, Identifiable {
    case off = "Односторонняя"
    case long = "По длинному краю"
    case short = "По короткому краю"
    public var id: Self { self }
}
public struct Side: Equatable {
    public let numbers: [Int?]
    public let back: Bool
    public let invert: Bool
    public var title: String { numbers.map { $0.map(String.init) ?? "·" }.joined(separator: "  ") }
}

public enum Imposition {
    public static func sides(for range: ClosedRange<Int>, profile p: Profile) -> [Side] {
        let grid = p.grid
        var rows = [[Int?]]()
        if grid == .booklet {
            let count = ((range.count + 3) / 4) * 4
            func value(_ i: Int) -> Int? { i < range.count ? range.lowerBound + i : nil }
            for i in 0..<(count / 4) {
                rows.append([value(count - 1 - 2 * i), value(2 * i)])
                rows.append([value(2 * i + 1), value(count - 2 - 2 * i)])
            }
        } else {
            for i in stride(from: range.lowerBound, through: range.upperBound, by: grid.rawValue) {
                rows.append((0..<grid.rawValue).map { i + $0 <= range.upperBound ? i + $0 : nil })
            }
        }
        return rows.enumerated().map { index, numbers in
            let back = p.edge != .off && index % 2 == 1
            return Side(numbers: numbers, back: back, invert: back && p.edge == .short)
        }
    }
}

extension Render {
    // Impose vector pages before tone processing. Every placement is clipped to
    // its own cell. A4 is always sent portrait to avoid backend auto-rotation.
    static func impose(_ input: Data, plan: [Side], layout: SheetLayout) throws -> Data {
        let doc = try load(input)
        let (cols, rows) = layout.cells
        let horizontal = cols > rows
        let canvas = horizontal ? CGRect(x: 0, y: 0, width: a4.height, height: a4.width) : a4
        let cellW = canvas.width / CGFloat(cols)
        let cellH = canvas.height / CGFloat(rows)
        return try create { ctx in
            for side in plan {
                try Task.checkCancellation()
                ctx.beginPDFPage(nil)
                ctx.saveGState()
                if side.invert {
                    ctx.translateBy(x: a4.width, y: a4.height)
                    ctx.rotate(by: .pi)
                }
                if horizontal {
                    ctx.translateBy(x: a4.width, y: 0)
                    ctx.rotate(by: .pi / 2)
                }
                for (i, n) in side.numbers.enumerated() {
                    guard let n else { continue }
                    guard let page = doc.page(at: n) else { throw PMError.message("Страница \(n) недоступна.") }
                    let gap: CGFloat = layout == .single ? 0 : 7
                    let cell = CGRect(
                        x: CGFloat(i % cols) * cellW, y: CGFloat(rows - 1 - i / cols) * cellH,
                        width: cellW, height: cellH
                    ).insetBy(dx: gap, dy: gap)
                    let box = page.getBoxRect(.cropBox)
                    let wide =
                        abs(page.rotationAngle) % 180 != 0 ? box.height > box.width : box.width > box.height
                    let rotation: Int32 = wide && layout != .booklet ? 90 : 0
                    ctx.saveGState()
                    ctx.clip(to: cell)
                    ctx.concatenate(
                        page.getDrawingTransform(
                            .cropBox, rect: cell, rotate: rotation, preserveAspectRatio: true))
                    ctx.clip(to: box)
                    ctx.drawPDFPage(page)
                    ctx.restoreGState()
                }
                ctx.restoreGState()
                ctx.endPDFPage()
            }
        }
    }
}
extension Proof {
    // Fronts and backs are two separately confirmed, independent IPP jobs.
    public func pass(back: Bool, reverse: Bool = false) throws -> Proof {
        guard duplex, pages.count == sides.count else { throw PMError.message("Нет оборотных сторон.") }
        var indices = sides.indices.filter { sides[$0].back == back }
        if reverse { indices.reverse() }
        guard !indices.isEmpty else { throw PMError.message("Нет сторон для печати.") }
        let doc = try Render.load(pdf)
        let bytes = try Render.create { ctx in
            for i in indices {
                try Task.checkCancellation()
                guard let page = doc.page(at: i + 1) else { throw PMError.message("Ошибка сборки сторон.") }
                ctx.beginPDFPage(nil)
                ctx.saveGState()
                ctx.concatenate(
                    page.getDrawingTransform(.mediaBox, rect: Render.a4, rotate: 0, preserveAspectRatio: true))
                ctx.drawPDFPage(page)
                ctx.restoreGState()
                ctx.endPDFPage()
            }
        }
        var config = profile
        config.binding = .off
        config.layout = .single
        return Proof(
            pdf: bytes, pages: indices.map { pages[$0] }, profile: config, original: nil,
            sides: indices.map { sides[$0] })
    }
}
