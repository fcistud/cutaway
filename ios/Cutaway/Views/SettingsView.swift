import SwiftUI
import StoreKit

struct SettingsView: View {
    @EnvironmentObject var store: RoomStore
    @Environment(\.dismiss) var dismiss
    @Environment(\.requestReview) var requestReview
    @AppStorage("units") var unitsRaw = UnitSystem.localDefault.rawValue
    @AppStorage("watermark") var watermark = true
    @AppStorage("squareCorners") var squareCorners = true
    @AppStorage("lead") var leadRaw = ""
    @State var confirmWipe = false

    var body: some View {
        Form {
            Section {
                Picker("Units", selection: $unitsRaw) {
                    ForEach(UnitSystem.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Toggle("Add \"Made with Cutaway\" to pictures and videos", isOn: $watermark)
                Picker("Home starts with", selection: Binding(get: { Lead.current(leadRaw).rawValue }, set: { leadRaw = $0 })) {
                    ForEach(Lead.allCases) { Text($0.title).tag($0.rawValue) }
                }
            } footer: { Text("Turning the credit off is free, like everything else. Leaving it on, a one-second card at the end of videos, helps other people find the app.") }

            Section {
                Toggle("Square up corners when tracing", isOn: $squareCorners)
            } footer: { Text("When you trace a room by hand, corners within a few degrees of a right angle are made exactly square. Bays and slanted walls keep their angle.") }

            Section {
                ShareLink(item: AppConfig.appStoreID.isEmpty ? AppConfig.websiteLink(from: "friend") : AppConfig.appStoreURL(campaign: "friend"),
                          message: Text("Cutaway puts anything in your room: a T. rex, your cat four metres tall, the bed you're thinking of buying. Free, no ads.")) {
                    Label("Tell a friend about Cutaway", systemImage: "heart")
                }
                Button { requestReview() } label: { Label("Rate Cutaway", systemImage: "star") }
            } header: { Text("Help Cutaway grow") }

            Section {
                Label("Your rooms, photos and videos stay on this iPhone", systemImage: "iphone")
                Label("No account, no ads, no tracking", systemImage: "hand.raised")
                Link(destination: AppConfig.privacyURL) { Label("Privacy policy", systemImage: "lock") }
                Link(destination: AppConfig.supportURL) { Label("Help and contact", systemImage: "questionmark.circle") }
            } header: { Text("Privacy") }

            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                Link(destination: AppConfig.inspirationURL) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Inspired by blender-anything")
                        Text("An open-source tool (MIT licence) that rebuilds real places in Blender and labels what it measured and what it guessed.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("3D models by Quaternius")
                    Text("Furniture, animals, dinosaurs, sea life, robots and astronauts, given to the public domain (CC0). The example clip is blender-anything's made-up night room.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sounds")
                    Text("Animal recordings by people who gave them to the public domain (CC0), and effects by Kenney. The dinosaurs are slowed-down lions, elephants and cows. The tunes were made for Cutaway.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                NavigationLink("Open-source licences") { NoticesView() }
                Text("Not affiliated with Apple, Quaternius or the Blender Foundation. Blender is a trademark of the Blender Foundation.")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: { Text("About") }

            Section {
                Button("Delete everything I've made", role: .destructive) { confirmWipe = true }
            }
        }
        .onDesk()
        .navigationTitle("Settings")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .confirmationDialog("Delete every room, video and cutout?", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { store.deleteEverything(); Products.shared.deleteEverything(); Cutouts.shared.deleteEverything() }
        } message: { Text("They're only stored on this iPhone, so they can't be brought back.") }
    }
}

/// Opens when someone taps a shared room link with Cutaway installed.
struct ImportView: View {
    @EnvironmentObject var store: RoomStore
    @Environment(\.dismiss) var dismiss
    @AppStorage("units") var unitsRaw = UnitSystem.localDefault.rawValue
    var room: Room
    var onSaved: (Room) -> Void

    var body: some View {
        let units = UnitSystem(rawValue: unitsRaw) ?? .metric
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Someone shared a room with you.").font(.subheadline).foregroundStyle(.secondary)
                Room3DView(room: room)
                    .frame(height: 260)
                    .overlay(Rectangle().strokeBorder(Theme.pen, lineWidth: 1.5))
                TitleBlock(cells: [("Room", room.name), ("Floor area", Fmt.area(room.floorArea, units)), ("Ceiling", Fmt.length(room.height, units))])
                Spacer()
                Button("Save to my rooms") {
                    store.save(room)
                    dismiss()
                    onSaved(room)
                }
                .buttonStyle(TapeButtonStyle())
                Button("Not now") { dismiss() }.frame(maxWidth: .infinity)
            }
            .padding()
            .navigationTitle(room.name)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// The licences of everything Cutaway is built with (THIRD_PARTY_NOTICES.md, copied into the app).
struct NoticesView: View {
    private var text: String {
        guard let url = Bundle.main.url(forResource: "Notices", withExtension: "md"),
              let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return s.replacingOccurrences(of: "```", with: "")
    }

    var body: some View {
        ScrollView {
            Text(text)
                .font(.footnote)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
        .navigationTitle("Open-source licences")
        .navigationBarTitleDisplayMode(.inline)
    }
}
