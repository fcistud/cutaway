import SwiftUI

/// The 3D library as a grid of little pictures, by category: furniture for rooms, creatures for videos.
struct LibraryView: View {
    var title = "Add something"
    /// Creatures first, for videos; furniture first, for rooms.
    var funFirst = false
    var onPick: (LibraryItem) -> Void
    @State var category: String = ""
    @State var search = ""

    private var categories: [LibraryCategory] {
        let all = Library.categories
        guard funFirst else { return all }
        return Library.funFirst.compactMap { id in all.first { $0.id == id } } + all.filter { !Library.funFirst.contains($0.id) }
    }

    struct Shelf: Identifiable {
        var name: String
        var items: [LibraryItem]
        var id: String { name }
    }

    /// What's shown: everything by category, one category, or what matches the search.
    private var sections: [Shelf] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            let found = Library.items.filter { lib in
                lib.name.lowercased().contains(q) || lib.category.contains(q)
                    || (Library.categories.first { $0.id == lib.category }?.name.lowercased().contains(q) ?? false)
            }
            return [Shelf(name: "", items: found)]
        }
        if category.isEmpty { return categories.map { Shelf(name: $0.name, items: Library.items(in: $0.id)) }.filter { !$0.items.isEmpty } }
        return [Shelf(name: "", items: Library.items(in: category))]
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("All", on: category.isEmpty && search.isEmpty) { category = ""; search = "" }
                    ForEach(categories) { c in
                        let on = category == c.id && search.isEmpty
                        Button { category = c.id; search = "" } label: {
                            Text(c.name).font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(on ? Theme.tape : Theme.paper)
                                .foregroundStyle(on ? Theme.ink : Theme.pen)
                                .overlay(Rectangle().strokeBorder(Theme.pen.opacity(on ? 1 : 0.4), lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            Rectangle().fill(Theme.rule).frame(height: 1)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(sections) { section in
                        if !section.name.isEmpty {
                            Text(section.name).font(Theme.heading(20, relativeTo: .headline)).foregroundStyle(Theme.pen)
                                .padding(.horizontal, 16).padding(.top, 14)
                                .accessibilityAddTraits(.isHeader)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                            ForEach(section.items) { lib in
                                Button { onPick(lib) } label: { LibraryTile(item: lib) }
                                    .buttonStyle(SheetPressStyle())
                                    .accessibilityIdentifier("library.\(lib.id)")
                            }
                        }
                        .padding(.horizontal, 16).padding(.top, 8)
                    }
                }
                .padding(.bottom, 16)
                if sections.allSatisfy({ $0.items.isEmpty }) {
                    Text("Nothing called that. Try sofa, lamp or dog.").font(.footnote).foregroundStyle(.secondary).padding()
                }
                Text("Free models by Quaternius, given to the public domain (CC0).")
                    .font(.caption).foregroundStyle(.secondary).padding(.bottom, 20)
            }
        }
        .background(Theme.desk)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Sofa, lamp, dinosaur…")
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func chip(_ name: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(on ? Theme.tape : Theme.paper)
                .foregroundStyle(on ? Theme.ink : Theme.pen)
                .overlay(Rectangle().strokeBorder(Theme.pen.opacity(on ? 1 : 0.4), lineWidth: 1.2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One model: its picture and name, and its size if it's furniture.
struct LibraryTile: View {
    var item: LibraryItem
    @State var image: UIImage?

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                if let image = image {
                    Image(uiImage: image).resizable().scaledToFit().padding(6)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(height: 84)
            .frame(maxWidth: .infinity)
            Text(item.name).font(.caption.weight(.semibold)).foregroundStyle(Theme.pen)
                .lineLimit(2).multilineTextAlignment(.center).frame(height: 30, alignment: .top)
        }
        .padding(.vertical, 6)
        .background(Theme.paper)
        .sheetBorder(1)
        .onAppear { ModelCache.shared.thumbnail(item) { image = $0 } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
    }
}

/// The library in its own sheet, with a Cancel button: for adding to a room or a video.
struct LibrarySheet: View {
    var funFirst = false
    var onPick: (LibraryItem) -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            LibraryView(funFirst: funFirst) { lib in onPick(lib); dismiss() }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
