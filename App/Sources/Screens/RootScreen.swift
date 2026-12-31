import SwiftUI

enum Tab: String, CaseIterable {
    case home, servers, settings

    var icon: String {
        switch self {
        case .home: "house.fill"
        case .servers: "globe.americas.fill"
        case .settings: "slider.horizontal.3"
        }
    }
}

struct RootScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scene
    @State private var tab = Tab.home
    @State private var stage = Stage()
    /// Shared between the screens: the chosen city travels from one to the other.
    @Namespace private var shared

    var body: some View {
        @Bindable var model = model
        GeometryReader { area in
            ZStack(alignment: .bottom) {
                ground.ignoresSafeArea()
                if model.hasStarted {
                    ZStack {
                        switch tab {
                        case .home: HomeScreen(shared: shared) { go(.servers) }.transition(.opacity)
                        case .servers: ServersScreen(stage: stage, shared: shared).transition(.opacity)
                        case .settings: SettingsScreen(stage: stage).transition(.opacity)
                        }
                    }
                    .accessibilityHidden(stage.open != nil)
                    BottomBar(tab: tab, go: go)
                        .accessibilityHidden(stage.open != nil)
                        .offset(y: stage.progress > 0 && !Motion.isReduced ? stage.progress * 160 : 0)
                        .opacity(stage.open != nil && Motion.isReduced ? 0 : 1)
                    // A new page for every card, so that each one starts as its card.
                    if let open = stage.open { page(open).id(open).transition(.identity).zIndex(2) }
                } else {
                    WelcomeScreen().transition(.opacity)
                }
                if let notice = model.notice { NoticeBar(notice: notice).zIndex(3) }
            }
            .frame(width: area.size.width, height: area.size.height + area.safeAreaInsets.top + area.safeAreaInsets.bottom)
            .coordinateSpace(.named("stage"))
            .environment(\.insets, area.safeAreaInsets)
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.keyboard, edges: stage.open == nil ? .all : [])
        .fullScreenCover(item: $model.trouble) { trouble in
            Themed(look: model.look) { TroubleScreen(trouble: trouble) }.environment(model)
        }
        .onOpenURL { url in Task { await model.add([url]) } }
        .task(id: scene == .active) { if scene == .active { await model.live() } }
        // Changing the language draws everything again.
        .id(model.language)
        .onAppear(perform: pose)
    }

    /// The whole screen changes with the connection, but only where the connection is shown.
    private var ground: Color {
        guard model.hasStarted, tab == .home else { return palette[.surface] }
        return switch model.phase {
        case .off: palette[.surface]
        case .connecting, .waiting: palette[.surfaceHigh]
        case .connected: palette[.secondaryContainer]
        }
    }

    private func go(_ new: Tab) {
        withAnimation(Motion.spatial) { tab = new }
    }

    @ViewBuilder private func page(_ id: String) -> some View {
        if id.hasPrefix("city:"), let city = model.cities.first(where: { "city:\($0.id)" == id }) {
            CityPage(city: city, stage: stage)
        } else if let page = SettingsPage(rawValue: id) {
            SettingsPageView(page: page, stage: stage)
        }
    }

    private func pose() {
        #if targetEnvironment(simulator)
            let wanted = UserDefaults.standard
            if let wantedTab = wanted.string(forKey: "tab").flatMap(Tab.init) { tab = wantedTab }
            if let page = wanted.string(forKey: "page") { stage.set(page) }
        #endif
    }
}

extension Trouble: Identifiable {
    var id: String { "\(self)" }
}

/// Material's bottom bar: a pill moves to the chosen place.
private struct BottomBar: View {
    var tab: Tab
    var go: (Tab) -> Void
    @Environment(\.palette) private var palette
    @Environment(\.insets) private var insets
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { one in
                Button { go(one) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: one.icon)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(tab == one ? palette[.onSecondaryContainer] : palette[.onSurfaceVariant])
                            .frame(width: 64, height: 32)
                            .background {
                                if tab == one {
                                    Capsule().fill(palette[.secondaryContainer]).matchedGeometryEffect(id: "pill", in: pill)
                                }
                            }
                        Text(t("tab.\(one.rawValue)"))
                            .font(.small)
                            .foregroundStyle(tab == one ? palette[.onSurface] : palette[.onSurfaceVariant])
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                .buttonStyle(Soft(scale: 0.92))
                // For very large text: holding a finger on it shows it big, as in Apple's bars.
                .accessibilityShowsLargeContentViewer { Label(t("tab.\(one.rawValue)"), systemImage: one.icon) }
                .accessibilityAddTraits(tab == one ? .isSelected : [])
                .accessibilityIdentifier("tab.\(one.rawValue)")
            }
        }
        // A bar that grows with the text would leave no room for anything else.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 12)
        .padding(.bottom, max(insets.bottom - 10, 6))
        .background(palette[.surfaceContainer], in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
        .sensoryFeedback(.selection, trigger: tab)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }
}

/// What came of an import, for a few seconds.
private struct NoticeBar: View {
    var notice: AppModel.Notice
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.insets) private var insets

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: isGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 20, weight: .semibold))
            Text(words).font(.label1).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .foregroundStyle(isGood ? palette[.onTertiaryContainer] : palette[.onErrorContainer])
        .background(isGood ? palette[.tertiaryContainer] : palette[.errorContainer], in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, insets.bottom + 84)
        .onTapGesture { hide() }
        .transition(Motion.isReduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .sensoryFeedback(isGood ? .success : .error, trigger: notice, condition: { _, _ in true })
        .task(id: notice) {
            AccessibilityNotification.Announcement(words).post()
            // Whoever has to read why it failed gets longer.
            try? await Task.sleep(for: .seconds(isGood ? 4 : 9))
            if !Task.isCancelled { hide() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("notice")
    }

    private func hide() { withAnimation(Motion.spatial) { model.notice = nil } }

    private var isGood: Bool { if case .imported = notice { true } else { false } }

    private var words: String {
        switch notice {
        case .imported(let servers, let left):
            (servers == 1 ? t("import.one") : t("import.done", servers)) + (left.isEmpty ? "" : " " + t("import.skipped", left.reduce(0) { $0 + $1.count }))
        case .unreadable: t("import.unreadable")
        case .failed(let problem):
            switch problem {
            case .nothingFound: t("import.nothing")
            case .notAZip, .damaged: t("import.damaged")
            case .locked: t("import.locked")
            case .tooLarge: t("import.large")
            // The screen for files says more. This is the short version.
            case .notYet, .nothingUsable: t("import.file")
            case .unreadable(_, .unknownName): t("import.name")
            case .unreadable: t("import.file")
            }
        }
    }
}
