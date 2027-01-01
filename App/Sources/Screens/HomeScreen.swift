import LoopwayCore
import SwiftUI

struct HomeScreen: View {
    var shared: Namespace.ID
    var openServers: () -> Void
    var openFiles: () -> Void
    var openDNS: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.insets) private var insets

    var body: some View {
        GeometryReader { area in
            // Scrolls only when very large text needs it.
            ScrollView {
                VStack(spacing: 0) {
                    ProfilePill(id: "home").padding(.top, 12)
                    Spacer(minLength: 20)
                    Text(headline)
                        .font(.headline1)
                        .foregroundStyle(ink)
                        .contentTransition(.opacity)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("headline")
                    Spacer(minLength: 28)
                    ConnectButton()
                        .frame(width: size(area.size), height: size(area.size))
                    Spacer(minLength: 28)
                    place
                    below
                    Spacer(minLength: 24)
                    LoopbackSwitch()
                }
                .padding(.horizontal, 24)
                .padding(.top, insets.top)
                .padding(.bottom, insets.bottom + 88)
                .frame(maxWidth: .infinity, minHeight: area.size.height)
                .animation(Motion.spatial, value: model.dnsFails)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// Smaller while there is something to read below it.
    private func size(_ area: CGSize) -> Double { min(area.width * 0.66, area.height * (model.dnsFails ? 0.24 : 0.34), 300) }

    @ViewBuilder private var below: some View {
        if model.dnsFails {
            DNSProblem().frame(maxWidth: 420).padding(.top, 8)
        } else if showsPlace {
            PlaceLine(ink: model.phase == .connected ? .onSecondaryContainer : .onSurfaceVariant).padding(.top, 2)
        }
    }

    /// Where the phone is only matters while Loopway may choose the city.
    private var showsPlace: Bool {
        guard model.settings.mode.hasVPN, model.canConnect else { return false }
        return switch model.choice {
        case .smart, .country: true
        case .city, .server: false
        }
    }

    private var ink: Color { model.phase == .connected ? palette[.onSecondaryContainer] : palette[.onSurface] }
    private var quiet: Color { model.phase == .connected ? palette[.onSecondaryContainer] : palette[.onSurfaceVariant] }

    private var headline: String {
        switch model.phase {
        case .off: t("home.off")
        // Nothing is tried until someone types them again.
        case .connecting where model.isRefused: t("home.refused")
        case .connecting: t("home.connecting")
        case .waiting: t("home.waiting")
        case .connected: t("home.connected")
        }
    }

    @ViewBuilder private var place: some View {
        if model.settings.mode.hasVPN {
            Button {
                if model.isRefused { model.askAgain() } else if model.canConnect { openServers() } else { openFiles() }
            } label: {
                VStack(spacing: 6) {
                    Text(Sentences.place(model))
                        .font(.title1)
                        .foregroundStyle(ink)
                        .contentTransition(.opacity)
                        .matchedGeometryEffect(id: "choice", in: shared)
                    if let line = Sentences.reason(model) {
                        Text(line)
                            .font(.label1)
                            .foregroundStyle(quiet)
                            .contentTransition(.numericText())
                            .transition(.opacity)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(minHeight: 64)
            }
            .buttonStyle(Soft())
            .accessibilityHint(t(model.isRefused ? "home.refused.hint" : model.canConnect ? "home.place.hint" : "home.files.hint"))
            .accessibilityIdentifier("place")
        } else if model.settings.mode.way == .dns {
            Button(action: openDNS) {
                VStack(spacing: 6) {
                    Text(t("home.dns", Sentences.dns(model))).font(.title1).foregroundStyle(ink).contentTransition(.opacity)
                    if model.phase == .waiting { Text(t("home.waiting.text")).font(.label1).foregroundStyle(quiet).transition(.opacity) }
                    // Whoever sees "Connected" may take it for a VPN otherwise.
                    Text(t("home.dns.text")).font(.label1).foregroundStyle(quiet).lineSpacing(2)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(minHeight: 64)
            }
            .buttonStyle(Soft())
            .accessibilityHint(t("home.dns.hint"))
            .accessibilityIdentifier("dns")
        } else {
            VStack(spacing: 6) {
                Text(t("home.loopback")).font(.title1).foregroundStyle(ink)
                Text(t("home.loopback.text")).font(.label1).foregroundStyle(quiet)
            }
            .multilineTextAlignment(.center)
            .frame(minHeight: 64)
        }
    }
}

/// The large one in the middle. A soft square when off, a scalloped round that slowly turns
/// while connecting, and the same shape filled and at rest when connected.
struct ConnectButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        Button { model.toggle() } label: { Color.clear }
            .buttonStyle(Shape(phase: model.phase, since: model.status?.since))
            // iOS may have started it without the app. Turning it off always works.
            .disabled(!model.canConnect && model.phase == .off)
            .sensoryFeedback(trigger: model.phase) { _, new in
                switch new {
                case .connected: .success
                case .connecting: .impact(weight: .medium)
                case .off: .impact(weight: .light)
                case .waiting: nil
                }
            }
            .accessibilityLabel(model.phase == .off ? t("home.connect") : t("home.disconnect"))
            .accessibilityValue(model.phase == .connected ? t("home.connected") : "")
            .accessibilityIdentifier("connect")
    }

    private struct Shape: ButtonStyle {
        var phase: AppModel.Phase
        var since: Date?

        func makeBody(configuration: Configuration) -> some View {
            Face(phase: phase, since: since, isPressed: configuration.isPressed)
        }
    }

    private struct Face: View {
        var phase: AppModel.Phase
        var since: Date?
        var isPressed: Bool
        @Environment(\.palette) private var palette
        /// Where the turning began, and where it stopped. In turns.
        @State private var began: Date?
        @State private var rest = 0.0

        private static let scallops = 9
        /// Turns in a second.
        private static let speed = 0.07

        private var isTurning: Bool { phase == .connecting || phase == .waiting }

        var body: some View {
            TimelineView(.animation(paused: began == nil)) { time in
                shape(turn: rest + (began.map { max(0, time.date.timeIntervalSince($0)) } ?? 0) * Self.speed)
            }
            .overlay { content }
            .scaleEffect(isPressed && !Motion.isReduced ? 0.93 : phase == .connected ? 1.04 : 1)
            .contentShape(Circle())
            .animation(Motion.fast, value: isPressed)
            .animation(Motion.slow, value: phase)
            .onChange(of: isTurning, initial: true) { _, turns in turns ? begin() : settle() }
        }

        private func shape(turn: Double) -> some View {
            MorphShape(square: phase == .off ? 1 : 0, wave: wave, scallops: Self.scallops, turn: turn).fill(paper)
        }

        private var wave: Double {
            let calm = phase == .off ? 0.0 : phase == .connected ? 0.035 : 0.06
            // A squeeze also flattens or deepens the edge.
            return isPressed ? calm + 0.02 : calm
        }

        private func begin() {
            guard began == nil, !Motion.isReduced else { return }
            began = .now
        }

        /// Rolls on to the next place where the shape looks as if it had never turned.
        private func settle() {
            guard let start = began else { return }
            let step = 1 / Double(Self.scallops)
            rest = (rest + max(0, Date.now.timeIntervalSince(start)) * Self.speed).truncatingRemainder(dividingBy: step)
            began = nil
            withAnimation(Motion.slow, completionCriteria: .logicallyComplete) { rest = step } completion: {
                if began == nil { rest = 0 }
            }
        }

        private var content: some View {
            VStack(spacing: 14) {
                Mark(isMoving: isTurning)
                    .frame(width: 92, height: 64)
                if phase == .connected, let since {
                    Clock(since: since).transition(.opacity.combined(with: .scale(0.8)))
                }
            }
            .foregroundStyle(ink)
        }

        private var paper: Color {
            switch phase {
            case .off: palette[.secondaryContainer]
            case .connecting, .waiting: palette[.primaryContainer]
            case .connected: palette[.primary]
            }
        }

        private var ink: Color {
            switch phase {
            case .off: palette[.onSecondaryContainer]
            case .connecting, .waiting: palette[.onPrimaryContainer]
            case .connected: palette[.onPrimary]
            }
        }
    }

    /// The loop. While connecting, a light part runs along it.
    private struct Mark: View {
        var isMoving: Bool

        var body: some View {
            let line = StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round)
            ZStack {
                LoopMark().stroke(style: line).opacity(isMoving && !Motion.isReduced ? 0.28 : 1)
                if isMoving, !Motion.isReduced {
                    TimelineView(.animation) { time in
                        let beat = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                        let front = beat * 1.35
                        LoopMark().trim(from: max(0, front - 0.35), to: min(1, front)).stroke(style: line)
                    }
                    .transition(.opacity)
                }
            }
            .animation(Motion.color, value: isMoving)
            .accessibilityHidden(true)
        }
    }

    /// How long it has been connected. The digits roll.
    private struct Clock: View {
        var since: Date

        var body: some View {
            TimelineView(.periodic(from: since, by: 1)) { time in
                let seconds = max(0, Int(time.date.timeIntervalSince(since)))
                let words = seconds >= 3600
                    ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
                    : String(format: "%d:%02d", seconds / 60, seconds % 60)
                Text(words)
                    .font(.title1)
                    .monospacedDigit()
                    // Never "1:12:…", not even while the button gets smaller.
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.numericText(value: Double(seconds)))
                    .animation(Motion.isReduced ? nil : Motion.spatial, value: seconds)
                    // There is only so much room in the button.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct LoopbackSwitch: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        // Keeps its room, so that nothing else moves when the mode changes.
        let isUseful = model.settings.mode.way != .loopback
        Group {
            Toggle(isOn: Binding { model.settings.mode.hasLoopback } set: { isOn in model.change { $0.mode = Mode($0.mode.way, hasLoopback: isOn) } }) {
                Text(t("home.switch")).font(.title2)
            }
            .toggleStyle(MaterialSwitch())
            .foregroundStyle(palette[.onSurface])
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(palette[.surfaceContainer], in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .frame(maxWidth: 420)
            .accessibilityIdentifier("loopback")
        }
        .opacity(isUseful ? 1 : 0)
        .disabled(!isUseful)
        .accessibilityHidden(!isUseful)
    }
}

/// Lines about the connection. Every number in them was measured.
@MainActor
enum Sentences {
    /// Where it is connected, or what is chosen.
    static func place(_ model: AppModel) -> String {
        // The VPN mode was chosen, but there is no file yet.
        guard model.canConnect else { return t("files.none") }
        if model.phase != .off, let id = model.status?.server { return model.server(id).map(Names.place) ?? id }
        return choice(model.choice, model)
    }

    static func choice(_ choice: Choice, _ model: AppModel) -> String {
        switch choice {
        case .smart: t("choice.smart")
        case .country("ca"): t("choice.canada")
        case .country("us"): t("choice.usa")
        case .country(let code): t("choice.country", Names.country(code))
        case .city(let code): Names.city(code)
        case .server(let id): server(id, model)
        }
    }

    static func server(_ id: String, _ model: AppModel) -> String { model.server(id).map(Names.server) ?? id }

    static func reason(_ model: AppModel) -> String? {
        guard model.canConnect else { return t("home.files") }
        if model.isRefused { return t("home.refused.text") }
        guard model.phase != .off, let status = model.status, let server = status.server, let reason = status.reason else {
            return model.phase == .off ? t("home.tap") : model.phase == .waiting ? t("home.waiting.text") : t("home.measuring")
        }
        // The newest number, if there is one.
        let now = status.latency.map { t("ms", Selection.shown($0)) }
        switch reason {
        case .quickest(let milliseconds, let count):
            let number = now ?? t("ms", milliseconds)
            return count > 1 ? t("reason.quickest", number, count) : number
        case .chosenCity, .chosenServer: return [now, t("reason.chosen")].compactMap(\.self).joined(separator: ", ")
        case .nearest: return t("reason.nearest")
        // Of a server without a place nobody knows how near it is.
        case .untested: return t("reason.unmeasured")
        case .instead(let old): return [now, old == server ? nil : t("reason.instead", self.server(old, model))].compactMap(\.self).joined(separator: ", ")
        }
    }
}
