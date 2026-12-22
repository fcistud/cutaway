import SwiftUI

/// Shown once: what the app does, playing, and the two reasons people come. No tour, no account, no permissions yet.
struct OnboardingView: View {
    enum Choice { case play, fit, look }
    var onChoose: (Choice) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HeroVideoView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(edges: .top)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 0) {
                        TapeLabel(text: "This isn't really", size: 40)
                        TapeLabel(text: "in the room.", size: 40).offset(x: 16, y: -4)
                    }
                    .padding(.leading, -6).padding(.bottom, 22)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
            Rectangle().fill(Theme.pen).frame(height: 2)
            VStack(spacing: 12) {
                Text("What would you like to do first?").font(Theme.numbers(27, relativeTo: .title2)).foregroundStyle(Theme.pen)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { onChoose(.play) } label: { Text("Put something in my room") }
                    .buttonStyle(TapeButtonStyle(height: 58)).accessibilityIdentifier("onboarding.play")
                Button { onChoose(.fit) } label: { Text("See if something fits") }
                    .buttonStyle(TapeButtonStyle(prominent: false, height: 58)).accessibilityIdentifier("onboarding.fit")
                Button("Just look around") { onChoose(.look) }
                    .font(.headline).foregroundStyle(Theme.pen).frame(maxWidth: .infinity, minHeight: 44).accessibilityIdentifier("onboarding.look")
                Text("Free, with no ads and no account. What your camera sees stays on this iPhone.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)
            .background(Theme.paper)
        }
        .background(Theme.paper)
    }
}
