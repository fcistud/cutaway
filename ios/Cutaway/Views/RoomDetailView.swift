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
            Picker("View", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal).padding(.vertical, 8)

            ZStack {
                switch tab {
                case .model:
                    Room3DView(room: room)
                        .ignoresSafeArea(edges: .horizontal)
                        .overlay(alignment: .bottom) {
                            Text("Drag to turn it. Pinch to zoom.").font(.footnote).foregroundStyle(.secondary).padding(8)
                        }
                case .plan:
                    FloorPlanView(room: room, units: units, selected: $selected) { commit($0, from: room) }
                        .environment(\.colorScheme, .light)
                case .numbers:
                    MeasurementsView(room: room, units: units)
                }
                if let working = working {
                    VStack(spacing: 10) {
                        ProgressView(value: progress > 0 ? progress : nil) { Text(working) }
                    }
                    .padding(20).frame(maxWidth: 280)
                    .background(.regularMaterial).clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
            .frame(maxHeight: .infinity)

            actionBar(room)
        }
        .navigationTitle(room.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Only in the Simulator, for App Store pictures: see ScreenshotMode.
            if let t = ScreenshotMode.roomTab {
                ScreenshotMode.roomTab = nil
                tab = t
                if t == .plan { selected = room.plannedItems.first?.id }
            }
            if ScreenshotMode.openFit {
                ScreenshotMode.openFit = false
                fitting = true
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !history.isEmpty {
                    Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                        .accessibilityLabel("Undo")
                }
                Menu {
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
            FitSheet(units: units, others: store.rooms.filter { $0.id != roomID }) { item in
                var r = room
                var it = item
                let spot = FitCheck.bestSpot(for: it, in: r)
                it.centre = spot.centre
                it.angle = spot.angle
                r.items.append(it)
                commit(r, from: room)
                selected = it.id
                tab = .plan
            }
        }
        .sheet(isPresented: $editingRoom) {
            RoomEditor(room: room, units: units) { commit($0, from: room) }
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

    private func actionBar(_ room: Room) -> some View {
        HStack(spacing: 10) {
            Button { fitting = true } label: { Label("Will it fit?", systemImage: "sofa") }
                .buttonStyle(TapeButtonStyle())

            Menu {
                Section("Anyone can open these") {
                    Button { shareLink(room) } label: { Label("Send a 3D link", systemImage: "link") }
                    Button { shareCard(room) } label: { Label("Share a picture", systemImage: "photo") }
                    Button { shareVideo(room) } label: { Label("Share a spinning video", systemImage: "film") }
                    Button { shareFile(.usdz, room) } label: { Label("Send in AR (iPhone and iPad)", systemImage: "arkit") }
                }
            } label: {
                Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.bordered).tint(.primary)

            Menu {
                ForEach(Exporters.Format.allCases) { f in
                    Button { shareFile(f, room) } label: { Label(f.title, systemImage: f.symbol) }
                }
            } label: {
                Label("Export", systemImage: "arrow.down.doc").frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.bordered).tint(.primary)
        }
        .labelStyle(.titleAndIcon)
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal).padding(.vertical, 10)
        .background(.bar)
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
