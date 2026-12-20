import PrintCore
import SwiftUI

struct SheetNavigator: View {
    @EnvironmentObject var m: Manager
    @Environment(\.dismiss) var dismiss
    let proof: Proof
    @State private var risky = false
    var body: some View {
        let pages = proof.pages.indices.filter { !risky || proof.pages[$0].edges != 0 }
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Head("Все стороны")
                Text("·  \(pages.count)").foregroundStyle(.secondary)
                Spacer()
                Toggle("Только зоны риска", isOn: $risky)
                Button("Готово") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(
                "Красная полоса отмечает край оригинала, который мог попасть под обрезку. Изображение показывает результат подгонки. Метки не печатаются."
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 14)], spacing: 20) {
                    ForEach(pages, id: \.self) { i in
                        let leaf = proof.pages[i]
                        Button {
                            m.index = i
                            m.showEdges = true
                            m.showOriginal = false
                            dismiss()
                        } label: {
                            VStack(spacing: 6) {
                                if let image = NSImage(data: leaf.preview) {
                                    Image(nsImage: image).resizable().interpolation(.high)
                                        .frame(width: 120, height: 170)
                                        .overlay { EdgeOverlay(mask: leaf.edges) }
                                        .overlay {
                                            Rectangle().stroke(
                                                m.index == i ? Color.pine : .gray.opacity(0.35),
                                                lineWidth: m.index == i ? 2 : 1)
                                        }
                                }
                                Text("№ \(i+1)   ·   " + leaf.scale.fmt(2) + "%").fontWeight(.medium)
                                Text(leaf.frame ? "Есть рамка" : leaf.dots == 0 ? "Пустая" : "Без явной рамки")
                                    .font(.caption).foregroundStyle(.secondary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical, 4)
            }.overlay {
                if pages.isEmpty {
                    ContentUnavailableView("Края в безопасной зоне", systemImage: "checkmark.circle")
                }
            }
        }.frame(width: 640, height: 480).padding(24)
    }
}
