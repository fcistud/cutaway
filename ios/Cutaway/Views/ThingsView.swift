import SwiftUI

/// Everything you can put in a room: over a hundred models, what you've cut out, and what you're thinking of buying.
struct ThingsView: View {
    var openCamera: (CameraStart) -> Void
    var cutOut: () -> Void
    @ObservedObject private var cutouts = Cutouts.shared
    @ObservedObject private var products = Products.shared
    @AppStorage("units") private var unitsRaw = UnitSystem.localDefault.rawValue
    @State private var search = ""
    @State private var category = ""
    @State private var open: Opened?
    @State private var shopping = false
    @State private var deleting: Cutout?

    struct Opened: Identifiable { var id: String }

    private var units: UnitSystem { UnitSystem(rawValue: unitsRaw) ?? .metric }
    private var categories: [LibraryCategory] {
        let all = Library.categories
        return Library.funFirst.compactMap { id in all.first { $0.id == id } } + all.filter { !Library.funFirst.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                    if search.isEmpty {
                        if category.isEmpty { yours }
                        ForEach(categories.filter { category.isEmpty || $0.id == category }) { c in
                            shelf(c.name, Library.items(in: c.id))
                        }
                    } else {
                        let found = Library.search(search)
                        if found.isEmpty {
                            Text("Nothing called that. Try sofa, dog or shark.").font(.body).foregroundStyle(.secondary).padding(24)
                        } else { shelf("", found) }
                    }
                    Text("Free models by Quaternius, given to the public domain.").font(.footnote).foregroundStyle(.secondary).padding(16)
                }
            }
            .background(Theme.desk)
            .safeAreaInset(edge: .top, spacing: 0) { if search.isEmpty { chips } }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Dog, sofa, dinosaur…")
            .navigationTitle("Things")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(item: $open) { o in
            ThingSheet(model: o.id, units: units) { start in open = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { openCamera(start) } }
                .tint(Theme.accent)
        }
        .sheet(isPresented: $shopping) {
            ShopImportView(units: units) { p in shopping = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { open = Opened(id: p.itemModelID) } }.tint(Theme.accent)
        }
        .confirmationDialog("Delete this cutout?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete cutout", role: .destructive) { if let c = deleting { cutouts.delete(c) }; deleting = nil }
        } message: { Text("Videos it's already in keep their finished copies.") }
        .onAppear { if let id = ScreenshotMode.openThing { ScreenshotMode.openThing = nil; open = Opened(id: id) } }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("All", category.isEmpty) { category = "" }
                ForEach(categories) { c in chip(c.name, category == c.id) { category = c.id } }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .background(Theme.desk)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }

    private func chip(_ t: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button { UISelectionFeedbackGenerator().selectionChanged(); go() } label: {
            Text(t).font(Theme.heading(17, relativeTo: .subheadline))
                .padding(.horizontal, 12).frame(minHeight: 38)
                .background(on ? Theme.tape : Theme.paper)
                .foregroundStyle(on ? Theme.ink : Theme.pen)
                .overlay(Rectangle().strokeBorder(Theme.pen.opacity(on ? 1 : 0.35), lineWidth: 1.2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Your own: cutouts, things from shops, and the ways to add more.
    private var yours: some View {
        VStack(alignment: .leading, spacing: 0) {
            PartHeading("Yours").padding(.horizontal, 16).padding(.top, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 4) {
                    maker("Cut out of a photo", "scissors", cutOut).accessibilityIdentifier("things.cutout")
                    maker("From a shop's page", "link") { shopping = true }.accessibilityIdentifier("things.shop")
                    ForEach(cutouts.all) { c in
                        StickerTile(name: c.name, model: c.model) { open = Opened(id: c.model) }
                            .frame(width: 112)
                            .contextMenu { Button(role: .destructive) { deleting = c } label: { Label("Delete", systemImage: "trash") } }
                    }
                    ForEach(products.all) { p in
                        StickerTile(name: p.name, model: p.itemModelID) { open = Opened(id: p.itemModelID) }
                            .frame(width: 112)
                            .contextMenu { Button(role: .destructive) { products.delete(p) } label: { Label("Delete", systemImage: "trash") } }
                    }
                }
                .padding(.horizontal, 12)
            }
            .padding(.top, 8)
        }
    }

    private func maker(_ t: String, _ symbol: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 28, weight: .semibold)).foregroundStyle(Theme.ink)
                    .frame(width: 88, height: 88).background(Theme.tape).overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 2))
                Text(t).font(.footnote.weight(.semibold)).foregroundStyle(Theme.pen).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
            }
            .frame(width: 112).padding(.top, 8)
        }
        .buttonStyle(SheetPressStyle())
    }

    private func shelf(_ name: String, _ items: [LibraryItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !name.isEmpty { PartHeading(name).padding(.horizontal, 16).padding(.top, 18) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 3), spacing: 4) {
                ForEach(items) { lib in
                    StickerTile(name: lib.name, model: lib.id) { open = Opened(id: lib.id) }.accessibilityIdentifier("thing.\(lib.id)")
                }
            }
            .padding(.horizontal, 10).padding(.top, 4)
        }
    }
}

/// A sticker and its name, lying straight on the desk.
struct StickerTile: View {
    var name: String
    var model: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                StickerView(model: model).frame(height: 104).frame(maxWidth: .infinity)
                Text(name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.pen).lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPress())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isButton)
    }
}

/// One thing up close: turning, at its real size beside a person, with something true about it.
struct ThingSheet: View {
    var model: String
    var units: UnitSystem
    var onCamera: (CameraStart) -> Void
    @EnvironmentObject private var store: RoomStore
    @Environment(\.dismiss) private var dismiss
    @State private var real = false

    private var lib: LibraryItem? { Library.item(model) }
    private var product: Product? { Products.shared.all.first { $0.itemModelID == model } }
    private var size: Float { real ? Float(lib?.real ?? 1) : StageModels.usualSize(model) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SpinView(model: model, size: size).frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(StageModels.name(model)).font(Theme.numbers(32, relativeTo: .title)).lineLimit(2).minimumScaleFactor(0.7)
                        Spacer()
                        Text(measure).font(Theme.numbers(24)).monospacedDigit()
                    }
                    .foregroundStyle(Theme.pen)
                    if let l = lib, l.real != nil {
                        Picker("Size", selection: $real) { Text("Room size").tag(false); Text("Real size").tag(true) }.pickerStyle(.segmented)
                    }
                    if let f = lib?.fact(in: units) { Text(f).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    if let p = product, let shop = p.shop {
                        Text([p.price, shop].compactMap { $0 }.joined(separator: " from ")).font(.body).foregroundStyle(.secondary)
                    }
                    Button { onCamera(.thing(model)) } label: { Label("Put it in my room", systemImage: "camera.fill") }
                        .buttonStyle(TapeButtonStyle()).accessibilityIdentifier("thing.camera")
                    if let p = product {
                        Button { onCamera(.product(p.id)) } label: { Label("See if it fits", systemImage: "ruler") }.buttonStyle(TapeButtonStyle(prominent: false))
                    }
                }
                .padding(16)
                .background(Theme.paper)
                .overlay(alignment: .top) { Rectangle().fill(Theme.pen).frame(height: 1.5) }
            }
            .background(Theme.stage)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var measure: String {
        if let l = lib, l.fit == .stretch { return Fmt.dims(l.width, l.depth, l.height, units) }
        if let p = product { return Fmt.dims(p.width, p.depth, p.height, units) }
        let m = Double(size)
        return (units == .metric && m < 0.1 ? String(format: "%.1f cm", m * 100) : Fmt.length(m, units)) + (lib?.height == 0 ? " long" : " tall")
    }
}
