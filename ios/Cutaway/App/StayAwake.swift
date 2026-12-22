import SwiftUI
import UIKit

/// Keeps the screen on while something needs it. People watch a dinosaur, film it or walk round a room for a good
/// while without touching the screen, and a phone that locks after 30 seconds would end it.
@MainActor
enum StayAwake {
    private static var reasons: Set<String> = []

    static func set(_ on: Bool, for why: String) {
        if on { reasons.insert(why) } else { reasons.remove(why) }
        if UIApplication.shared.isIdleTimerDisabled == reasons.isEmpty { UIApplication.shared.isIdleTimerDisabled = !reasons.isEmpty }
    }
}

extension View {
    /// The screen stays on for as long as this is showing.
    func staysAwake(for why: String) -> some View {
        onAppear { StayAwake.set(true, for: why) }.onDisappear { StayAwake.set(false, for: why) }
    }
}
