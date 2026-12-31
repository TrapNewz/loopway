import LoopwayCore
import SwiftUI

struct DNSPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let way = model.settings.mode.way
        if way != .loopback { DNSState() } else { Note(t("dns.loopback.note")) }
        Group {
            // Without a VPN there is no other DNS to go back to.
            if way != .dns {
                SwitchRow(
                    title: t("dns.override"), text: t("dns.override.text"),
                    isOn: Binding { model.settings.dns.isOverriding } set: { model.overrideDNS($0) }
                )
                .accessibilityIdentifier("dns.override")
                .padding(.top, 9)
            }
            if way == .dns || model.settings.dns.isOverriding {
                DNSServers()
            } else if model.imported?.identities.contains(where: \.hasFilters) ?? true {
                // Only some providers have a DNS that filters. Elsewhere these would do nothing.
                Filters()
            }
        }
        .disabled(way == .loopback)
        .opacity(way == .loopback ? 0.45 : 1)
    }
}

/// What the VPN provider's own DNS leaves out.
private struct Filters: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Heading(words: t("blocking.title"))
        SwitchRow(title: t("blocking.ads"), place: 0, count: 3, isOn: bind(\.ads))
        SwitchRow(title: t("blocking.trackers"), place: 1, count: 3, isOn: bind(\.trackers))
        SwitchRow(title: t("blocking.malware"), place: 2, count: 3, isOn: bind(\.malware))
        Note(t("blocking.note"))
    }

    private func bind(_ path: WritableKeyPath<DNSChoice, Bool>) -> Binding<Bool> {
        Binding { model.settings.dns[keyPath: path] } set: { isOn in model.change { $0.dns[keyPath: path] = isOn } }
    }
}

// MARK: Which answers now

/// Who answers, and whether it works.
private struct DNSState: View {
    @Environment(AppModel.self) private var model

    /// Looked at again when one of these changes.
    private struct Moment: Hashable {
        var phase: AppModel.Phase
        var dns: DNSChoice
    }

    var body: some View {
        Group {
            if model.dnsFails {
                DNSProblem()
            } else {
                StateCard(icon: icon, isGood: isGood, title: Sentences.dns(model), text: text) {
                    if model.phase == .connected {
                        RefreshButton(words: t("dns.check"), isTurning: model.dns.state == .checking) { await model.dns.check() }
                    }
                }
            }
        }
        .animation(Motion.spatial, value: model.dns.state)
        .task(id: Moment(phase: model.phase, dns: model.settings.dns)) {
            // After a change the server from before still answers for a moment, and would count as
            // the new one. The model looks by itself then, so this is only for when nobody did.
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled, model.phase == .connected, model.dns.state == .unknown { await model.dns.check() }
        }
    }

    private var isGood: Bool { if case .works = model.dns.state { true } else { false } }

    private var icon: String { isGood ? "checkmark" : "network" }

    private var text: String {
        guard model.phase == .connected else { return t("dns.unknown") }
        return switch model.dns.state {
        case .works(let milliseconds): t("dns.works", milliseconds)
        case .unknown, .checking, .fails: t("dns.checking")
        // Not knowing isn't a no, and it isn't "wait a moment" either.
        case .unclear: t("nextdns.usage.unclear")
        }
    }
}

/// Without names there is no internet, so this is on Home as well, with a way back.
struct DNSProblem: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label(t("dns.fails", name), systemImage: "exclamationmark.triangle.fill").font(.title2)
                Text(t(canGoBack ? "dns.fails.text" : model.settings.mode.hasVPN ? "dns.fails.vpn" : "dns.fails.alone")).font(.label1).lineSpacing(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if canGoBack {
                Button(t("dns.back")) { model.overrideDNS(false) }
                    .buttonStyle(MaterialButton(isWide: true))
                    .accessibilityIdentifier("dns.back")
            }
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(palette[.onErrorContainer])
        .padding(16)
        .card(tone: .errorContainer)
        .transition(.opacity)
        .onAppear { AccessibilityNotification.Announcement(t("dns.fails", name)).post() }
    }

    /// With the override on but nothing chosen, it is the VPN's own already.
    private var canGoBack: Bool { model.settings.mode.hasVPN && model.ownDNS != nil }
    private var name: String { model.ownDNS == nil ? t("dns.vpn.inside") : Sentences.dns(model) }
}

extension AppModel {
    /// Not with the loopback alone: then the iPhone's own DNS answers.
    var dnsFails: Bool { settings.mode.way != .loopback && phase == .connected && dns.state == .fails }
}

extension Sentences {
    /// Whose DNS is set right now.
    static func dns(_ model: AppModel) -> String {
        switch model.ownDNS {
        case nil: t("dns.vpn")
        case .nextDNS: "NextDNS"
        case .known(let known): name(known)
        case .typed(let typed): name(typed)
        }
    }

    static func name(_ known: KnownDNS) -> String {
        switch known {
        case .cloudflare: "Cloudflare"
        case .quad9: "Quad9"
        case .adguard: "AdGuard"
        case .google: "Google"
        }
    }

    /// Short, for a title.
    static func name(_ typed: TypedDNS) -> String {
        switch typed.kind {
        case .plain: typed.addresses.joined(separator: ", ")
        case .https(let url): url.host() ?? url.absoluteString
        case .tls(let host): host
        }
    }

    /// As it was typed.
    static func text(_ typed: TypedDNS) -> String {
        switch typed.kind {
        case .plain: typed.addresses.joined(separator: ", ")
        case .https(let url): url.absoluteString
        case .tls(let host): "tls://" + host
        }
    }
}

// MARK: Which one to use instead

private struct DNSServers: View {
    @Environment(AppModel.self) private var model
    /// Opened, but nothing is chosen there yet: these two need a word from the user first.
    @State private var opened: Pick?

    private enum Pick: Hashable {
        case nextDNS, known(KnownDNS), own

        static let all: [Pick] = [.nextDNS, .known(.cloudflare), .known(.quad9), .known(.adguard), .known(.google), .own]
    }

    /// A choice, or the part that opens below it. Both belong to one group of cards.
    private enum Row: Hashable { case pick(Pick), detail(Pick) }

    var body: some View {
        Heading(words: t(model.settings.mode.way == .dns ? "dns.choose.alone" : "dns.choose"))
            .onAppear {
                #if targetEnvironment(simulator)
                    // For pictures of the fields: `-open own`.
                    switch UserDefaults.standard.string(forKey: "open") {
                    case "own": opened = .own
                    case "nextdns": opened = .nextDNS
                    default: break
                    }
                #endif
            }
        ForEach(rows.indexed, id: \.element) { place, row in
            switch row {
            case .pick(let pick): card(pick, place)
            case .detail(let pick): detail(pick).padding(14).card(place, of: rows.count).transition(.opacity)
            }
        }
        if isEncrypted {
            DNSWays()
            // Without a VPN iOS isn't told how lookups travel: Loopway encrypts them itself.
            if model.settings.mode.hasVPN { Note(t("dns.siri")) }
        }
    }

    private var rows: [Row] {
        Pick.all.flatMap { pick -> [Row] in pick == current && hasDetail(pick) ? [.pick(pick), .detail(pick)] : [.pick(pick)] }
    }

    private var current: Pick? { opened ?? chosen }

    private var chosen: Pick? {
        switch model.ownDNS {
        case nil: nil
        case .nextDNS: .nextDNS
        case .known(let known): .known(known)
        case .typed: .own
        }
    }

    private func hasDetail(_ pick: Pick) -> Bool {
        switch pick {
        case .nextDNS, .own: true
        case .known: false
        }
    }

    private var isEncrypted: Bool {
        switch model.ownDNS {
        case nil: false
        case .typed(let typed): typed.kind != .plain
        case .nextDNS, .known: true
        }
    }

    private func card(_ pick: Pick, _ place: Int) -> some View {
        ChoiceCard(title: title(pick), text: text(pick), isOn: current == pick, place: place, count: rows.count) { choose(pick) }
            .accessibilityIdentifier(id(pick))
    }

    @ViewBuilder private func detail(_ pick: Pick) -> some View {
        switch pick {
        case .nextDNS: NextDNSProfile(done: shut)
        case .own: OwnDNS(done: shut)
        case .known: EmptyView()
        }
    }

    private func title(_ pick: Pick) -> String {
        switch pick {
        case .nextDNS: "NextDNS"
        case .known(let known): Sentences.name(known)
        case .own: t("dns.own")
        }
    }

    private func text(_ pick: Pick) -> String {
        switch pick {
        case .nextDNS: t("dns.nextdns.text")
        case .known(let known): t("dns.\(known.rawValue).text")
        case .own: t("dns.own.text")
        }
    }

    private func id(_ pick: Pick) -> String {
        switch pick {
        case .nextDNS: "dns.nextdns"
        case .known(let known): "dns.\(known.rawValue)"
        case .own: "dns.own"
        }
    }

    private func choose(_ pick: Pick) {
        switch pick {
        case .known(let known):
            shut()
            model.chooseDNS(.known(known))
        case .nextDNS:
            // With an account the profile is known, so one tap is enough.
            guard chosen != .nextDNS, let resolver = model.nextDNS.resolver else { return open(pick) }
            shut()
            model.chooseDNS(.nextDNS(resolver))
        case .own: open(pick)
        }
    }

    private func shut() { withAnimation(Motion.spatial) { opened = nil } }

    private func open(_ pick: Pick) { withAnimation(Motion.spatial) { opened = pick == chosen ? nil : pick } }
}

/// How lookups travel, for the encrypted ones.
private struct DNSWays: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // A typed address says the way itself.
        if canChoose {
            Heading(words: t("dns.way"))
            Flow {
                ForEach(DNSWay.allCases, id: \.self) { way in
                    Chip(words: t("dns.way.\(way.rawValue)"), isOn: current == way) { model.chooseDNSWay(way) }
                        .accessibilityIdentifier("dns.way.\(way.rawValue)")
                }
            }
            .padding(.bottom, 6)
        }
    }

    private var current: DNSWay { model.settings.dns.way ?? .https }

    private var canChoose: Bool {
        switch model.ownDNS {
        case .nextDNS, .known: true
        case .typed, nil: false
        }
    }
}

/// Which NextDNS profile: one of the account, or one that was typed.
private struct NextDNSProfile: View {
    var done: () -> Void
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var isWrong = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.nextDNS.profiles.isEmpty { field } else { profiles }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { typed = used ?? "" }
    }

    /// The one lookups go to, if it is NextDNS.
    private var used: String? {
        guard case .nextDNS(let resolver) = model.settings.dns.chosen else { return nil }
        return resolver.profile
    }

    private var profiles: some View {
        Flow {
            ForEach(model.nextDNS.profiles) { profile in
                Chip(words: profile.name ?? profile.id, isOn: used?.lowercased() == profile.id.lowercased()) { use(profile.id) }
            }
        }
    }

    @ViewBuilder private var field: some View {
        Field(prompt: t("dns.profile"), text: $typed, keyboard: .asciiCapable, isWrong: isWrong, submit: save)
            .onChange(of: typed) { isWrong = false }
        if isWrong { FieldProblem(t("dns.profile.wrong")) }
        if typed != used ?? "" {
            Button(t("save"), action: save).buttonStyle(MaterialButton(isWide: true)).transition(.opacity)
        }
        Note(t("dns.profile.note"))
    }

    private func save() { use(typed.trimmingCharacters(in: .whitespaces)) }

    private func use(_ profile: String) {
        guard let resolver = NextDNS.Resolver(profile: profile) else {
            withAnimation(Motion.fast) { isWrong = true }
            return
        }
        typed = profile
        // The dashboard shows the one that is used.
        if model.nextDNS.hasKey { model.chooseNextDNS(profile: profile) }
        model.chooseDNS(.nextDNS(resolver))
        done()
    }
}

/// A server of the user's own.
private struct OwnDNS: View {
    var done: () -> Void
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var problem: TypedServer.Problem?
    @State private var isLooking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Field(prompt: t("dns.own.prompt"), text: $typed, keyboard: .URL, isWrong: problem != nil, submit: save)
                .onChange(of: typed) { problem = nil }
            if let problem { FieldProblem(t(problem == .unreadable ? "dns.own.wrong" : "dns.own.unknown")) }
            if typed != used {
                Button(t(isLooking ? "dns.own.looking" : "save"), action: save)
                    .buttonStyle(MaterialButton(isWide: true))
                    .disabled(isLooking || typed.isEmpty)
                    .transition(.opacity)
            }
            Note(t("dns.own.note"))
        }
        .onAppear { typed = used }
    }

    private var used: String {
        guard case .typed(let server) = model.settings.dns.chosen else { return "" }
        return Sentences.text(server)
    }

    private func save() {
        guard !isLooking, !typed.isEmpty else { return }
        let (asked, before) = (typed, model.settings.dns)
        isLooking = true
        Task {
            defer { isLooking = false }
            do throws(TypedServer.Problem) {
                let server = try await TypedServer.read(asked)
                // It can take seconds. Whoever picked or typed another one meanwhile must not get
                // this one after all.
                guard typed == asked, model.settings.dns == before else { return }
                model.chooseDNS(.typed(server))
                typed = Sentences.text(server)
                done()
            } catch {
                guard typed == asked else { return }
                withAnimation(Motion.fast) { problem = error }
            }
        }
    }
}

/// Turns typed text into a server, and says in one of two ways why it can't.
@MainActor
private enum TypedServer {
    enum Problem: Error { case unreadable, unknown }

    static func read(_ text: String) async throws(Problem) -> TypedDNS {
        do { return try await DNSLookup.server(text) } catch { throw error == .wrong ? .unreadable : .unknown }
    }
}
