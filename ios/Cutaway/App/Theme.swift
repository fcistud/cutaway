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
    static let uiStage = UIColor(red: 0.953, green: 0.961, blue: 0.957, alpha: 1)

    static func color(for e: Evidence) -> Color {
        switch e {
        case .measured: return Color(red: 0.18, green: 0.49, blue: 0.31)
        case .estimated: return Color(red: 0.56, green: 0.39, blue: 0.0)
        case .guessed: return Color(red: 0.42, green: 0.44, blue: 0.47)
        }
    }

    /// Condensed numerals, like a tape measure. Falls back to the system font if the bundled one is missing.
    static func numbers(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("BarlowCondensed-Bold", size: size, relativeTo: style)
    }
    static func heading(_ size: CGFloat, relativeTo style: Font.TextStyle = .title2) -> Font {
        .custom("BarlowCondensed-SemiBold", size: size, relativeTo: style)
    }
}

/// The big yellow button: tape fill, graphite text and outline.
struct TapeButtonStyle: ButtonStyle {
    var prominent = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 16)
            .background(prominent ? (configuration.isPressed ? Theme.tapeDeep : Theme.tape) : Color(.secondarySystemBackground))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.ink, lineWidth: prominent ? 2 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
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
                        .overlay(alignment: .trailing) { if c < rows[r].count - 1 { Rectangle().fill(Color.secondary.opacity(0.35)).frame(width: 1) } }
                    }
                }
                .overlay(alignment: .bottom) { if r < rows.count - 1 { Rectangle().fill(Color.secondary.opacity(0.35)).frame(height: 1) } }
            }
        }
        .background(Color(.systemBackground))
        .overlay(Rectangle().stroke(Color.primary, lineWidth: 1.5))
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
