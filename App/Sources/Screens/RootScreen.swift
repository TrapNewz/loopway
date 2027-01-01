import SwiftUI

enum Tab: String, CaseIterable {
    case home, servers, nextdns, settings

    var icon: String {
        switch self {
        case .home: "house.fill"
        case .servers: "globe.americas.fill"
        case .nextdns: "chart.bar.fill"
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
    @State private var dropdown = Dropdown()
    /// Shared between the screens: the chosen city travels from one to the other.
    @Namespace private var shared

    var body: some View {
        @Bindable var model = model
        profiles
            .sheet(item: $model.asksLogin) { LoginSheet(question: $0) }
            .sheet(item: $model.edits) { ProfileSheet(draft: $0) }
            .task(id: model.told) { await tell() }
            .sensoryFeedback(trigger: model.told) { _, _ in
                switch model.notice {
                case .imported: .success
                case .failed, .unreadable: .error
                case nil: nil
                }
            }
            // Here and not on its own screen: that one is new each time, and only a change is felt.
            .sensoryFeedback(trigger: model.trouble) { _, new in new == nil ? nil : .error }
            .onChange(of: stage.open) { old, _ in if old == SettingsPage.files.rawValue { (model.result, model.notice) = (nil, nil) } }
            .onChange(of: model.hasStarted) {
                // After the first launch, also a second one, it goes on at home.
                stage.set(nil)
                dropdown.end()
                tab = .home
            }
            // The account can go while its tab is open.
            .onChange(of: tabs) { _, new in if !new.contains(tab) { go(.home) } }
            .fullScreenCover(item: $model.trouble) { trouble in
                Themed(look: model.look) { TroubleScreen(trouble: trouble) }.environment(model)
            }
            .onChange(of: model.openedCity, initial: true) { _, city in if let city { open(city: city) } }
            .onOpenURL { url in Task { await model.add([url]) } }
            .task(id: scene == .active) { if scene == .active { await model.live() } }
            // Changing the language draws everything again.
            .id(model.language)
            .onAppear(perform: pose)
    }

    /// The screens with what belongs to the list of profiles.
    private var profiles: some View {
        screens
            .environment(dropdown)
            // Here, once for all: the list, the page below it and the one in Settings show the same.
            .sensoryFeedback(.selection, trigger: model.profiles.active)
            .sensoryFeedback(.impact(weight: .light), trigger: dropdown.isOpen) { _, new in new }
            // A file can come from another app. What came of it can't be seen well below the list.
            .onChange(of: model.told) { dropdown.close() }
    }

    private var screens: some View {
        GeometryReader { area in
            ZStack(alignment: .bottom) {
                ground.ignoresSafeArea()
                if model.hasStarted {
                    ZStack {
                        switch tab {
                        case .home: HomeScreen(shared: shared, openServers: { go(.servers) }, openFiles: openFiles, openDNS: { open(.dns) }).transition(.opacity)
                        case .servers: ServersScreen(stage: stage, shared: shared, openFiles: openFiles).transition(.opacity)
                        case .nextdns: NextDNSScreen().transition(.opacity)
                        case .settings: SettingsScreen(stage: stage).transition(.opacity)
                        }
                    }
                    .accessibilityHidden(stage.open != nil || dropdown.isOpen)
                    BottomBar(tabs: tabs, tab: tab, go: go)
                        .accessibilityHidden(stage.open != nil || dropdown.isOpen)
                        .offset(y: stage.progress > 0 && !Motion.isReduced ? stage.progress * 160 : 0)
                        .opacity(stage.open != nil && Motion.isReduced ? 0 : 1)
                    // A new page for every card, so that each one starts as its card.
                    if let open = stage.open { page(open).id(open).transition(.identity).accessibilityHidden(dropdown.isOpen).zIndex(2) }
                    if let source = dropdown.source { ProfileDropdown().id(source).transition(.identity).zIndex(4) }
                } else {
                    WelcomeScreen().transition(.opacity)
                }
                if let notice = model.notice, !isTold(notice) {
                    let report = Report(notice, model)
                    NoticeBar(report: report, isOnTop: !model.hasStarted) {
                        model.notice = nil
                        // There is more to read about it there.
                        if report.mood != .good || report.profile != nil, model.hasStarted, stage.open == nil { openFiles() }
                    }
                    .zIndex(3)
                }
            }
            .frame(width: area.size.width, height: area.size.height + area.safeAreaInsets.top + area.safeAreaInsets.bottom)
            .coordinateSpace(.named("stage"))
            .environment(\.insets, area.safeAreaInsets)
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.keyboard, edges: stage.open == nil ? .all : [])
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

    private var tabs: [Tab] { Tab.allCases.filter { $0 != .nextdns || model.nextDNS.hasKey && model.showsNextDNSTab } }

    private func go(_ new: Tab) {
        withAnimation(Motion.spatial) { tab = new }
    }

    private func openFiles() { open(.files) }

    /// The card has to be on the screen before it can grow.
    private func open(_ page: SettingsPage) {
        go(.settings)
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            if tab == .settings, stage.open == nil { stage.show(page.rawValue) }
        }
    }

    /// From a notification. The city may be gone since, and then the list is the next best.
    private func open(city: String) {
        model.openedCity = nil
        // If something went wrong it lies on top, and the city is there when that is closed.
        guard model.hasStarted else { return }
        stage.set(nil)
        dropdown.end()
        go(.servers)
        guard model.cities.contains(where: { $0.id == city }) else { return }
        withAnimation(Motion.spatial) { stage.set("city:\(city)") }
    }

    /// The page with the files says it in full, and so does the first step, if it went wrong.
    private func isTold(_ notice: AppModel.Notice) -> Bool {
        if model.hasStarted { return stage.open == SettingsPage.files.rawValue }
        if case .imported = notice { return false }
        return !model.canConnect
    }

    /// Says it aloud, and takes the bar away after a while.
    private func tell() async {
        // Behind the question for a login nobody would see it, and it would be gone with its time.
        while model.asksLogin != nil || model.edits != nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(300)) }
        guard !Task.isCancelled, let notice = model.notice else { return }
        let report = Report(notice, model)
        // VoiceOver is still busy with what closed or opened just now.
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled else { return }
        AccessibilityNotification.Announcement(isTold(notice) ? report.whole : report.short).post()
        // Whoever has more to read gets longer.
        try? await Task.sleep(for: .seconds(report.mood == .good ? 4 : 10))
        guard !Task.isCancelled else { return }
        withAnimation(Motion.spatial) { model.notice = nil }
    }

    @ViewBuilder private func page(_ id: String) -> some View {
        if id.hasPrefix("city:"), let city = model.cities.first(where: { "city:\($0.id)" == id }) {
            CityPage(city: city, stage: stage)
        } else if let page = SettingsPage(rawValue: id) {
            SettingsPageView(page: page, stage: stage)
        } else {
            // Files with a new key can take the servers of an open city away. Without its page
            // there would be no way back either.
            Color.clear.onAppear { stage.set(nil) }
        }
    }

    private func pose() {
        #if targetEnvironment(simulator)
            let wanted = UserDefaults.standard
            if let wantedTab = wanted.string(forKey: "tab").flatMap(Tab.init) { tab = wantedTab }
            if let page = wanted.string(forKey: "page") { stage.set(page) }
            // For pictures: `-menu home`. The pill has to be there first.
            if let menu = wanted.string(forKey: "menu") {
                Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    dropdown.open(menu)
                }
            }
        #endif
    }
}

extension Trouble: Identifiable {
    var id: String { "\(self)" }
}

/// Material's bottom bar: a pill moves to the chosen place.
private struct BottomBar: View {
    var tabs: [Tab]
    var tab: Tab
    var go: (Tab) -> Void
    @Environment(\.palette) private var palette
    @Environment(\.insets) private var insets
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { one in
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
                            // Four of them, with large text on a small iPhone: never a word in two lines.
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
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

/// What came of an import, for a few seconds. A tap takes it away, or shows all of it.
private struct NoticeBar: View {
    var report: Report
    /// In the first launch the buttons are at the bottom.
    var isOnTop: Bool
    var tap: () -> Void
    @Environment(\.palette) private var palette
    @Environment(\.insets) private var insets

    var body: some View {
        Button { withAnimation(Motion.spatial, tap) } label: {
            HStack(spacing: 14) {
                Image(systemName: report.mood.icon).font(.system(size: 20, weight: .semibold)).accessibilityHidden(true)
                Text(report.short).font(.label1).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(18)
            .foregroundStyle(palette[report.mood.ink])
            .background(palette[report.mood.paper], in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(Soft())
        .padding(.horizontal, 16)
        .padding(isOnTop ? .top : .bottom, isOnTop ? insets.top + 8 : insets.bottom + 84)
        .frame(maxHeight: .infinity, alignment: isOnTop ? .top : .bottom)
        .transition(Motion.isReduced ? .opacity : .offset(y: isOnTop ? -160 : 200).combined(with: .opacity))
        .accessibilityIdentifier("notice")
    }
}
