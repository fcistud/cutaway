import SwiftUI

/// Anything you can put in a room, shown as a sticker: a library model, something you cut out, or a product's photo.
struct StickerView: View {
    var model: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let i = image {
                Image(uiImage: i).resizable().scaledToFit()
            } else {
                // its shape, waiting: no spinner for something this quick
                RoundedRectangle(cornerRadius: 10).fill(Theme.pen.opacity(0.08)).padding(8)
            }
        }
        .accessibilityHidden(true)
        .onAppear(perform: load)
        .onChange(of: model) { _, _ in image = nil; load() }
    }

    private func load() {
        if let lib = Library.item(model) {
            ModelCache.shared.sticker(lib) { image = $0 }
        } else if let c = Cutouts.shared.cutout(model) {
            image = Cutouts.shared.image(c)
        } else if let p = Products.shared.all.first(where: { $0.itemModelID == model }) {
            image = Products.shared.photo(p)
            if image == nil, let id = Library.model(for: p.kind, width: p.width, depth: p.depth, height: p.height), let lib = Library.item(id) {
                ModelCache.shared.sticker(lib) { image = $0 }
            }
        }
    }
}

/// A symbol cut out as a sticker, for things there's no model of.
struct SymbolSticker: View {
    var symbol: String

    var body: some View {
        ZStack {
            ForEach(0..<12, id: \.self) { i in
                let a = Double(i) / 12 * 2 * .pi
                drawing.foregroundStyle(.white).offset(x: cos(a) * 3.5, y: sin(a) * 3.5)
            }
            drawing.foregroundStyle(Theme.ink)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1.5)
        .accessibilityHidden(true)
    }

    private var drawing: some View { Image(systemName: symbol).resizable().scaledToFit().fontWeight(.medium) }
}

/// A few stickers overlapping, as if stuck down in a hurry: for scenes.
struct StickerPile: View {
    var models: [String]

    var body: some View {
        GeometryReader { g in
            let n = models.count, side = min(g.size.height, g.size.width) * (n == 1 ? 1 : (n == 2 ? 0.84 : 0.72))
            ZStack {
                ForEach(Array(models.enumerated()), id: \.offset) { i, m in
                    let at = n == 1 ? 0.0 : Double(i) / Double(n - 1) - 0.5
                    StickerView(model: m)
                        .frame(width: side, height: side)
                        .rotationEffect(.degrees(n == 1 ? 0 : at * 14))
                        .offset(x: at * (g.size.width - side) * 0.98, y: (i % 2 == 0 ? 1 : -1) * (n == 1 ? 0 : g.size.height * 0.07))
                        .zIndex(i == n / 2 ? 1 : 0)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityHidden(true)
    }
}

/// A strip of torn masking tape with a word or two on it.
struct TapeLabel: View {
    var text: String
    var size: CGFloat = 17

    var body: some View {
        Text(text)
            .font(Theme.heading(size, relativeTo: .subheadline))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(TornTape().fill(Theme.tape))
    }
}

/// Straight top and bottom, ragged ends.
struct TornTape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let teeth = max(3, Int(r.height / 5)), h = r.height / CGFloat(teeth), k: CGFloat = 2.6
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        for i in 0..<teeth {
            p.addLine(to: CGPoint(x: r.maxX - k, y: r.minY + (CGFloat(i) + 0.5) * h))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + CGFloat(i + 1) * h))
        }
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        for i in (0..<teeth).reversed() {
            p.addLine(to: CGPoint(x: r.minX + k, y: r.minY + (CGFloat(i) + 0.5) * h))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + CGFloat(i) * h))
        }
        p.closeSubpath()
        return p
    }
}
