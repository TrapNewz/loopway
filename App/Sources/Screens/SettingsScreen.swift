import LoopwayCore
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case mode, blocking, auto, protection, look, files, log, about

    var icon: String {
        switch self {
        case .mode: "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .blocking: "hand.raised.fill"
        case .auto: "bolt.fill"
        case .protection: "lock.shield.fill"
        case .look: "paintpalette.fill"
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

    private let groups: [[SettingsPage]] = [[.mode, .blocking, .auto, .protection], [.look], [.files, .log, .about]]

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
        case .blocking:
            if !settings.dns.custom.isEmpty { return t("blocking.custom") }
            let on = [(settings.dns.ads, "ads"), (settings.dns.trackers, "trackers"), (settings.dns.malware, "malware")].filter(\.0).map { t("blocking.\($0.1)") }
            return on.isEmpty ? t("off") : on.formatted(.list(type: .and).locale(Words.locale))
        case .auto:
            let on = [(model.auto.onWiFi, "wifi"), (model.auto.onMobileData, "mobile")].filter(\.0).map { t("auto.\($0.1)") }
            return on.isEmpty ? t("off") : on.formatted(.list(type: .and).locale(Words.locale))
        case .protection: return t(settings.blocksWithoutVPN ? "protection.on" : "protection.off")
        case .look: return "\(t("color.\(model.look.color.rawValue)")), \(t("look.\(model.look.mode.rawValue)").lowercased(with: Words.locale))"
        case .files:
            let count = model.imported?.servers.count ?? 0
            return count == 0 ? t("files.none") : count == 1 ? t("servers.one") : t("servers.count", count)
        case .log: return t("log.text")
        case .about: return t("about.version", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
        }
    }
}

struct SettingsPageView: View {
    var page: SettingsPage
    var stage: Stage

    var body: some View {
        ExpandedPage(stage: stage) {
            SettingsHeader(page: page)
        } content: {
            VStack(alignment: .leading, spacing: 3) {
                switch page {
                case .mode: ModePage()
                case .blocking: BlockingPage()
                case .auto: AutoPage()
                case .protection: ProtectionPage()
                case .look: LookPage()
                case .files: FilesPage(stage: stage)
                case .log: LogPage()
                case .about: AboutPage()
                }
            }
            .padding(.top, 12)
        }
    }
}

// MARK: Parts

/// A sentence that explains something.
private struct Note: View {
    var words: String
    @Environment(\.palette) private var palette

    init(_ words: String) { self.words = words }

    var body: some View {
        Text(words)
            .font(.label1)
            .foregroundStyle(palette[.onSurfaceVariant])
            .lineSpacing(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
    }
}

private struct SwitchRow: View {
    var title: String
    var text: String?
    var place = 0
    var count = 1
    @Binding var isOn: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title2)
                if let text { Text(text).font(.label1).foregroundStyle(palette[.onSurfaceVariant]).lineSpacing(2) }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 4)
        }
        .toggleStyle(MaterialSwitch())
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(minHeight: 64)
        .card(place, of: count)
    }
}

/// One of several, with a round mark.
private struct ChoiceCard: View {
    var title: String
    var text: String?
    var isOn: Bool
    var place: Int
    var count: Int
    var action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: isOn ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isOn ? palette[.primary] : palette[.outline])
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title2)
                    if let text { Text(text).font(.label1).foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurfaceVariant]).lineSpacing(2) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurface])
            .padding(18)
            .card(place, of: count, tone: isOn ? .secondaryContainer : .surfaceContainer)
        }
        .buttonStyle(Soft(scale: 0.985))
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct Field: View {
    var prompt: String
    @Binding var text: String
    var keyboard = UIKeyboardType.default
    var isWrong = false
    var submit: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(palette[.onSurfaceVariant]))
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .submitLabel(.done)
            .onSubmit(submit)
            .accessibilityLabel(prompt)
            .padding(.horizontal, 18)
            .frame(minHeight: 56)
            .background(palette[.surfaceHigh], in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(isWrong ? palette[.error] : .clear, lineWidth: 2) }
    }
}

// MARK: Pages

private struct ModePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach(Mode.allCases.indexed, id: \.element) { place, mode in
            ChoiceCard(title: t("mode.\(mode.rawValue)"), text: t("mode.\(mode.rawValue).text"), isOn: model.settings.mode == mode, place: place, count: 3) {
                model.change { $0.mode = mode }
            }
        }
        Note(t("mode.note"))
    }
}

private struct BlockingPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var typed = ""
    @State private var isWrong = false

    var body: some View {
        let hasOwn = !model.settings.dns.custom.isEmpty
        Group {
            SwitchRow(title: t("blocking.ads"), place: 0, count: 3, isOn: bind(\.ads))
            SwitchRow(title: t("blocking.trackers"), place: 1, count: 3, isOn: bind(\.trackers))
            SwitchRow(title: t("blocking.malware"), place: 2, count: 3, isOn: bind(\.malware))
        }
        .disabled(hasOwn)
        .opacity(hasOwn ? 0.45 : 1)
        Note(t("blocking.note"))
        Heading(words: t("blocking.custom"))
        Field(prompt: t("blocking.prompt"), text: $typed, keyboard: .numbersAndPunctuation, isWrong: isWrong, submit: save)
        if isWrong { Text(t("blocking.wrong")).font(.label1).foregroundStyle(palette[.error]).padding(8) }
        Note(t("blocking.custom.note"))
            .onAppear { typed = model.settings.dns.custom.joined(separator: ", ") }
            .onChange(of: typed) { isWrong = false }
        if typed != model.settings.dns.custom.joined(separator: ", ") {
            Button(t("save"), action: save).buttonStyle(MaterialButton(isWide: true)).transition(.opacity)
        }
    }

    private func bind(_ path: WritableKeyPath<DNSChoice, Bool>) -> Binding<Bool> {
        Binding { model.settings.dns[keyPath: path] } set: { isOn in model.change { $0.dns[keyPath: path] = isOn } }
    }

    private func save() {
        guard let addresses = DNSChoice.parse(typed) else {
            withAnimation(Motion.fast) { isWrong = true }
            return
        }
        model.change { $0.dns.custom = addresses }
        typed = addresses.joined(separator: ", ")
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

private struct ProtectionPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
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

private struct FilesPage: View {
    var stage: Stage
    @Environment(AppModel.self) private var model
    @State private var isAsking = false

    var body: some View {
        ImportButton(words: t(model.imported == nil ? "import.choose" : "import.more"))
        Note(t("files.note"))
        HowTo()
        Heading(words: t("files.delete"))
        Note(t("files.delete.note"))
        if isAsking {
            VStack(spacing: 10) {
                Text(t("files.delete.sure")).font(.title2).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                Button(t("files.delete.yes")) {
                    Task {
                        await model.deleteAll()
                        if model.trouble == nil { stage.close() }
                    }
                }
                .buttonStyle(MaterialButton(kind: .danger, isWide: true))
                Button(t("cancel")) { withAnimation(Motion.spatial) { isAsking = false } }.buttonStyle(MaterialButton(kind: .text, isWide: true))
            }
            .padding(12)
            .card()
            .transition(.opacity)
        } else {
            Button(t("files.delete")) { withAnimation(Motion.spatial) { isAsking = true } }
                .buttonStyle(MaterialButton(kind: .danger, isWide: true))
        }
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
