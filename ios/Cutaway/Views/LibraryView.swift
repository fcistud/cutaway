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
        if !search.trimmingCharacters(in: .whitespaces).isEmpty { return [Shelf(name: "", items: Library.search(search))] }
        if category.isEmpty { return categories.map { Shelf(name: $0.name, items: Library.items(in: $0.id)) }.filter { !$0.items.isEmpty } }
        return [Shelf(name: "", items: Library.items(in: category))]
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("All", on: category.isEmpty && search.isEmpty) { category = ""; search = "" }
                    ForEach(categories) { c in
                        chip(c.name, on: category == c.id && search.isEmpty) { category = c.id; search = "" }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            Rectangle().fill(Theme.rule).frame(height: 1)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(sections) { section in
                        if !section.name.isEmpty {
                            PartHeading(section.name).padding(.horizontal, 16).padding(.top, 16)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 3), spacing: 4) {
                            ForEach(section.items) { lib in
                                StickerTile(name: lib.name, model: lib.id) { onPick(lib) }.accessibilityIdentifier("library.\(lib.id)")
                            }
                        }
                        .padding(.horizontal, 10).padding(.top, 4)
                    }
                }
                .padding(.bottom, 16)
                if sections.allSatisfy({ $0.items.isEmpty }) {
                    Text("Nothing called that. Try sofa, dog or shark.").font(.footnote).foregroundStyle(.secondary).padding()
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
            Text(name).font(Theme.heading(17, relativeTo: .subheadline))
                .padding(.horizontal, 12).frame(minHeight: 38)
                .background(on ? Theme.tape : Theme.paper)
                .foregroundStyle(on ? Theme.ink : Theme.pen)
                .overlay(Rectangle().strokeBorder(Theme.pen.opacity(on ? 1 : 0.4), lineWidth: 1.2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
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
