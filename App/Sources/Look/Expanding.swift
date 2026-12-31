import SwiftUI

/// Material's container transform: a card grows into its page, and shrinks back into the
/// card. One number drives all of it, so a finger can take over at any moment.
@MainActor @Observable
final class Stage {
    /// What is open or still on its way.
    private(set) var open: String?
    private(set) var start = CGRect.zero
    /// 0 is the card, 1 is the page.
    private(set) var progress = 0.0
    private var isClosing = false
    private var closing = 0
    /// Where the cards are now. Not watched, or every scroll would redraw everything.
    @ObservationIgnored fileprivate var frames: [String: CGRect] = [:]

    func show(_ id: String) {
        if let frame = frames[id] { start = frame }
        isClosing = false
        // Still on its way back: turn around from where it is.
        if open == id { return grow() }
        // A page has to be on the screen as the card before it can grow. Told to grow while it
        // is being made, it has nothing to grow from: the card is gone, nothing moves, and then
        // the page is suddenly there. So `ExpandedPage` calls `grow` once it is there.
        (open, progress) = (id, 0)
    }

    fileprivate func grow() {
        guard !isClosing, progress < 1 else { return }
        withAnimation(Motion.slow) { progress = 1 }
    }

    /// Without a movement, for the start of the app.
    func set(_ id: String?) {
        (open, progress, isClosing) = (id, id == nil ? 0 : 1, false)
        if let id, let frame = frames[id] { start = frame }
    }

    func close() {
        guard let id = open else { return }
        if let frame = frames[id] { start = frame }
        isClosing = true
        closing += 1
        let mine = closing
        withAnimation(Motion.slow, completionCriteria: .logicallyComplete) { progress = 0 } completion: { self.finish(mine) }
        // The screen below stays out of reach until the page is gone, so that must not depend
        // on an animation alone.
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            finish(mine)
        }
    }

    /// Someone may have opened it again meanwhile.
    private func finish(_ number: Int) {
        guard isClosing, number == closing else { return }
        (open, isClosing) = (nil, false)
    }

    fileprivate func pull(_ distance: Double) { progress = max(0.55, 1 - max(0, distance) / 700) }

    fileprivate func letGo(_ distance: Double, speed: Double) {
        if distance > 120 || speed > 900 { close() } else { withAnimation(Motion.spatial) { progress = 1 } }
    }
}

extension View {
    /// A card that can grow into a page.
    func grows(_ id: String, on stage: Stage) -> some View {
        opacity(stage.open == id ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("stage")) } action: { stage.frames[id] = $0 }
    }
}

extension EnvironmentValues {
    /// The clock and the home bar. The screens fill all of the phone and keep clear of them
    /// by themselves, so that things can grow without a jump at the edges.
    @Entry var insets = EdgeInsets()
}

/// The page over everything else. The header looks like the card it came from and stays
/// where it is while the rest appears below it.
struct ExpandedPage<Header: View, Content: View>: View {
    var stage: Stage
    var tone = Tone.surfaceContainer
    /// Counts up when there is something new at the top to look at.
    var news = 0
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content
    @Environment(\.palette) private var palette
    @Environment(\.insets) private var insets
    @AccessibilityFocusState private var isFocused: Bool

    /// For pictures of what is further down: `-end YES`.
    private static var startsAt: UnitPoint? {
        #if targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "end") { return .bottom }
        #endif
        return nil
    }

    var body: some View {
        GeometryReader { area in
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    header.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                    Button { stage.close() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(palette[.onSecondaryContainer])
                            .frame(width: 44, height: 44)
                            .background(palette[.secondaryContainer], in: Circle())
                    }
                    .buttonStyle(Soft(scale: 0.88))
                    .opacity(stage.progress)
                    .accessibilityLabel(t("close"))
                    .accessibilityIdentifier("close")
                    .padding(.trailing, 16)
                }
                .padding(.top, insets.top * max(0, stage.progress))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { stage.pull($0.translation.height) }
                        .onEnded { stage.letGo($0.translation.height, speed: $0.velocity.height) }
                )
                .accessibilityFocused($isFocused)
                ScrollViewReader { reader in
                    ScrollView {
                        content
                            .padding(.horizontal, 16)
                            .padding(.bottom, insets.bottom + 24)
                            .id("top")
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .defaultScrollAnchor(Self.startsAt)
                    .onChange(of: news) { withAnimation(Motion.spatial) { reader.scrollTo("top", anchor: .top) } }
                }
                // As wide as in the end from the start. Breaking all lines anew in every
                // picture would make the movement stutter.
                .frame(width: area.size.width)
                .opacity(stage.progress)
            }
            .modifier(
                Growing(
                    progress: stage.progress, start: stage.start, full: area.size, paper: palette[tone], page: palette[.surface]))
        }
        .onAppear {
            stage.grow()
            isFocused = true
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { stage.close() }
    }
}

private struct Growing: ViewModifier, Animatable {
    var progress: Double
    var start: CGRect
    var full: CGSize
    var paper: Color
    var page: Color

    // SwiftUI may work this out away from the main thread.
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        // With Reduce Motion it fades in where it belongs.
        let part = Motion.isReduced ? 1 : progress
        let mix = { (a: Double, b: Double) in a + (b - a) * part }
        content
            .frame(width: max(1, mix(start.width, full.width)), height: max(1, mix(start.height, full.height)), alignment: .topLeading)
            .background {
                page
                paper.opacity(max(0, 1 - part))
            }
            .clipShape(RoundedRectangle(cornerRadius: max(0, mix(24, 0)), style: .continuous))
            .offset(x: mix(start.minX, 0), y: mix(start.minY, 0))
            .opacity(Motion.isReduced ? progress : 1)
    }
}
