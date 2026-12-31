import LoopwayCore
import SwiftUI

/// Three short steps: import, allow the VPN, connect.
struct WelcomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.insets) private var insets
    @State private var isShowingHow = false

    private enum Step: Int, CaseIterable { case bring, allow, connect }

    private var step: Step { !model.canConnect ? .bring : !model.isInstalled ? .allow : .connect }

    var body: some View {
        GeometryReader { area in
            let isSmall = isTight(area.size)
            ScrollView {
                VStack(spacing: 0) {
                    NameMark().padding(.top, 20)
                    Spacer(minLength: isSmall ? 16 : 24)
                    picture(area.size)
                    Spacer(minLength: isSmall ? 18 : 28)
                    VStack(spacing: 14) {
                        Text(t("welcome.\(name).title")).font(.headline1).accessibilityAddTraits(.isHeader)
                            .accessibilityLabel("\(t("welcome.step", step.rawValue + 1)). \(t("welcome.\(name).title"))")
                        Text(text).foregroundStyle(palette[.onSurfaceVariant]).lineSpacing(4)
                    }
                    .multilineTextAlignment(.center)
                    .id(step)
                    .transition(Motion.isReduced ? .opacity : .asymmetric(insertion: .offset(x: 60).combined(with: .opacity), removal: .offset(x: -60).combined(with: .opacity)))
                    if step == .bring, let result = model.result {
                        ResultCard(report: Report(result, model)).id(model.told).padding(.top, 20).transition(.opacity)
                    }
                    Spacer(minLength: isSmall ? 18 : 28)
                    buttons
                    steps.padding(.top, 8)
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, 28)
                .padding(.top, insets.top)
                .padding(.bottom, insets.bottom + 16)
                .frame(maxWidth: .infinity, minHeight: area.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .animation(Motion.slow, value: step)
        .onChange(of: model.phase) { _, phase in
            guard phase == .connected else { return }
            Task {
                // Long enough to see that it worked.
                try? await Task.sleep(for: .seconds(1.4))
                withAnimation(Motion.slow) { model.hasStarted = true }
            }
        }
        // A file shared from another app comes while this is open. What came of it is said below it.
        .onChange(of: model.told) { isShowingHow = false }
        .onChange(of: model.trouble) { isShowingHow = false }
        .sheet(isPresented: $isShowingHow) {
            Themed(look: model.look) {
                ScrollView {
                    VStack(spacing: 12) {
                        Text(t("how.title"))
                            .font(.title1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .accessibilityAddTraits(.isHeader)
                        // What comes of it is said on the first step, so that has to be in sight.
                        ImportKinds { isShowingHow = false }
                        Note(t("files.key"))
                        Button(t("close")) { isShowingHow = false }.buttonStyle(MaterialButton(kind: .text, isWide: true)).accessibilityIdentifier("closeHow")
                    }
                    .padding(20)
                    .padding(.top, 12)
                }
                .background { palette[.surface].ignoresSafeArea() }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private var text: String {
        guard step == .connect else { return t("welcome.\(name).text") }
        switch model.settings.mode.way {
        case .vpn: break
        case .dns: return t("welcome.connect.dns", Sentences.dns(model))
        case .loopback: return t("welcome.connect.loopback")
        }
        // Said before iOS asks, so that the question doesn't come out of nowhere.
        let asks = model.usesLocation && model.whereabouts == .unasked && !model.isAllowedOnce
        return t("welcome.connect.text") + (asks ? " " + t("welcome.connect.location") : "")
    }

    private var name: String {
        switch step {
        case .bring: "bring"
        case .allow: "allow"
        case .connect: "connect"
        }
    }

    /// The first step has four buttons. On a small iPhone the last ones would be out of sight, and
    /// nothing would say that there are more.
    private func isTight(_ area: CGSize) -> Bool { step == .bring && area.height - insets.top - insets.bottom < 700 }

    /// One shape through all steps. It ends as the connect button.
    @ViewBuilder private func picture(_ area: CGSize) -> some View {
        let size = isTight(area) ? 96 : min(area.width * 0.52, area.height * 0.28, 240)
        if step == .connect {
            ConnectButton().frame(width: size, height: size).transition(.opacity)
        } else {
            MorphShape(square: 0, wave: step == .bring ? 0.06 : 0.03, turn: step == .bring ? 0 : 0.5 / 9)
                .fill(palette[step == .bring ? .primaryContainer : .tertiaryContainer])
                .frame(width: size, height: size)
                .overlay {
                    Image(systemName: step == .bring ? "tray.and.arrow.down.fill" : "checkmark.shield.fill")
                        .font(.system(size: size * 0.3, weight: .semibold))
                        .foregroundStyle(palette[step == .bring ? .onPrimaryContainer : .onTertiaryContainer])
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 10) {
            switch step {
            case .bring:
                ImportButton(words: t("import.choose"))
                Button(t("welcome.how")) { isShowingHow = true }.buttonStyle(MaterialButton(kind: .tonal, isWide: true)).accessibilityIdentifier("how")
                Button(t("welcome.dns")) { goWithout(.dns) }
                    .buttonStyle(MaterialButton(kind: .text, isWide: true)).accessibilityIdentifier("justDNS")
                Button(t("welcome.loopback")) { goWithout(.loopback) }
                    .buttonStyle(MaterialButton(kind: .text, isWide: true)).accessibilityIdentifier("justLoopback")
            case .allow:
                Button(t("welcome.allow.button")) { Task { await model.allow() } }.buttonStyle(MaterialButton(isWide: true)).accessibilityIdentifier("allow")
                // Whoever took the other way by mistake can still turn around.
                if model.imported == nil {
                    Button(t("welcome.back")) { model.change { $0.mode = .vpnAndLoopback } }.buttonStyle(MaterialButton(kind: .text, isWide: true)).accessibilityIdentifier("back")
                }
            case .connect:
                Button(t("welcome.later")) { withAnimation(Motion.slow) { model.hasStarted = true } }.buttonStyle(MaterialButton(kind: .text, isWide: true)).accessibilityIdentifier("later")
            }
        }
        .frame(minHeight: 188, alignment: .bottom)
    }

    /// Without a VPN no file is needed.
    private func goWithout(_ way: Mode.Way) {
        model.result = nil
        model.change { $0.mode = Mode(way, hasLoopback: true) }
    }

    private var steps: some View {
        HStack(spacing: 8) {
            ForEach(Step.allCases, id: \.self) { one in
                Capsule().fill(one == step ? palette[.primary] : palette[.outlineVariant]).frame(width: one == step ? 28 : 8, height: 8)
            }
        }
        .frame(minHeight: 44)
        // The title says it.
        .accessibilityHidden(true)
    }
}
