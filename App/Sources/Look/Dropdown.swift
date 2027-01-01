import SwiftUI

/// The list that grows out of a pill and shrinks back into it. One number drives all of it, as on `Stage`.
@MainActor @Observable
final class Dropdown {
    /// The pill it came from, or nothing if it is closed.
    private(set) var source: String?
    private(set) var start = CGRect.zero
    /// 0 is the pill, 1 is the list.
    private(set) var progress = 0.0
    private var isClosing = false
    private var closing = 0
    @ObservationIgnored private var frames: [String: CGRect] = [:]

    var isOpen: Bool { source != nil }
    /// Already on its way back.
    var isLeaving: Bool { isClosing }

    func open(_ id: String) {
        guard let frame = frames[id] else { return }
        isClosing = false
        if source == id { return grow() }
        (source, start, progress) = (id, frame, 0)
    }

    /// Called by the list once it is on the screen: before that it has nothing to grow from.
    func grow() {
        guard isOpen, !isClosing else { return }
        withAnimation(Motion.spatial) { progress = 1 }
    }

    func close() {
        guard isOpen, !isClosing else { return }
        isClosing = true
        closing += 1
        let mine = closing
        withAnimation(Motion.spatial, completionCriteria: .logicallyComplete) { progress = 0 } completion: { self.finish(mine) }
        // What is below stays out of reach until then, so that must not depend on an animation alone.
        Task {
            try? await Task.sleep(for: .seconds(0.7))
            finish(mine)
        }
    }

    /// Another name makes the pill wider while its list is open, and the list goes back to where it is now.
    fileprivate func moved(_ id: String, to frame: CGRect) {
        frames[id] = frame
        if source == id { start = frame }
    }

    /// Without a movement, because something else comes over it.
    func end() { (source, isClosing, progress) = (nil, false, 0) }

    private func finish(_ number: Int) {
        guard isClosing, number == closing else { return }
        end()
    }
}

extension View {
    /// The pill. Its place is taken by the list as long as that is open. With Reduce Motion the list fades
    /// in over it, and without the pill below there would be a hole at first.
    func opens(_ id: String, _ dropdown: Dropdown) -> some View {
        opacity(dropdown.source == id && !Motion.isReduced ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("stage")) } action: { dropdown.moved(id, to: $0) }
    }
}

/// The list itself, over everything else. `header` lies exactly where the pill was and doesn't move.
struct DropdownLayer<Header: View, Content: View>: View {
    var dropdown: Dropdown
    /// The row that is in sight from the start, also in a long list.
    var shown: String
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content
    @Environment(\.palette) private var palette
    @Environment(\.insets) private var insets

    var body: some View {
        GeometryReader { area in
            let start = dropdown.start
            let width = min(area.size.width - 32, 420)
            let left = min(max(start.midX - width / 2, 16), area.size.width - 16 - width)
            let bottom = area.size.height - insets.bottom - 16
            // A pill far down would leave no room, so the list moves up a little.
            let top = max(insets.top + 8, min(start.minY, bottom - 360))
            // With Reduce Motion it fades in where it belongs.
            let part = Motion.isReduced ? 1 : dropdown.progress
            let shape = Grown(progress: part, start: CGRect(x: start.minX - left, y: 0, width: start.width, height: start.height))
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.32 * min(1, max(0, dropdown.progress)))
                    .contentShape(Rectangle())
                    .onTapGesture { dropdown.close() }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    header
                        // A little more than it needs, or rounding could cut the name.
                        .frame(width: start.width + 1, height: start.height)
                        .offset(x: start.minX - left - 0.5)
                    ScrollViewReader { reader in
                        AtMost(height: bottom - top - start.height) { ScrollView { content }.scrollBounceBehavior(.basedOnSize) }
                            .onAppear { reader.scrollTo(shown) }
                    }
                    .modifier(Arriving(progress: part))
                }
                .frame(width: width, alignment: .leading)
                .clipShape(shape)
                // Behind what is cut, because the shadow lies outside of the paper.
                .background { shape.fill(palette[.surfaceContainer]).shadow(color: .black.opacity(0.22 * min(1, max(0, dropdown.progress))), radius: 24, y: 10) }
                .offset(x: left, y: start.minY + (top - start.minY) * part)
                .opacity(Motion.isReduced ? dropdown.progress : 1)
            }
        }
        .onAppear { dropdown.grow() }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { dropdown.close() }
    }
}

/// The rows come a little later than the paper below them, and are gone before. Only what is animated
/// itself sees the numbers in between.
private struct Arriving: ViewModifier, Animatable {
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View { content.opacity(min(1, max(0, progress * 1.6 - 0.6))) }
}

/// From the pill to all of the list. A spring may take it a little further.
private struct Grown: Shape {
    var progress: Double
    var start: CGRect

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        let mix = { (a: Double, b: Double) in a + (b - a) * progress }
        let box = CGRect(
            x: mix(start.minX, rect.minX), y: rect.minY, width: max(1, mix(start.width, rect.width)), height: max(1, mix(start.height, rect.height)))
        return RoundedRectangle(cornerRadius: max(0, mix(start.height / 2, 28)), style: .continuous).path(in: box)
    }
}

/// As high as what is in it, but not higher than that. Then it scrolls.
private struct AtMost: Layout {
    var height: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, max(1, height)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
