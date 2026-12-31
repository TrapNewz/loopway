import LoopwayCore
import SwiftUI

/// In Settings: the account, and everything about it.
struct NextDNSPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.nextDNS.hasKey {
            NextDNSParts()
            Heading(words: t("nextdns.account"))
            SwitchRow(
                title: t("nextdns.tab"), text: t("nextdns.tab.text"),
                isOn: Binding { model.showsNextDNSTab } set: { model.showNextDNSTab($0) }
            )
            .accessibilityIdentifier("nextdns.tab")
            Note(t("nextdns.disconnect.note"))
            AskedTwice(words: t("nextdns.disconnect"), question: t("nextdns.disconnect.sure"), yes: t("nextdns.disconnect.yes")) {
                withAnimation(Motion.spatial) { model.forgetNextDNSKey() }
            }
        } else {
            KeyEntry()
        }
    }
}

/// The same with a place of its own in the bar at the bottom.
struct NextDNSScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.insets) private var insets

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "NextDNS")
                        .font(.display)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.top, insets.top + 28)
                        .padding(.bottom, 12)
                        .accessibilityAddTraits(.isHeader)
                        .id("top")
                    NextDNSParts()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, insets.bottom + 110)
            }
            .scrollDismissesKeyboard(.immediately)
            .overlay(alignment: .top) {
                let held = model.nextDNS.log.held
                if held > 0 {
                    Button(t(held == 1 ? "nextdns.log.new.one" : "nextdns.log.new", held)) { withAnimation(Motion.spatial) { reader.scrollTo("top", anchor: .top) } }
                        .buttonStyle(MaterialButton())
                        .padding(.top, insets.top + 8)
                        .transition(.opacity)
                        .accessibilityIdentifier("nextdns.log.new")
                }
            }
        }
    }
}

/// The numbers or the log.
private struct NextDNSParts: View {
    @State private var part = Part.dashboard

    enum Part: String, CaseIterable { case dashboard, log }

    var body: some View {
        Flow {
            ForEach(Part.allCases, id: \.self) { one in
                Chip(words: t("nextdns.part.\(one.rawValue)"), isOn: part == one) { withAnimation(Motion.color) { part = one } }
                    .accessibilityIdentifier("nextdns.part.\(one.rawValue)")
            }
        }
        .padding(.bottom, 8)
        .onAppear {
            #if targetEnvironment(simulator)
                if let wanted = UserDefaults.standard.string(forKey: "part").flatMap(Part.init) { part = wanted }
            #endif
        }
        switch part {
        case .dashboard: Dashboard()
        case .log: LookupLog()
        }
    }
}

extension NextDNSModel {
    /// What the VPN needs to use the chosen profile.
    var resolver: NextDNS.Resolver? {
        guard let id = profile ?? profiles.first?.id else { return nil }
        return NextDNS.Resolver(profile: id)
    }
}

/// What went wrong with NextDNS, in words.
func words(for problem: NextDNS.Problem) -> String {
    switch problem {
    case .wrongKey: t("nextdns.problem.key")
    case .noProfile: t("nextdns.problem.profile")
    case .tooMany: t("nextdns.problem.many")
    case .offline: t("nextdns.problem.offline")
    case .other(let words): t("nextdns.problem.other", words)
    }
}

// MARK: Without a key

private struct KeyEntry: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var typed = ""

    var body: some View {
        Text(t("nextdns.text"))
            .lineSpacing(4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .card()
        Heading(words: t("nextdns.key"))
        Field(prompt: t("nextdns.key.prompt"), text: $typed, keyboard: .asciiCapable, isSecret: true, isWrong: problem == .wrongKey, submit: connect)
            .privacySensitive()
        if let problem { FieldProblem(words(for: problem)) }
        Button(t(isBusy ? "nextdns.connecting" : "nextdns.connect"), action: connect)
            .buttonStyle(MaterialButton(isWide: true))
            .disabled(isBusy || key.isEmpty)
            .accessibilityIdentifier("nextdns.connect")
            .padding(.top, 9)
        Note(t("nextdns.key.where"))
        Link(destination: URL(string: "https://my.nextdns.io/account")!) {
            Label(t("nextdns.key.open"), systemImage: "arrow.up.right")
        }
        .buttonStyle(MaterialButton(kind: .tonal, isWide: true))
        Note(t("nextdns.key.note"))
    }

    private var key: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isBusy: Bool { model.nextDNS.isConnecting }
    private var problem: NextDNS.Problem? { isBusy ? nil : model.nextDNS.problem }

    private func connect() {
        guard !key.isEmpty, !isBusy else { return }
        Task {
            // Nothing keeps the key here once it was accepted.
            if await model.nextDNS.connect(key: key) { typed = "" }
        }
    }
}

// MARK: With a key

private struct Dashboard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scene

    var body: some View {
        let account = model.nextDNS
        UsageCard()
        // Also a single one, if the chosen one is gone. There would be no way out otherwise.
        if account.profiles.count > 1 || (account.problem == .noProfile && !account.profiles.isEmpty) { ProfileChips() }
        RangeChips()
        if let problem = account.problem { FieldProblem(words(for: problem)) }
        Numbers(dashboard: account.dashboard ?? NextDNS.Dashboard(range: account.range), isLoaded: account.dashboard != nil)
            // The old numbers stay until the new ones are here, but they look old.
            .opacity(isOld ? 0.5 : 1)
            .animation(Motion.color, value: isOld)
        // Which websites were looked up is nobody's business in the overview of open apps.
        Group { Loaded() }.opacity(scene == .background ? 0 : 1)
    }

    private var isOld: Bool {
        guard let dashboard = model.nextDNS.dashboard else { return false }
        return dashboard.range != model.nextDNS.range
    }
}

/// Whether this iPhone's lookups arrive at NextDNS.
private struct UsageCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scene
    /// Not only covered for a moment, like by the Control Center.
    @State private var wasAway = false

    /// Asked again when one of these changes.
    private struct Moment: Hashable {
        var phase: AppModel.Phase
        var isUsed: Bool
        var profile: String?
    }

    var body: some View {
        let account = model.nextDNS
        StateCard(icon: icon, isGood: isActive, title: title, text: text) {
            RefreshButton(words: t("nextdns.usage.check"), isTurning: account.usage == .checking) { await account.checkUsage() }
        }
        .animation(Motion.color, value: account.usage)
        .task(id: Moment(phase: model.phase, isUsed: model.usesNextDNS, profile: account.profile)) {
            await check()
        }
        // Meanwhile another app may answer lookups, and the numbers are from before.
        .onChange(of: scene) { _, new in
            if new == .background { wasAway = true }
            guard new == .active, wasAway else { return }
            wasAway = false
            Task { await account.refresh() }
            Task { await check() }
        }
        if canUse, let resolver = account.resolver {
            Button(t(model.settings.mode.hasVPN ? "nextdns.use" : "nextdns.use.alone")) { model.chooseDNS(.nextDNS(resolver)) }
                .buttonStyle(MaterialButton(kind: .tonal, isWide: true))
                .accessibilityIdentifier("nextdns.use")
                .padding(.top, 9)
                .transition(.opacity)
        }
    }

    private func check() async {
        guard model.phase == .connected || model.phase == .off else { return }
        await model.nextDNS.checkUsage()
    }

    private var canUse: Bool { model.settings.mode.way != .loopback && !model.usesNextDNS }

    private var isActive: Bool { if case .active = model.nextDNS.usage { true } else { false } }

    private var icon: String {
        switch model.nextDNS.usage {
        case .active: "checkmark"
        case .otherProfile: "person.2.fill"
        case .inactive: "minus"
        case .unknown, .checking: "ellipsis"
        case .offline, .unclear: "questionmark"
        }
    }

    private var title: String {
        switch model.nextDNS.usage {
        case .active: t("nextdns.usage.active")
        case .otherProfile: t("nextdns.usage.other")
        case .inactive: t("nextdns.usage.inactive")
        case .unknown: t("nextdns.usage.unknown")
        case .checking: t("nextdns.usage.checking")
        // Not knowing is not a no.
        case .offline, .unclear: t("nextdns.usage.unclear")
        }
    }

    private var text: String {
        switch model.nextDNS.usage {
        case .active(let way): Self.name(of: way)
        case .otherProfile: t("nextdns.usage.other.text")
        case .inactive: t("nextdns.usage.inactive.text")
        case .unknown: t("nextdns.usage.unknown.text")
        case .checking: t("nextdns.usage.checking.text")
        case .offline: t("nextdns.usage.offline.text")
        case .unclear: t("nextdns.usage.unclear.text")
        }
    }

    /// NextDNS says "DOH", "DOT" and so on.
    private static func name(of way: String) -> String {
        let way = way.uppercased()
        if way.hasPrefix("DOH") { return t("dns.way.https") }
        return switch way {
        case "DOT": t("dns.way.tls")
        case "DOQ": t("dns.way.quic")
        case "UDP", "TCP": t("dns.way.plain")
        default: way
        }
    }
}

struct ProfileChips: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Heading(words: t("nextdns.profile"))
        Flow {
            ForEach(model.nextDNS.profiles) { profile in
                Chip(words: profile.name ?? profile.id, isOn: profile.id == model.nextDNS.profile) {
                    model.chooseNextDNS(profile: profile.id)
                }
            }
        }
    }
}

private struct RangeChips: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Heading(words: t("nextdns.range"))
        Flow {
            ForEach(NextDNS.Range.allCases, id: \.self) { range in
                Chip(words: t("nextdns.range.\(range.rawValue)"), isOn: range == model.nextDNS.range) {
                    Task { await model.nextDNS.show(range) }
                }
                .accessibilityIdentifier("nextdns.range.\(range.rawValue)")
            }
        }
        .padding(.bottom, 6)
        // Whoever opens the page wants today's numbers, but not at every look.
        .task { await model.nextDNS.refresh() }
    }
}

/// How old the numbers are, and a button for new ones.
private struct Loaded: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.label1)
                .foregroundStyle(palette[.onSurfaceVariant])
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .leading)
            RefreshButton(words: t("nextdns.refresh"), isTurning: model.nextDNS.isLoading) { await model.nextDNS.load() }
                .accessibilityIdentifier("nextdns.refresh")
        }
        .padding(.leading, 8)
        .padding(.top, 10)
    }

    private var text: String {
        if let date = model.nextDNS.loadedAt { return t("nextdns.loaded", Sentences.time(date)) }
        return model.nextDNS.isLoading ? t("nextdns.loading") : t("nextdns.notLoaded")
    }
}

// MARK: Numbers

private struct Numbers: View {
    var dashboard: NextDNS.Dashboard
    var isLoaded: Bool

    var body: some View {
        VStack(spacing: 3) {
            Tiles(dashboard: dashboard, isLoaded: isLoaded)
            ChartCard(dashboard: dashboard, isLoaded: isLoaded)
            Ranking(words: t("nextdns.top.blocked"), counts: dashboard.topBlocked)
            Ranking(words: t("nextdns.top"), counts: dashboard.topDomains)
            Ranking(words: t("nextdns.reasons"), counts: dashboard.reasons)
            Ranking(words: t("nextdns.devices"), counts: dashboard.devices)
        }
    }
}

/// The large ones: how much was asked, how much was blocked.
private struct Tiles: View {
    var dashboard: NextDNS.Dashboard
    var isLoaded: Bool
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        // Beside each other as long as the text leaves room for it.
        let small = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
        VStack(spacing: 3) {
            Tile(words: t("nextdns.queries"), number: Count.number(dashboard.total), value: Double(dashboard.total), font: .display, isLoaded: isLoaded)
            small {
                Tile(words: t("nextdns.blocked"), number: Count.number(dashboard.blocked), value: Double(dashboard.blocked), isLoaded: isLoaded)
                Tile(words: t("nextdns.part"), number: Count.part(dashboard.blockedPart), value: dashboard.blockedPart, isLoaded: isLoaded)
            }
            if let encrypted = dashboard.encrypted {
                Tile(words: t("nextdns.encrypted"), number: Count.part(encrypted), value: encrypted, font: .title1, isLoaded: isLoaded)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// Numbers as they are written in the language of the app.
private enum Count {
    static func number(_ value: Int) -> String { value.formatted(.number.locale(Words.locale)) }

    static func part(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0...1)).locale(Words.locale))
    }
}

private struct Tile: View {
    var words: String
    var number: String
    var value: Double
    var font = Font.headline1
    var isLoaded: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(words).font(.label1).foregroundStyle(palette[.onSurfaceVariant])
            Text(isLoaded ? number : "000")
                .font(font)
                .contentTransition(.numericText(value: value))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .redacted(reason: isLoaded ? [] : .placeholder)
        }
        .animation(Motion.spatial, value: number)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(palette[.surfaceContainer], in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityValue(isLoaded ? number : t("nextdns.notLoaded"))
    }
}

/// The five most frequent of something, each with a line as long as its share of the first.
private struct Ranking: View {
    var words: String
    var counts: [NextDNS.Count]

    var body: some View {
        let shown = counts.prefix(5)
        if let most = shown.map(\.queries).max(), most > 0 {
            Heading(words: words)
            VStack(spacing: 14) {
                ForEach(shown) { count in
                    Line(count: count, part: Double(count.queries) / Double(most))
                }
            }
            .padding(18)
            .card()
        }
    }

    private struct Line: View {
        var count: NextDNS.Count
        var part: Double
        @Environment(\.palette) private var palette

        var body: some View {
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(verbatim: count.id == NextDNS.unidentified ? t("nextdns.devices.unnamed") : count.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Count.number(count.queries))
                        .monospacedDigit()
                        .foregroundStyle(palette[.onSurfaceVariant])
                        .fixedSize()
                }
                .font(.label1)
                Capsule()
                    .fill(palette[.surfaceHighest])
                    .overlay {
                        Capsule().fill(palette[.primary]).scaleEffect(x: max(0.02, part), anchor: .leading)
                    }
                    .clipShape(Capsule())
                    .frame(height: 4)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
