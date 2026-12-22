import SwiftUI
import UIKit

/// Measuring-tape yellow, graphite ink and drawing-sheet white, as on the website.
enum Theme {
    static let tape = Color(red: 1.0, green: 0.78, blue: 0.172)
    static let tapeDeep = Color(red: 0.94, green: 0.706, blue: 0.0)
    static let ink = Color(red: 0.137, green: 0.149, blue: 0.169)
    static let sheet = Color(red: 0.98, green: 0.984, blue: 0.98)
    static let grid = Color(red: 0.882, green: 0.902, blue: 0.894)

    static let uiTape = UIColor(red: 1.0, green: 0.78, blue: 0.172, alpha: 1)
    static let uiInk = UIColor(red: 0.137, green: 0.149, blue: 0.169, alpha: 1)

    // Colours that follow dark mode. In the dark, drawings turn into light lines on graphite paper.
    private static func adaptive(_ light: UIColor, _ dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> UIColor {
        UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }
    /// Lines, borders and text on paper: graphite by day, pale grey at night.
    static let uiPen = adaptive(uiInk, rgb(226, 230, 228))
    /// Drawing paper.
    static let uiPaper = adaptive(rgb(255, 255, 255), rgb(33, 36, 40))
    /// The surface the sheets lie on.
    static let uiDesk = adaptive(rgb(236, 239, 237), rgb(18, 20, 23))
    /// Behind the 3D model. Pictures and videos for sharing always use the light one.
    static let uiStage = adaptive(rgb(243, 245, 244), rgb(26, 29, 33))
    static let uiStageLight = rgb(243, 245, 244)
    /// The 1 m grid inside a floor.
    static let uiGrid = adaptive(rgb(225, 230, 228), rgb(48, 53, 58))
    /// Furniture that was scanned, on a plan.
    static let uiFurniture = adaptive(rgb(241, 242, 241), rgb(52, 57, 62))
    /// The band across the top of the home screen: tape yellow by day, graphite at night with yellow markings.
    static let uiBand = adaptive(uiTape, rgb(35, 38, 43))
    static let uiBandInk = adaptive(uiInk, uiTape)
    /// Hairlines between rows of a title block.
    static let uiRule = adaptive(rgb(35, 38, 43, 0.22), rgb(226, 230, 228, 0.2))

    /// Buttons and links: graphite by day, tape yellow at night (as AccentColor in the asset catalog).
    static let uiAccent = adaptive(uiInk, uiTape)
    static let accent = Color(uiAccent)
    static let pen = Color(uiPen)
    static let paper = Color(uiPaper)
    static let desk = Color(uiDesk)
    static let stage = Color(uiStage)
    static let rule = Color(uiRule)
    static let band = Color(uiBand)
    static let bandInk = Color(uiBandInk)

    private static let measuredColour = Color(adaptive(rgb(46, 125, 79), rgb(112, 204, 142)))
    private static let estimatedColour = Color(adaptive(rgb(143, 99, 0), rgb(232, 184, 72)))
    private static let guessedColour = Color(adaptive(rgb(107, 112, 120), rgb(162, 168, 174)))

    static func color(for e: Evidence) -> Color {
        switch e {
        case .measured: return measuredColour
        case .estimated: return estimatedColour
        case .guessed: return guessedColour
        }
    }

    /// Navigation titles in the same condensed face as the numbers, so every screen reads as one drawing set.
    /// Only the fonts change: bar backgrounds stay the system's own (Liquid Glass on iOS 26).
    static func styleNavigationBars() {
        UIWindow.appearance().tintColor = uiAccent             // share sheets, alerts and menus too
        let title = UIFont(name: "BarlowCondensed-SemiBold", size: 22) ?? .systemFont(ofSize: 17, weight: .semibold)
        let large = UIFont(name: "BarlowCondensed-Bold", size: 38) ?? .systemFont(ofSize: 34, weight: .bold)
        let bar = UINavigationBar.appearance()
        bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: title)]
        bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large)]
    }

    /// Condensed numerals, like a tape measure. Falls back to the system font if the bundled one is missing.
    static func numbers(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("BarlowCondensed-Bold", size: size, relativeTo: style)
    }
    static func heading(_ size: CGFloat, relativeTo style: Font.TextStyle = .title2) -> Font {
        .custom("BarlowCondensed-SemiBold", size: size, relativeTo: style)
    }
}

/// The big yellow button: a length of tape with a graphite outline. Not prominent: paper with a pen outline.
struct TapeButtonStyle: ButtonStyle {
    var prominent = true
    var height: CGFloat = 52
    @Environment(\.isEnabled) var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.heading(22, relativeTo: .headline))
            .labelStyle(TapeLabelStyle())
            .lineLimit(1).minimumScaleFactor(0.75)
            .foregroundStyle(prominent ? Theme.ink : Theme.pen)
            .frame(maxWidth: .infinity, minHeight: height)
            .padding(.horizontal, 14)
            .background(prominent ? (configuration.isPressed ? Theme.tapeDeep : Theme.tape) : (configuration.isPressed ? Theme.desk : Theme.paper))
            .overlay(Rectangle().strokeBorder(prominent ? Theme.ink : Theme.pen, lineWidth: prominent ? 2 : 1.5))
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// A symbol and words that sit level with each other in the condensed lettering.
private struct TapeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 9) {
            configuration.icon.font(.system(size: 18, weight: .semibold))
            configuration.title
        }
    }
}

/// The other way on, under a big button: just words, but as easy to hit.
struct PlainWordsStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.pen)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The small buttons on a sheet: square, outlined, in the same lettering.
struct SheetButtonStyle: ButtonStyle {
    var on = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.heading(18, relativeTo: .subheadline))
            .imageScale(.medium)
            .lineLimit(1)
            .foregroundStyle(on ? Theme.ink : Theme.pen)
            .padding(.horizontal, 12).frame(minWidth: 44, minHeight: 40)
            .background(on ? Theme.tape : (configuration.isPressed ? Theme.desk : Theme.paper))
            .overlay(Rectangle().strokeBorder(on ? Theme.ink : Theme.pen, lineWidth: 1.5))
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.45)
    }
}

extension View {
    /// Lists and forms lie on the same grey as every other screen, not the system's own.
    func onDesk() -> some View { scrollContentBackground(.hidden).background(Theme.desk) }

    /// For screens where sizes are typed: number pads have no key that puts them away, so there's one above them.
    func doneOverKeyboard() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    .font(.headline)
                    .accessibilityIdentifier("keyboard.done")
            }
        }
    }
}

/// Tapping a drawing: it dims a little, like pressing on paper.
struct SheetPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// A drawing sheet: paper with a pen border and square corners.
struct SheetBorder: ViewModifier {
    var width: CGFloat = 1.5
    func body(content: Content) -> some View {
        content
            .background(Theme.paper)
            .overlay(Rectangle().strokeBorder(Theme.pen, lineWidth: width))
    }
}

extension View {
    func sheetBorder(_ width: CGFloat = 1.5) -> some View { modifier(SheetBorder(width: width)) }
}

/// A small dot and word saying how a size is known.
struct EvidenceChip: View {
    var evidence: Evidence
    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .strokeBorder(Theme.color(for: evidence), lineWidth: evidence == .guessed ? 1.5 : 0)
                .background(Circle().fill(evidence == .guessed ? Color.clear : Theme.color(for: evidence)))
                .frame(width: 8, height: 8)
            Text(evidence.word)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.color(for: evidence))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(evidence.word + ". " + evidence.explanation)
    }
}

/// The ruled stats panel from an architect's drawing.
struct TitleBlock: View {
    var cells: [(String, String)]
    var columns = 3

    var body: some View {
        let rows = stride(from: 0, to: cells.count, by: columns).map { Array(cells[$0..<min($0 + columns, cells.count)]) }
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(rows[r].indices, id: \.self) { c in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(rows[r][c].0).font(.caption).foregroundStyle(.secondary)
                            Text(rows[r][c].1).font(Theme.numbers(22)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .overlay(alignment: .trailing) { if c < rows[r].count - 1 { Rectangle().fill(Theme.rule).frame(width: 1) } }
                    }
                }
                .overlay(alignment: .bottom) { if r < rows.count - 1 { Rectangle().fill(Theme.rule).frame(height: 1) } }
            }
        }
        .foregroundStyle(Theme.pen)
        .sheetBorder()
        .accessibilityElement(children: .combine)
    }
}

/// UIKit share sheet, for files made on demand.
struct ActivityView: UIViewControllerRepresentable {
    var items: [Any]
    var completion: (@MainActor () -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        let done = completion
        vc.completionWithItemsHandler = { _, completed, _, _ in
            if completed { Task { @MainActor in done?() } }
        }
        return vc
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct SharePayload: Identifiable {
    let id = UUID()
    var items: [Any]
}
