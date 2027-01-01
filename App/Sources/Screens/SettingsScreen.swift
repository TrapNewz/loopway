import LoopwayCore
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case mode, location, auto, protection, news, dns, nextdns, look, profiles, files, log, about

    var icon: String {
        switch self {
        case .mode: "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .location: "location.fill"
        case .auto: "bolt.fill"
        case .protection: "lock.shield.fill"
        case .news: "bell.fill"
        case .dns: "hand.raised.fill"
        case .nextdns: "chart.bar.fill"
        case .look: "paintpalette.fill"
        case .profiles: "square.stack.fill"
        case .files: "tray.full.fill"
        case .log: "text.alignleft"
        case .about: "info.circle.fill"
        }
    }
}

struct SettingsScreen: View {
    var stage: Stage
    @Environment(AppModel.self) private var model
    @Environment(\.insets) private var insets

    private let groups: [[SettingsPage]] = [[.mode, .location, .auto, .protection, .news], [.dns, .nextdns], [.look], [.profiles, .files], [.log, .about]]

    var body: some View {
        ScrollView {
            VStack(spacing: 3) {
                Text(t("settings.title"))
                    .font(.display)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.top, insets.top + 28)
                    .padding(.bottom, 12)
                    .accessibilityAddTraits(.isHeader)
                ForEach(groups.indexed, id: \.offset) { number, group in
                    ForEach(group.indexed, id: \.element) { place, page in
                        Button { stage.show(page.rawValue) } label: { SettingsHeader(page: page).card(place, of: group.count) }
                            .buttonStyle(Soft())
                            .grows(page.rawValue, on: stage)
                            .accessibilityIdentifier("settings.\(page.rawValue)")
                            .enters(place + number * 2)
                    }
                    Spacer().frame(height: 14)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, insets.bottom + 100)
        }
    }
}

/// The same in the row and on top of the page.
private struct SettingsHeader: View {
    var page: SettingsPage
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 14) {
            Badge(icon: page.icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(t("settings.\(page.rawValue)")).font(.title2).foregroundStyle(palette[.onSurface])
                Text(state).font(.label1).foregroundStyle(palette[.onSurfaceVariant])
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .padding(14)
    }

    /// What it is set to, so that nobody has to open it to see.
    private var state: String {
        let settings = model.settings
        switch page {
        case .mode: return t("mode.\(settings.mode.rawValue)")
        // Without a VPN there is no server to look for.
        case .location: return settings.mode.hasVPN ? Sentences.whereabouts(model) : t("protection.without")
        case .dns: return dns
        case .nextdns:
            guard model.nextDNS.hasKey else { return t("nextdns.none") }
            let profile = model.nextDNS.profiles.first { $0.id == model.nextDNS.profile }
            return profile?.name ?? t("nextdns.connected")
        case .auto:
            if model.auto.onWiFi, model.auto.onMobileData { return t("auto.both") }
            return t(model.auto.onWiFi ? "auto.wifi" : model.auto.onMobileData ? "auto.mobile" : "off")
        case .protection: return t(!settings.mode.hasVPN ? "protection.without" : settings.blocksWithoutVPN ? "protection.on" : "protection.off")
        case .news: return t(!settings.mode.hasVPN ? "protection.without" : !model.tellsNews ? "off" : model.mayPost ? "news.on" : "news.denied")
        case .look: return "\(t("color.\(model.look.color.rawValue)")), \(t("look.\(model.look.mode.rawValue).inside"))"
        case .files:
            let files = model.library.files
            return files.isEmpty ? t("files.none") : files.count == 1 ? Sentences.servers(files[0].content.servers.count) : t("files.count", files.count)
        case .profiles: return model.name(of: model.profile)
        case .log: return t("log.text")
        case .about: return t("about.version", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
        }
    }

    private var dns: String {
        let choice = model.settings.dns
        guard model.settings.mode.way != .loopback else { return t("dns.loopback") }
        guard model.settings.mode.hasVPN, !choice.isOverriding else { return Sentences.dns(model) }
        // A file of a provider without filters leaves the choice alone, but it does nothing there.
        let hasFilters = model.imported?.identities.contains(where: \.hasFilters) ?? true
        let on = !hasFilters ? [] : [(choice.ads, "ads"), (choice.trackers, "trackers"), (choice.malware, "malware")].filter(\.0).map { t("blocking.\($0.1)") }
        return on.isEmpty ? Sentences.dns(model) : on.formatted(.list(type: .and).locale(Words.locale))
    }
}

struct SettingsPageView: View {
    var page: SettingsPage
    var stage: Stage
    @Environment(AppModel.self) private var model

    var body: some View {
        ExpandedPage(stage: stage, news: page == .files ? model.told : 0) {
            SettingsHeader(page: page)
        } content: {
            VStack(alignment: .leading, spacing: 3) {
                switch page {
                case .mode: ModePage()
                case .location: LocationPage()
                case .auto: AutoPage()
                case .protection: ProtectionPage()
                case .news: NewsPage()
                case .dns: DNSPage()
                case .nextdns: NextDNSPage()
                case .look: LookPage()
                case .profiles: ProfilesPage()
                case .files: FilesPage(stage: stage)
                case .log: LogPage()
                case .about: AboutPage()
                }
            }
            .padding(.top, 12)
        }
    }
}

// MARK: Pages

private struct ModePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let mode = model.settings.mode
        ForEach(Mode.Way.allCases.indexed, id: \.element) { place, way in
            ChoiceCard(title: t("way.\(way.rawValue)"), text: t("way.\(way.rawValue).text"), isOn: mode.way == way, place: place, count: Mode.Way.allCases.count) {
                model.change { $0.mode = Mode(way, hasLoopback: mode.hasLoopback) }
            }
            .accessibilityIdentifier("way.\(way.rawValue)")
        }
        SwitchRow(
            title: t("home.switch"), text: t("way.switch.text"),
            isOn: Binding { mode.hasLoopback } set: { isOn in model.change { $0.mode = Mode(mode.way, hasLoopback: isOn) } }
        )
        .accessibilityIdentifier("way.switch")
        .padding(.top, 9)
        // On its own it can't be off.
        .disabled(mode.way == .loopback)
        .opacity(mode.way == .loopback ? 0.45 : 1)
        Note(t("mode.note"))
    }
}

private struct AutoPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var typed = ""

    var body: some View {
        SwitchRow(title: t("auto.wifi"), place: 0, count: 2, isOn: Binding { model.auto.onWiFi } set: { isOn in model.change { (auto: inout AutoConnect) in auto.onWiFi = isOn } })
        SwitchRow(title: t("auto.mobile"), place: 1, count: 2, isOn: Binding { model.auto.onMobileData } set: { isOn in model.change { (auto: inout AutoConnect) in auto.onMobileData = isOn } })
        Note(t("auto.note"))
        if model.auto.onWiFi {
            Heading(words: t("auto.except"))
            ForEach(model.auto.except.indexed, id: \.element) { place, name in
                HStack {
                    Text(name).font(.title2).frame(maxWidth: .infinity, alignment: .leading)
                    Button { model.change { (auto: inout AutoConnect) in auto.except.removeAll { $0 == name } } } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(palette[.onSurfaceVariant]).frame(width: 48, height: 48)
                    }
                    .buttonStyle(Soft(scale: 0.85))
                    .accessibilityLabel(t("auto.remove", name))
                }
                .padding(.leading, 18)
                .padding(.trailing, 6)
                .padding(.vertical, 6)
                .card(place, of: model.auto.except.count)
            }
            HStack(spacing: 10) {
                Field(prompt: t("auto.prompt"), text: $typed, submit: add)
                Button(action: add) { Image(systemName: "plus").font(.system(size: 20, weight: .bold)).foregroundStyle(palette[.onPrimary]).frame(width: 56, height: 56).background(palette[.primary], in: Circle()) }
                    .buttonStyle(Soft(scale: 0.88))
                    .disabled(name.isEmpty)
                    .opacity(name.isEmpty ? 0.4 : 1)
                    .accessibilityLabel(t("auto.add"))
            }
            .padding(.top, 6)
            Note(t("auto.except.note"))
        }
    }

    private var name: String { typed.trimmingCharacters(in: .whitespaces) }

    private func add() {
        guard !name.isEmpty else { return }
        if !model.auto.except.contains(name) { model.change { (auto: inout AutoConnect) in auto.except.append(name) } }
        typed = ""
    }
}

private struct NewsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        SwitchRow(title: t("news.use"), text: t("news.use.text"), isOn: Binding { model.tellsNews } set: { isOn in Task { await model.tellNews(isOn) } })
            .accessibilityIdentifier("news.use")
        if !model.mayPost {
            Note(t("news.denied.text"))
            Button(t("news.allow")) { openURL.settings() }.buttonStyle(MaterialButton(kind: .tonal, isWide: true)).accessibilityIdentifier("news.settings")
        }
        Note(t("news.note"))
        if !model.settings.mode.hasVPN { Note(t("news.without")) }
    }
}

private struct ProtectionPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.settings.mode.hasVPN { Note(t("protection.vpn")) }
        SwitchRow(title: t("protection.block"), text: t("protection.block.text"), isOn: Binding { model.settings.blocksWithoutVPN } set: { isOn in model.change { $0.blocksWithoutVPN = isOn } })
        Note(t("protection.block.note"))
        SwitchRow(title: t("protection.local"), text: t("protection.local.text"), isOn: Binding { model.settings.allowsLocalNetwork } set: { isOn in model.change { $0.allowsLocalNetwork = isOn } })
        Note(t("protection.local.note"))
    }
}

private struct LookPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var look = model.look
        Heading(words: t("look.mode"))
        Flow {
            ForEach(Look.Mode.allCases, id: \.self) { mode in
                Chip(words: t("look.\(mode.rawValue)"), isOn: look.mode == mode) { withAnimation(Motion.color) { look.mode = mode } }
            }
        }
        .padding(.bottom, 8)
        SwitchRow(title: t("look.black"), text: t("look.black.text"), isOn: $look.isBlack)
        Heading(words: t("look.color"))
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 10)], spacing: 10) {
            ForEach(ColorChoice.allCases) { color in swatch(color) }
        }
        Heading(words: t("look.language"))
        Flow {
            ForEach(Words.Language.allCases, id: \.self) { language in
                Chip(words: t("language.\(language.rawValue)"), isOn: model.language == language) { model.speak(language) }
            }
        }
    }

    private func swatch(_ color: ColorChoice) -> some View {
        let isOn = model.look.color == color
        let colors = Palette(color, isDark: scheme == .dark, isBlack: model.look.isBlack)
        return Button { withAnimation(Motion.color) { model.look.color = color } } label: {
            VStack(spacing: 10) {
                // The button of the home screen, in small.
                MorphShape(square: isOn ? 0 : 1, wave: isOn ? 0.045 : 0)
                    .fill(colors[.primary])
                    .frame(width: 52, height: 52)
                    .overlay { LoopMark().stroke(colors[.onPrimary], style: StrokeStyle(lineWidth: 3.5, lineCap: .round)).frame(width: 24, height: 17) }
                    .animation(Motion.spatial, value: isOn)
                Text(t("color.\(color.rawValue)")).font(.small).foregroundStyle(colors[.onSurface])
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(colors[isOn ? .primaryContainer : .surfaceContainer], in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(Soft(scale: 0.94))
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct LogPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        Note(t("log.note"))
        Group {
            if model.log.isEmpty {
                Text(t("log.empty")).foregroundStyle(palette[.onSurfaceVariant]).frame(maxWidth: .infinity, minHeight: 120)
            } else {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(model.log.reversed()) { line in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute().second()).font(.small).foregroundStyle(palette[.onSurfaceVariant])
                            Text(line.text).font(.label1).foregroundStyle(line.isError ? palette[.error] : palette[.onSurface]).textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(18)
        .card()
        if !model.log.isEmpty {
            ShareLink(item: model.log.map { "\($0.date.formatted(.iso8601)) \($0.text)" }.joined(separator: "\n")) {
                Label(t("log.share"), systemImage: "square.and.arrow.up")
            }
            .buttonStyle(MaterialButton(kind: .tonal, isWide: true))
            .padding(.top, 12)
        }
        Color.clear.frame(height: 0).task { await model.followLog() }
    }
}

private struct AboutPage: View {
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NameMark()
            Text(t("about.text")).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .card()
        Note(t("about.provider"))
        ForEach([("about.source", "https://github.com/TrapNewz/Loopway"), ("about.privacy", "https://github.com/TrapNewz/Loopway/blob/main/PRIVACY.md"), ("about.licences", "https://github.com/TrapNewz/Loopway/blob/main/LICENSES.md")].indexed, id: \.offset) { place, item in
            Link(destination: URL(string: item.1)!) {
                HStack {
                    Text(t(item.0)).font(.title2).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.up.right").font(.system(size: 15, weight: .bold)).foregroundStyle(palette[.onSurfaceVariant])
                }
                .foregroundStyle(palette[.onSurface])
                .padding(18)
                .card(place, of: 3)
            }
            .buttonStyle(Soft())
        }
    }
}

/// The mark and the name beside it.
struct NameMark: View {
    var size = 28.0
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: size * 0.45) {
            LoopMark().stroke(palette[.primary], style: StrokeStyle(lineWidth: size * 0.17, lineCap: .round, lineJoin: .round)).frame(width: size * 1.35, height: size * 0.9)
            Text(verbatim: "Loopway").font(.title1)
        }
        .accessibilityElement(children: .combine)
    }
}
