import SwiftUI
import StoreKit
import UIKit

struct RoomDetailView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case model = "3D", plan = "Plan", numbers = "Numbers"
        var id: String { rawValue }
    }

    @EnvironmentObject var store: RoomStore
    @Environment(\.dismiss) var dismiss
    @Environment(\.requestReview) var requestReview
    @AppStorage("units") var unitsRaw = UnitSystem.localDefault.rawValue
    @AppStorage("watermark") var watermark = true
    @AppStorage("goodMoments") var goodMoments = 0
    @AppStorage("lastReviewAsk") var lastReviewAsk = 0.0
    let roomID: UUID

    @State var tab: Tab = .model
    @State var selected: UUID?
    @State var share: SharePayload?
    @State var fitting = false
    @State var renaming = false
    @State var newName = ""
    @State var confirmDelete = false
    @State var working: String?
    @State var progress = 0.0
    @State var problem: String?
    @State var editingRoom = false
    @State var tapeChecking = false
    @State var comparing = false
    @State var overlaying = false
    @State var adding = false
    @State var editingItem: Item?
    /// Standard sizes being compared for the selected item (their labels).
    @State var compare: [String] = []
    /// Earlier versions of this room, newest last, for Undo.
    @State var history: [Room] = []

    private var units: UnitSystem { UnitSystem(rawValue: unitsRaw) ?? .metric }

    var body: some View {
        if let room = store.room(roomID) {
            content(room)
        } else {
            ContentUnavailableView("This room was deleted", systemImage: "trash")
        }
    }

    @ViewBuilder
    private func content(_ room: Room) -> some View {
        VStack(spacing: 0) {
            RoomTitleBlock(room: room, units: units, tab: $tab)
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)

            ZStack {
                switch tab {
                case .model:
                    Room3DView(room: room, selected: $selected, onChange: { commit($0, from: room) })
                        .overlay(alignment: .bottom) {
                            if let id = selected, let it = room.items.first(where: { $0.id == id }) {
                                ItemPanel(room: room, item: it, units: units, compare: $compare, onChange: { commit($0, from: room) },
                                          onEdit: { editingItem = it }, onClose: { selected = nil; compare = [] })
                                    .padding(10)
                            } else {
                                Text("Drag to turn it. Tap something to select it.").font(.footnote).foregroundStyle(.secondary).padding(10)
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            Button { adding = true } label: {
                                Label("Add", systemImage: "plus")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.pen)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(Theme.paper).sheetBorder()
                            }
                            .padding(10)
                            .accessibilityIdentifier("room.add")
                        }
                case .plan:
                    FloorPlanView(room: room, units: units, selected: $selected, compare: $compare) { commit($0, from: room) }
                case .numbers:
                    MeasurementsView(room: room, units: units, onTapeCheck: { tapeChecking = true }, onCompare: compareAction)
                }
                if let working = working {
                    ProgressView(value: progress > 0 ? progress : nil) { Text(working).font(.subheadline.weight(.semibold)) }
                        .tint(Theme.pen)
                        .padding(18).frame(maxWidth: 260)
                        .sheetBorder()
                }
            }
            .frame(maxHeight: .infinity)
            .overlay(alignment: .top) { Rectangle().fill(Theme.pen).frame(height: 1.5) }

            actionBar(room)
        }
        .background(Theme.desk)
        .navigationTitle(room.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Only in the Simulator, for App Store pictures: see ScreenshotMode.
            if let t = ScreenshotMode.roomTab {
                ScreenshotMode.roomTab = nil
                tab = t
                if t == .plan { selected = room.plannedItems.first?.id }
                if let c = ScreenshotMode.compareLabels { compare = c; ScreenshotMode.compareLabels = nil }
            }
            if ScreenshotMode.openFit {
                ScreenshotMode.openFit = false
                // after the push has finished, or the sheet may not show
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { fitting = true }
            }
            if let sheet = ScreenshotMode.openSheet {
                ScreenshotMode.openSheet = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    switch sheet {
                    case "tape": tapeChecking = true
                    case "compare": comparing = true
                    case "overlay": overlaying = true
                    case "library": adding = true
                    default: break
                    }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !history.isEmpty {
                    Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                        .accessibilityLabel("Undo")
                }
                Menu {
                    Section("Check the measurements") {
                        Button { tapeChecking = true } label: { Label("Check with a tape measure", systemImage: "ruler") }
                        Button { overlaying = true } label: { Label("Check against a floor plan picture", systemImage: "square.on.square.dashed") }
                        if !otherRooms.isEmpty {
                            Button { comparing = true } label: { Label("Compare with another measurement", systemImage: "arrow.left.arrow.right") }
                        }
                    }
                    Button { newName = room.name; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                    Button { editingRoom = true } label: { Label("Edit ceiling, doors and windows", systemImage: "slider.horizontal.3") }
                    Button { UIPasteboard.general.string = Exporters.summary(room, units: units) } label: {
                        Label("Copy measurements", systemImage: "doc.on.doc")
                    }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete room", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("More")
            }
        }
        .sheet(item: $share) { payload in
            ActivityView(items: payload.items) { goodMoment() }.ignoresSafeArea()
        }
        .sheet(isPresented: $fitting) {
            fitSheet(room)
        }
        .sheet(isPresented: $adding) {
            LibrarySheet { lib in place(Item.from(lib), in: room, compare: []) }
                .tint(Theme.accent)
        }
        .sheet(item: $editingItem) { it in
            ItemEditor(item: it, units: units,
                       onSave: { edited in
                           var r = room
                           if let i = r.items.firstIndex(where: { $0.id == edited.id }) { r.items[i] = edited; commit(r, from: room) }
                       },
                       onDelete: {
                           var r = room
                           r.items.removeAll { $0.id == it.id }
                           selected = nil
                           commit(r, from: room)
                       })
        }
        .sheet(isPresented: $editingRoom) {
            RoomEditor(room: room, units: units) { commit($0, from: room) }
                .tint(Theme.accent)
        }
        .sheet(isPresented: $tapeChecking) {
            TapeCheckView(room: room, units: units) { commit($0, from: room) }
                .tint(Theme.accent)
        }
        .sheet(isPresented: $comparing) {
            CompareView(room: room, others: otherRooms, units: units)
                .tint(Theme.accent)
        }
        .fullScreenCover(isPresented: $overlaying) {
            PlanOverlayView(room: room, units: units)
                .tint(Theme.accent)
        }
        .alert("Rename room", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") {
                var r = room
                let t = newName.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { r.name = t; commit(r, from: room) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(room.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete room", role: .destructive) { store.delete(room); dismiss() }
        } message: { Text("It's only stored on this iPhone, so it can't be brought back.") }
        .alert("Couldn't make that file", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
    }

    private var otherRooms: [Room] { store.rooms.filter { $0.id != roomID } }

    /// "Compare" in the Numbers tab, when there's another room to compare with.
    private var compareAction: (() -> Void)? {
        guard !otherRooms.isEmpty else { return nil }
        return { comparing = true }
    }

    /// Pick something to try; it lands where it fits best, selected, on the plan.
    private func fitSheet(_ room: Room) -> some View {
        FitSheet(units: units, others: store.rooms.filter { $0.id != roomID }) { item, cmp in
            place(item, in: room, compare: cmp)
            tab = .plan
        }
        .tint(Theme.accent)
    }

    /// Puts something new where it fits best (back to a wall, if it's that kind of thing) and selects it.
    private func place(_ item: Item, in room: Room, compare cmp: [String]) {
        var r = room
        var it = item
        if it.bottom == 0, let lib = it.libraryModel, lib.hangs == true { it.bottom = max(0, room.height - it.height) }
        let spot = HowItFits.bestSpot(for: it, in: r)
        it.centre = spot.centre
        it.angle = spot.angle
        r.items.append(it)
        commit(r, from: room)
        selected = it.id
        compare = cmp
    }

    private func actionBar(_ room: Room) -> some View {
        HStack(spacing: 10) {
            Button { fitting = true } label: { Text("Will it fit?") }
                .buttonStyle(TapeButtonStyle())
                .accessibilityIdentifier("room.fit")

            Menu {
                Section("Anyone can open these") {
                    Button { shareLink(room) } label: { Label("Send a 3D link", systemImage: "link") }
                    Button { shareCard(room) } label: { Label("Share a picture", systemImage: "photo") }
                    Button { shareVideo(room) } label: { Label("Share a spinning video", systemImage: "film") }
                    Button { shareFile(.usdz, room) } label: { Label("Send in AR (iPhone and iPad)", systemImage: "arkit") }
                }
                Menu {
                    ForEach(Exporters.Format.allCases) { f in
                        Button { shareFile(f, room) } label: { Label(f.title, systemImage: f.symbol) }
                    }
                } label: { Label("Save as a file", systemImage: "doc") }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 18, weight: .semibold))
                    Text("Share").font(Theme.heading(22, relativeTo: .headline))
                }
                .foregroundStyle(Theme.pen)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Theme.paper)
                .overlay(Rectangle().strokeBorder(Theme.pen, lineWidth: 1.5))
            }
            .tint(Theme.pen)
            .accessibilityIdentifier("room.share")
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .background(Theme.desk)
        .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }

    // MARK: changes and undo

    private func commit(_ new: Room, from old: Room) {
        guard new != old else { return }
        history.append(old)
        if history.count > 50 { history.removeFirst() }
        store.save(new)
    }

    private func undo() {
        guard let previous = history.popLast() else { return }
        store.save(previous)
        if let id = selected, !previous.items.contains(where: { $0.id == id }) { selected = nil }
    }

    // MARK: sharing

    private func shareLink(_ room: Room) {
        guard let url = ShareCodec.link(for: room) else { problem = "This room is too big for a link."; return }
        share = SharePayload(items: [ShareText(text: "\(room.name), in 3D. Made with Cutaway.", url: url), url])
    }

    @MainActor
    private func shareCard(_ room: Room) {
        working = "Drawing your picture"
        progress = 0
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)          // let the progress card appear first
            let image = ShareMedia.card(room, units: units, watermark: watermark)
            working = nil
            var items: [Any] = []
            if let image = image { items.append(image) }
            if let url = ShareCodec.link(for: room) { items.append(url) }
            if items.isEmpty { problem = "The picture couldn't be drawn." } else { share = SharePayload(items: items) }
        }
    }

    private func shareVideo(_ room: Room) {
        working = "Making your video"
        progress = 0
        let u = units, w = watermark
        Task.detached(priority: .userInitiated) {
            do {
                let url = try ShareMedia.turntable(room, units: u, watermark: w) { p in
                    Task { @MainActor in progress = p }
                }
                await MainActor.run { working = nil; share = SharePayload(items: [url]) }
            } catch {
                await MainActor.run { working = nil; problem = error.localizedDescription }
            }
        }
    }

    @MainActor
    private func shareFile(_ format: Exporters.Format, _ room: Room) {
        working = "Making the file"
        progress = 0
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            do {
                let urls = try Exporters.export(format, room: room, units: units)
                working = nil
                share = SharePayload(items: urls)
            } catch {
                working = nil
                problem = error.localizedDescription
            }
        }
    }

    /// Ask for a rating after a few good moments, at most every four months (Apple also limits it).
    private func goodMoment() {
        goodMoments += 1
        let now = Date().timeIntervalSince1970
        if goodMoments >= AppConfig.reviewAfterActions && now - lastReviewAsk > 120 * 86400 {
            lastReviewAsk = now
            requestReview()
        }
    }
}

/// Text plus link for Messages and Mail; apps that only take a URL get the link item instead.
final class ShareText: NSObject, UIActivityItemSource {
    let text: String
    let url: URL
    init(text: String, url: URL) { self.text = text; self.url = url }
    func activityViewControllerPlaceholderItem(_ c: UIActivityViewController) -> Any { text }
    func activityViewController(_ c: UIActivityViewController, itemForActivityType t: UIActivity.ActivityType?) -> Any? {
        t == .copyToPasteboard ? nil : text
    }
}

/// The top of a room: its main numbers in a title block, whose bottom row picks the view, like the index of a
/// drawing set.
struct RoomTitleBlock: View {
    var room: Room
    var units: UnitSystem
    @Binding var tab: RoomDetailView.Tab

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                stat("Floor", Fmt.area(room.floorArea, units), first: true)
                stat("Ceiling", Fmt.length(room.height, units))
                stat("Around the walls", Fmt.length(room.perimeter, units))
            }
            .accessibilityElement(children: .combine)
            Rectangle().fill(Theme.pen).frame(height: 1.5)
            HStack(spacing: 0) {
                ForEach(RoomDetailView.Tab.allCases) { t in
                    Button { tab = t } label: {
                        Text(t.rawValue)
                            .font(Theme.heading(19, relativeTo: .headline))
                            .foregroundStyle(tab == t ? Theme.ink : Theme.pen)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(tab == t ? Theme.tape : Color.clear)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SheetPressStyle())
                    .overlay(alignment: .leading) { if t != .model { Rectangle().fill(Theme.pen).frame(width: 1.5) } }
                    .accessibilityAddTraits(tab == t ? .isSelected : [])
                    .accessibilityIdentifier("room.tab.\(t.rawValue)")
                }
            }
        }
        .foregroundStyle(Theme.pen)
        .sheetBorder()
    }

    private func stat(_ name: String, _ value: String, first: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(Theme.numbers(23, relativeTo: .title3)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .overlay(alignment: .leading) { if !first { Rectangle().fill(Theme.rule).frame(width: 1) } }
    }
}
