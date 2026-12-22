import SwiftUI

/// The first screen: what you can do here, shown rather than told, and one tap from doing it.
struct HomeView: View {
    @EnvironmentObject var store: RoomStore
    @ObservedObject private var cutouts = Cutouts.shared
    @AppStorage("lead") private var leadRaw = ""
    @AppStorage("units") private var unitsRaw = UnitSystem.localDefault.rawValue
    var openCamera: (CameraStart) -> Void
    var openRoom: (UUID) -> Void
    var scan: (ScanMode?) -> Void
    var cutOut: () -> Void
    var show: (AppTab) -> Void
    var settings: () -> Void

    private var lead: Lead { Lead.current(leadRaw) }
    private var units: UnitSystem { UnitSystem(rawValue: unitsRaw) ?? .metric }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if lead == .video {
                    hero
                    ideas.padding(.top, 26)
                    pet.padding(.top, 26)
                    fit.padding(.top, 26)
                    recent.padding(.top, 26)
                } else {
                    fit.padding(.top, 18)
                    recent.padding(.top, 26)
                    hero
                    ideas.padding(.top, 26)
                    pet.padding(.top, 26)
                }
                Text("Free, with no ads and nothing to buy. Your rooms, photos and videos stay on this iPhone.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.top, 28).padding(.bottom, 24)
            }
        }
        .background(Theme.desk)
        .safeAreaInset(edge: .top, spacing: 0) { TapeHeader(onSettings: settings) }
        .accessibilityIdentifier("home")
    }

    // MARK: parts

    /// The example clip with a T. rex walking through it, drawn live.
    private var hero: some View {
        Button { openCamera(.open) } label: {
            VStack(spacing: 0) {
                HeroVideoView()
                    .frame(height: UIScreen.main.bounds.height > 800 ? 346 : 290)
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 0) {
                            TapeLabel(text: "Put a T. rex in your room.", size: 30)
                            TapeLabel(text: "Or anything else.", size: 30).offset(x: 12, y: -3)
                        }
                        .padding(.leading, -4).padding(.top, 14)
                    }
                Rectangle().fill(Theme.ink).frame(height: 2)
                HStack(spacing: 9) {
                    Image(systemName: "camera.fill").font(.system(size: 18, weight: .semibold))
                    Text("Open the camera").font(Theme.heading(23, relativeTo: .headline))
                }
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Theme.tape)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SheetPressStyle())
        .sheetBorder(2)
        .padding(.horizontal, 16).padding(.top, 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Open the camera and put something in your room")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home.camera")
    }

    private var ideas: some View {
        VStack(alignment: .leading, spacing: 10) {
            PartHeading("One tap, and it happens").padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(StageSetup.all) { s in
                        Button { openCamera(.scene(s.id)) } label: { SetupCard(setup: s) }
                            .buttonStyle(SheetPressStyle())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(s.title + ". " + s.line)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("home.scene.\(s.id)")
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var pet: some View {
        Button(action: cutOut) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your cat, four metres tall").font(Theme.numbers(29, relativeTo: .title2)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Cut anyone out of a photo. Make them cardboard, or a balloon.").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                    Label("Choose a photo", systemImage: "scissors").font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink).padding(.top, 6)
                }
                .multilineTextAlignment(.leading)
                .padding(.leading, 16).padding(.vertical, 18)
                Spacer(minLength: 0)
                StickerView(model: cutouts.all.first?.model ?? "shiba")
                    .frame(width: 176, height: 176)
                    .rotationEffect(.degrees(5))
                    .offset(x: 14, y: 12)
            }
            .frame(maxWidth: .infinity, minHeight: 168)
            .background(Theme.tape)
            .clipped()
            .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 2))
        }
        .buttonStyle(SheetPressStyle())
        .padding(.horizontal, 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cut someone out of a photo and make them any size")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home.cutout")
    }

    private var fit: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { openCamera(.fit(nil)) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    BedSizes(units: units).frame(height: 190).frame(maxWidth: .infinity).background(Theme.stage)
                    Rectangle().fill(Theme.pen).frame(height: 1.5)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Will it fit?").font(Theme.numbers(29, relativeTo: .title2)).foregroundStyle(Theme.pen)
                        Text("Tape real sizes out on your floor: every bed, sofa, desk and TV, before you buy one.").font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                }
            }
            .buttonStyle(SheetPressStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Will it fit? Tape real sizes out on your floor")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("home.fit")
            Rectangle().fill(Theme.rule).frame(height: 1)
            Button { store.rooms.contains { $0.source != .sample } ? show(.rooms) : scan(nil) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "ruler").font(.system(size: 19, weight: .medium)).frame(width: 28)
                    Text("Measure a whole room").font(.body.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .foregroundStyle(Theme.pen)
                .padding(.horizontal, 14).frame(minHeight: 52).contentShape(Rectangle())
            }
            .buttonStyle(SheetPressStyle())
            .accessibilityIdentifier("home.measure")
        }
        .sheetBorder(2)
        .padding(.horizontal, 16)
    }

    /// The last things you made, if there are any.
    @ViewBuilder private var recent: some View {
        if !store.shots.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    PartHeading("Your videos")
                    Spacer()
                    Button("All of them") { show(.videos) }.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.pen).frame(minHeight: 44)
                }
                .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(store.shots.prefix(6)) { s in
                            Button { show(.videos) } label: { ShotThumb(shot: s).frame(width: 104, height: 185).clipped().overlay(Rectangle().strokeBorder(Theme.pen, lineWidth: 1.5)) }
                                .buttonStyle(SheetPressStyle())
                                .accessibilityLabel(s.name)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }
}

/// A scene, as its stickers and what happens.
struct SetupCard: View {
    var setup: StageSetup

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StickerPile(models: setup.cover)
                .padding(8)
                .frame(width: 184, height: 132)
                .background(Theme.stage)
            Rectangle().fill(Theme.pen).frame(height: 1.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(setup.title).font(Theme.heading(20, relativeTo: .headline)).foregroundStyle(Theme.pen).lineLimit(1).minimumScaleFactor(0.8)
                Text(setup.line).font(.footnote).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(width: 184, alignment: .leading)
        }
        .sheetBorder()
    }
}

/// Four beds taped out from the same corner: the question everyone has in an empty bedroom.
private struct BedSizes: View {
    var units: UnitSystem

    var body: some View {
        Canvas { c, size in
            let all = Sizes.category("beds")?.options(for: SizeRegion.local) ?? []
            let names = SizeRegion.local == .us ? ["Twin", "Full", "Queen", "King"] : ["Single", "Double", "King", "Super king"]
            var beds = names.compactMap { n in all.first { $0.name == n } }
            if beds.count < 3 { beds = Array(all.prefix(4)) }
            guard let big = beds.max(by: { $0.w < $1.w }) else { return }
            // lying on its side, so the widths climb up the picture and each has a line to write on
            let words: CGFloat = 118
            let k = min((size.width - words - 44) / big.d, (size.height - 34) / big.w)
            let x0 = (size.width - big.d * k - words) / 2, y1 = (size.height + big.w * k) / 2
            for (i, b) in beds.enumerated().reversed() {
                let r = CGRect(x: x0, y: y1 - b.w * k, width: b.d * k, height: b.w * k), last = i == beds.count - 1
                if last { c.fill(Path(r), with: .color(Theme.tape.opacity(0.22))) }
                c.stroke(Path(r.insetBy(dx: 2, dy: 2)), with: .color(Theme.tapeDeep), lineWidth: last ? 5 : 3)
            }
            // each size's name and width, level with its edge, spaced so that none touch
            var free = CGFloat.greatestFiniteMagnitude
            for b in beds {
                let edge = y1 - b.w * k + 2, y = min(edge, free - 20), x = x0 + big.d * k + 14
                free = y
                c.stroke(Path { p in p.move(to: CGPoint(x: x0 + b.d * k + 1, y: edge)); p.addLine(to: CGPoint(x: x - 5, y: edge)); p.addLine(to: CGPoint(x: x + 1, y: y)) },
                         with: .color(Theme.pen.opacity(0.5)), lineWidth: 1)
                let wide = units == .imperial ? "\(Int((b.w / 0.0254).rounded()))″" : "\(Int((b.w * 100).rounded())) cm"
                c.draw(Text(wide).font(Theme.numbers(17)).foregroundColor(Theme.pen) + Text("  " + b.name).font(Theme.heading(15)).foregroundColor(Theme.pen),
                       at: CGPoint(x: x + 4, y: y), anchor: .leading)
            }
        }
        .accessibilityHidden(true)
    }
}
