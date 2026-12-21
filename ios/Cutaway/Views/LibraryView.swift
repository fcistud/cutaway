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

    private var shown: [LibraryItem] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty { return Library.items.filter { $0.name.lowercased().contains(q) || $0.category.contains(q) } }
        return Library.items(in: category.isEmpty ? (categories.first?.id ?? "") : category)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(categories) { c in
                        let on = (category.isEmpty ? categories.first?.id : category) == c.id && search.isEmpty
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
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(shown) { lib in
                        Button { onPick(lib) } label: { LibraryTile(item: lib) }
                            .buttonStyle(SheetPressStyle())
                            .accessibilityIdentifier("library.\(lib.id)")
                    }
                }
                .padding(16)
                if shown.isEmpty {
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
