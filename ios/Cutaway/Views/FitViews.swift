import SwiftUI

/// Pick something to try in the room: a standard size, something from a shop, your own size, furniture from your
/// other rooms, or anything in the 3D library.
struct FitSheet: View {
    var units: UnitSystem
    /// Your other rooms, so furniture you already own can be tried here: handy when moving house.
    var others: [Room] = []
    /// Adds one thing; the second value is the sizes to compare it with (option labels), if any.
    var onAdd: (Item, [String]) -> Void
    @Environment(\.dismiss) var dismiss
    @ObservedObject var products = Products.shared
    @State var name = ""
    @State var w: Double?
    @State var d: Double?
    @State var h: Double?
    @State var shopping = false
    @State var path: [String] = []

    private var unitWord: String { units == .imperial ? "in" : "cm" }
    private var toMetres: Double { units == .imperial ? 0.0254 : 0.01 }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(Sizes.categories) { c in
                            Button { path.append(c.id) } label: { CategoryTile(category: c) }
                                .buttonStyle(SheetPressStyle())
                                .accessibilityIdentifier("fit.category.\(c.id)")
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                    .listRowBackground(Color.clear)
                } header: { Text("Standard sizes") } footer: {
                    Text("Every common size, by country. Pick several to compare them in the same spot.")
                }

                Section {
                    Button { shopping = true } label: {
                        Label("Paste a link or a screenshot", systemImage: "bag")
                    }
                    ForEach(products.all) { p in
                        Button { add(Products.item(for: p)) } label: { ProductRow(product: p, units: units) }
                    }
                } header: { Text("From a shop") } footer: {
                    Text("Cutaway reads the size and the photo from the shop's page, on your iPhone.")
                }

                Section {
                    TextField("What is it?", text: $name)
                    HStack {
                        TextField("Width", value: $w, format: .number).keyboardType(.decimalPad).accessibilityIdentifier("own.width")
                        Text("×").foregroundStyle(.secondary)
                        TextField("Depth", value: $d, format: .number).keyboardType(.decimalPad).accessibilityIdentifier("own.depth")
                        Text("×").foregroundStyle(.secondary)
                        TextField("Height", value: $h, format: .number).keyboardType(.decimalPad).accessibilityIdentifier("own.height")
                        Text(unitWord).foregroundStyle(.secondary)
                    }
                    Button("Add it to the room") {
                        guard let w = w, let d = d, w > 0, d > 0 else { return }
                        let label = name.isEmpty ? "My item" : name
                        var it = Item(kind: Products.guessKind(label), label: label, x: 0, y: 0, bottom: 0, width: w * toMetres,
                                      depth: d * toMetres, height: h.map { $0 * toMetres } ?? 0.8, angle: 0, evidence: .estimated, planned: true)
                        if it.kind == .box { it.model = nil }
                        add(it)
                    }
                    .disabled((w ?? 0) <= 0 || (d ?? 0) <= 0)
                    .accessibilityIdentifier("own.add")
                } header: { Text("Your own size") } footer: { Text("Copy the sizes from the shop's listing: width, then depth, then height.") }

                let owned = others.filter { !$0.items.isEmpty }
                if !owned.isEmpty {
                    Section {
                        ForEach(owned) { other in
                            ForEach(other.items) { it in
                                Button {
                                    var copy = it
                                    copy.id = UUID(); copy.planned = true; copy.angle = 0
                                    add(copy)
                                } label: {
                                    HStack(spacing: 12) {
                                        Footprint(width: it.width, depth: it.depth)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(it.label).foregroundStyle(.primary)
                                            Text("\(Fmt.dims(it.width, it.depth, it.height, units)), from \(other.name)")
                                                .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                                        }
                                    }
                                }
                            }
                        }
                    } header: { Text("Furniture from your other rooms") } footer: {
                        Text("Moving house? Scan the rooms you're leaving, then check your furniture fits in the new place.")
                    }
                }

                Section {
                    NavigationLink(value: "library") {
                        Label("Sofas, plants, lamps, a dinosaur…", systemImage: "cube")
                    }
                } header: { Text("From the 3D library") }
            }
            .onDesk()
            .doneOverKeyboard()
            .navigationTitle("Will it fit?")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { id in
                if id == "library" {
                    LibraryView(title: "3D library", funFirst: false) { lib in add(Item.from(lib)) }
                } else if let c = Sizes.category(id) {
                    SizeListView(category: c, units: units) { item, compare in onAdd(item, compare); dismiss() }
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                if let c = ScreenshotMode.openSizes { ScreenshotMode.openSizes = nil; path = [c] }
            }
            .sheet(isPresented: $shopping) {
                ShopImportView(units: units) { product in
                    shopping = false
                    add(Products.item(for: product))
                }
                .tint(Theme.accent)
            }
        }
    }

    private func add(_ it: Item) {
        onAdd(it, [])
        dismiss()
    }
}

/// A standard-size category as a tile: what it is, its name and how many sizes it holds where you are.
struct CategoryTile: View {
    var category: SizeCategory

    /// The model that stands for it: the one its sizes are shown with.
    private var picture: String? {
        if category.id == "kids" { return "bed-bunk" }
        let o = category.options(for: .local).first ?? category.options.first
        return category.model ?? o.flatMap { Library.model(for: category.kind, width: $0.w, depth: $0.d, height: $0.h) }
    }

    var body: some View {
        let n = category.hasRegions ? category.options(for: .local).count : category.options.count
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let m = picture { StickerView(model: m).padding(8) } else {
                    SymbolSticker(symbol: category.symbol).padding(16)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 92)
            .background(Theme.stage)
            Rectangle().fill(Theme.pen).frame(height: 1.5)
            VStack(alignment: .leading, spacing: 0) {
                Text(category.name).font(Theme.heading(19, relativeTo: .headline)).foregroundStyle(Theme.pen).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(n) sizes").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .sheetBorder()
        .accessibilityElement(children: .combine)
    }
}

/// Every standard size in a category, drawn to one scale. Tap one to try it, or tick several to compare them.
struct SizeListView: View {
    var category: SizeCategory
    var units: UnitSystem
    var onAdd: (Item, [String]) -> Void
    @State var region: SizeRegion = .local
    @State var ticked: [String] = []

    private var options: [SizeOption] { category.hasRegions ? category.options(for: region) : category.options }
    private var scale: Double { max(1.2, (category.options.map { max($0.w, $0.d) }.max() ?? 2)) }

    var body: some View {
        List {
            if category.hasRegions {
                Section {
                    Picker("Sizes from", selection: $region) {
                        ForEach(SizeRegion.allCases.filter { r in category.options.contains { $0.regions.contains(r) } }) { r in
                            Text(r.title).tag(r)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            Section {
                ForEach(options) { o in
                    HStack(spacing: 12) {
                        Button { onAdd(Sizes.item(o, in: category), []) } label: {
                            HStack(spacing: 12) {
                                Footprint(width: o.w, depth: o.d, across: scale)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(o.name).foregroundStyle(.primary)
                                    Text(o.nominal ?? Fmt.dims(o.w, o.d, o.h, units)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                                    if o.nominal != nil {
                                        Text(Fmt.dims(o.w, o.d, o.h, units)).font(.caption).foregroundStyle(.tertiary).monospacedDigit()
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("fit.size")
                        Button { toggle(o.label) } label: {
                            Image(systemName: ticked.contains(o.label) ? "checkmark.square.fill" : "square")
                                .font(.title3).foregroundStyle(ticked.contains(o.label) ? Theme.accent : Color.secondary)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(ticked.contains(o.label) ? "Don't compare \(o.name)" : "Compare \(o.name)")
                    }
                }
            } footer: { Text(category.note + " Drawn to one scale.") }
        }
        .onDesk()
        .navigationTitle(category.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if ticked.count >= 2 {
                Button {
                    let first = category.options.first { $0.label == ticked[0] }!
                    onAdd(Sizes.item(first, in: category), ticked)
                } label: { Text("Compare \(ticked.count) sizes in the room") }
                .buttonStyle(TapeButtonStyle())
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Theme.desk)
                .accessibilityIdentifier("fit.compare")
            }
        }
        .onAppear {
            if ScreenshotMode.screen == "sizes" { ticked = Array(options.prefix(5).map(\.label).suffix(3)) }
        }
    }

    private func toggle(_ label: String) {
        if let i = ticked.firstIndex(of: label) { ticked.remove(at: i) } else if ticked.count < 5 { ticked.append(label) }
    }
}

/// A piece of furniture seen from above, at one scale for every row, so sizes compare at a glance.
struct Footprint: View {
    var width: Double
    var depth: Double
    /// Metres across the box.
    var across: Double = 2.6

    var body: some View {
        Canvas { ctx, size in
            let k = min(size.width, size.height) / CGFloat(across)
            let w = CGFloat(min(width, across)) * k, d = CGFloat(min(depth, across)) * k
            let r = CGRect(x: (size.width - w) / 2, y: (size.height - d) / 2, width: max(w, 2), height: max(d, 2))
            ctx.fill(Path(r), with: .color(Theme.tape))
            ctx.stroke(Path(r), with: .color(Theme.ink), lineWidth: 1.2)
        }
        .frame(width: 44, height: 44)
        .accessibilityHidden(true)
    }
}

/// What's selected in a room, with how it fits, its sizes, and what you can do with it. Used on the plan and in 3D.
struct ItemPanel: View {
    var room: Room
    var item: Item
    var units: UnitSystem
    /// Sizes being compared (option labels).
    @Binding var compare: [String]
    var onChange: (Room) -> Void
    var onEdit: () -> Void
    var onClose: () -> Void
    @AppStorage("sizeRegion") var regionRaw = SizeRegion.local.rawValue

    private var category: SizeCategory? { Sizes.category(of: item) }
    private var region: SizeRegion { SizeRegion(rawValue: regionRaw) ?? .local }
    private var siblings: [SizeOption] {
        guard let c = category else { return [] }
        let mine = c.options.first { $0.label == item.sizeName }
        let r = mine?.regions.count == 1 ? mine!.regions.first! : region
        return c.hasRegions ? c.options(for: r) : c.options
    }

    var body: some View {
        let report = HowItFits.report(item, in: room, units: units)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.label).font(Theme.heading(22, relativeTo: .headline)).lineLimit(1)
                if item.planned {
                    Text("Trying it").font(.caption.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Theme.tape).foregroundStyle(Theme.ink)
                } else {
                    EvidenceChip(evidence: item.evidence)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(width: 32, height: 32)
                }
                .accessibilityLabel("Close")
            }
            let comparing = !compare.isEmpty && category != nil
            if !comparing {
                Text(Fmt.dims(item.width, item.depth, item.height, units) + (Sizes.option(named: item.sizeName, in: category?.id)?.nominal.map { ", \($0)" } ?? ""))
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(2)
            }
            if item.planned {
                Label(comparing ? report.short(units) : report.headline, systemImage: report.verdict.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(colour(report.verdict))
                    .lineLimit(comparing ? 2 : nil)
                    .fixedSize(horizontal: false, vertical: !comparing)
                    .accessibilityIdentifier("fit.verdict")
                if comparing, let c = category {
                    // the sizes side by side, short enough to leave the plan in view: their outlines are drawn on it
                    let rows = HowItFits.compare(item, sizes: c.options.filter { compare.contains($0.label) }, in: c, room: room, units: units)
                    ScrollView {
                        CompareTable(rows: rows, current: item.sizeName, units: units) { pick($0) }
                    }
                    .frame(maxHeight: CGFloat(min(rows.count, 4)) * 33 + 2)
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    ClearanceStrip(clearances: report.clearances, units: units)
                    ForEach(report.notes.filter { $0.text != report.headline }.prefix(2), id: \.self) { n in
                        Text("• " + n.text).font(.footnote).foregroundStyle(n.level == .good ? .secondary : Color(Theme.uiPen))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !comparing && siblings.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(siblings) { o in
                                Button { pick(o) } label: {
                                    Text(o.name).font(.footnote.weight(.semibold))
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(o.label == item.sizeName ? Theme.tape : Theme.paper)
                                        .foregroundStyle(o.label == item.sizeName ? Theme.ink : Theme.pen)
                                        .overlay(Rectangle().strokeBorder(Theme.pen.opacity(0.6), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                HStack {
                    Button { update { $0.angle += .pi / 2 } } label: { Label("Turn", systemImage: "rotate.right") }
                    Button { update { $0.angle += .pi / 12 } } label: { Label("15°", systemImage: "dial.low") }
                    if category != nil && siblings.count > 1 {
                        Button {
                            compare = compare.isEmpty ? neighbours() : []
                        } label: { Label(compare.isEmpty ? "Compare" : "Done", systemImage: "square.stack.3d.up") }
                        .accessibilityIdentifier("fit.compareAll")
                    } else {
                        Button(action: onEdit) { Label("Size", systemImage: "ruler") }
                    }
                    Spacer()
                    Button(role: .destructive) { remove() } label: { Label("Remove", systemImage: "trash").labelStyle(.iconOnly) }
                }
                .buttonStyle(SheetButtonStyle())
                .labelStyle(.titleAndIcon)
            } else {
                Text("Scanned furniture stays where it was measured. Add a copy to try it somewhere else.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button {
                    var r = room
                    var copy = item
                    copy.id = UUID(); copy.planned = true
                    copy.x += 0.3; copy.y += 0.3
                    r.items.append(copy)
                    onChange(r)
                } label: { Label("Add a copy I can move", systemImage: "plus.square.on.square") }
                .buttonStyle(SheetButtonStyle())
                Button(action: onEdit) { Label("Wrong size or name? Edit it", systemImage: "pencil") }
                    .font(.footnote)
            }
        }
        .padding(14)
        .foregroundStyle(Theme.pen)
        .sheetBorder()
    }

    private func colour(_ v: HowItFits.Verdict) -> Color {
        switch v {
        case .roomy, .fits: return Theme.color(for: .measured)
        case .tight: return Theme.color(for: .estimated)
        case .blocks, .doesNotFit: return .red
        }
    }

    private func update(_ change: (inout Item) -> Void) {
        var r = room
        guard let i = r.items.firstIndex(where: { $0.id == item.id }) else { return }
        change(&r.items[i])
        onChange(r)
    }

    /// The size you're trying and the ones either side of it: four to compare, more from the size list.
    private func neighbours() -> [String] {
        let labels = siblings.map(\.label)
        guard let i = labels.firstIndex(of: item.sizeName ?? "") else { return Array(labels.prefix(4)) }
        let lo = max(0, min(i - 1, labels.count - 4))
        return Array(labels[lo..<min(labels.count, lo + 4)])
    }

    private func pick(_ o: SizeOption) {
        guard let c = category else { return }
        if o.regions.count == 1 { regionRaw = o.regions.first!.rawValue }
        update { $0 = HowItFits.resized($0, to: o, in: c) }
    }

    private func remove() {
        var r = room
        r.items.removeAll { $0.id == item.id }
        compare = []
        onChange(r)
        onClose()
    }
}

/// The space on each side as a row of short cells: Front 85 cm · Left 60 cm · Right 32 cm · Back: wall.
struct ClearanceStrip: View {
    var clearances: [HowItFits.Clearance]
    var units: UnitSystem
    var body: some View {
        HStack(spacing: 0) {
            ForEach(clearances) { c in
                VStack(alignment: .leading, spacing: 0) {
                    Text(c.side.title).font(.caption2).foregroundStyle(.secondary)
                    Text(c.againstWall ? "against" : (c.distance.map { Fmt.length($0, units) } ?? "open"))
                        .font(Theme.numbers(16)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle((c.distance ?? 9) > 0.04 && (c.distance ?? 9) < 0.45 ? Theme.color(for: .estimated) : Theme.pen)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .overlay(alignment: .leading) { if c.side != .front { Rectangle().fill(Theme.rule).frame(width: 1) } }
            }
        }
        .overlay(Rectangle().strokeBorder(Theme.rule, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Several sizes tried in the same spot: each one's verdict, and the tightest side. Tap one to keep it.
struct CompareTable: View {
    var rows: [(SizeOption, Item, HowItFits.Report)]
    var current: String?
    var units: UnitSystem
    var onPick: (SizeOption) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                let (o, _, r) = rows[i]
                Button { onPick(o) } label: {
                    HStack(spacing: 8) {
                        Text(o.name).font(.footnote.weight(o.label == current ? .bold : .regular)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(detail(r)).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                        Label(r.verdict.word, systemImage: r.verdict.symbol).font(.caption.weight(.semibold))
                            .foregroundStyle(r.verdict <= .fits ? Theme.color(for: .measured) : (r.verdict == .tight ? Theme.color(for: .estimated) : .red))
                            .frame(width: 104, alignment: .leading)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(o.label == current ? Theme.tape.opacity(0.35) : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if i < rows.count - 1 { Rectangle().fill(Theme.rule).frame(height: 1) }
            }
        }
        .overlay(Rectangle().strokeBorder(Theme.rule, lineWidth: 1))
    }

    private func detail(_ r: HowItFits.Report) -> String {
        guard r.fit.fits else { return "" }
        let open = r.clearances.filter { !$0.againstWall }.compactMap { $0.distance }
        return open.min().map { "\(Fmt.length($0, units)) min" } ?? ""
    }
}

/// A product you've saved from a shop: its photo, name and size.
struct ProductRow: View {
    var product: Product
    var units: UnitSystem
    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let img = Products.shared.photo(product) {
                    Image(uiImage: img).resizable().scaledToFit()
                } else {
                    Footprint(width: product.width, depth: product.depth)
                }
            }
            .frame(width: 44, height: 44)
            .background(Color.white)
            .overlay(Rectangle().strokeBorder(Theme.rule, lineWidth: 1))
            VStack(alignment: .leading, spacing: 1) {
                Text(product.name).foregroundStyle(.primary).lineLimit(1)
                Text([Fmt.dims(product.width, product.depth, product.height, units), product.shop].compactMap { $0 }.joined(separator: ", "))
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
        }
    }
}
