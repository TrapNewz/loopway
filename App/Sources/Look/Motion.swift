import SwiftUI
import UIKit

/// Everything that moves uses these. Material 3 Expressive has two kinds of springs:
/// "spatial" ones move and reshape things and may bounce, "color" never does. All of them
/// can be interrupted and go on with the speed things have.
@MainActor
enum Motion {
    /// Small things under a finger: switches, chips, buttons.
    static var fast: Animation { spatial(damping: 0.6, stiffness: 800) }
    /// Things that move across a part of the screen.
    static var spatial: Animation { spatial(damping: 0.8, stiffness: 380) }
    /// Things that fill the screen, and the connect button.
    static var slow: Animation { spatial(damping: 0.8, stiffness: 200) }
    /// Colours and fading.
    static var color: Animation { .spring(Spring(mass: 1, stiffness: 160, damping: 2 * 160.0.squareRoot())) }

    /// With Reduce Motion things fade instead of moving.
    static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }

    private static func spatial(damping: Double, stiffness: Double) -> Animation {
        if isReduced { return .easeInOut(duration: 0.2) }
        return .spring(Spring(mass: 1, stiffness: stiffness, damping: 2 * damping * stiffness.squareRoot()))
    }
}

extension View {
    /// Lists come in one after the other. Only the first few wait, so that nobody has to.
    func enters(_ place: Int) -> some View { modifier(Entering(place: place)) }
}

private struct Entering: ViewModifier {
    var place: Int
    @State private var isHere = false

    func body(content: Content) -> some View {
        content
            .opacity(isHere ? 1 : 0)
            .offset(y: isHere || Motion.isReduced ? 0 : 24)
            .onAppear {
                withAnimation(Motion.spatial.delay(Double(min(place, 8)) * 0.035)) { isHere = true }
            }
    }
}
