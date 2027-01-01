import Foundation
import LoopwayCore
import Network
import SwiftUI

@MainActor @Observable
final class AppModel {
    /// What the screens show.
    enum Phase { case off, connecting, waiting, connected }

    let look = Look()
    let nextDNS = NextDNSModel()
    let dns = DNSWatch()
    private let shelf = Shelf()
    private let tunnel: any Tunnel
    private let locator: any Locating
    private let post: any Posting

    /// Every file that is here.
    private(set) var library = Library() { didSet { count() } }
    /// Who uses which of them, and how.
    private(set) var profiles = Profiles() { didSet { if profiles.all.map(\.files) != oldValue.all.map(\.files) || profiles.all.map(\.id) != oldValue.all.map(\.id) { count() } } }
    /// How many servers each has. Two files can have the same ones.
    private(set) var counts: [String: Int] = [:]
    /// The servers of the profile in use. Everything but the list of files is about these.
    private(set) var imported: Import?
    private(set) var facts: [String: ServerFacts] = [:]
    private var factsDate: Date?
    /// The same servers, sorted into cities once instead of at every look. Without `unplaced`.
    private(set) var cities: [City] = []
    /// Servers whose place nobody knows, by name. There can be hundreds.
    private(set) var unplaced: [City] = []
    private var byID: [String: Server] = [:]

    private(set) var phase = Phase.off { didSet { if phase != oldValue { checkNames() } } }
    private(set) var status: Status?
    private(set) var isInstalled = false
    private(set) var latencies: [String: Double] = [:]
    private var measured = Date.distantPast
    private(set) var isMeasuring = false
    /// Counts up when all numbers are thrown away. Answers that were on their way don't count.
    private var era = 0
    private(set) var log: [LogLine] = []

    var trouble: Trouble?
    /// The result of an import, good or bad. This one goes away by itself.
    var notice: Notice?
    /// The same, for the page with the files. It stays until that page was closed.
    var result: Notice?
    /// Counts up with every result. The same file can fail twice for the same reason.
    private(set) var told = 0
    /// How many imports run: a file may be shared from another app while one is read.
    private var reading = 0
    var isReading: Bool { reading > 0 }

    var hasStarted: Bool { didSet { shelf.save(hasStarted, "started") } }
    private(set) var choice: Choice
    private(set) var settings: TunnelSettings
    private(set) var auto: AutoConnect
    private(set) var favourites: [String]
    private(set) var language: Words.Language
    private var seed: UInt64

    struct City: Identifiable, Equatable {
        var id: String
        var country: String
        var servers: [Server]

        var isUnplaced: Bool { country == Server.unknownPlace }
    }

    /// What a file's servers want to know, before or after they were asked.
    struct LoginQuestion: Identifiable, Equatable {
        var file: String?
        var wantsLogin = true
        var wantsKeyPassword = false
        var user = ""
        /// A server said no to what is there.
        var isRefused = false
        /// The VPN was wanted, and goes on after the answer.
        var connects = false
        /// Chosen once the answer is there, while the VPN still runs with another one.
        var choice: Choice?
        /// The same for a profile.
        var profile: String?

        /// The same question with more to do afterwards stays open, with what was typed.
        var id: String { "\(file ?? "") \(isRefused)" }
    }
    /// The screen takes it from here.
    var asksLogin: LoginQuestion?
    private var hasToldRefused = false

    enum Notice: Equatable {
        /// `other` is what the file was, if another kind was asked for.
        /// `profile` is the one that has the files, if another one is in use.
        case imported(servers: Int, left: [Import.Left], other: Import.Kind?, loopback: Bool = false, profile: String? = nil)
        case failed(Import.Problem)
        case unreadable
    }

    init() {
        choice = Choice(text: shelf.load("choice", "")) ?? .smart
        settings = shelf.load("settings", TunnelSettings())
        auto = shelf.load("auto", AutoConnect())
        favourites = shelf.load("favourites", [])
        hasStarted = shelf.load("started", false)
        seed = shelf.load("seed", UInt64.random(in: 1...UInt64.max))
        let spoken = Words.Language(rawValue: shelf.load("language", "")) ?? .system
        language = spoken
        Words.use(spoken)
        #if targetEnvironment(simulator)
            tunnel = DemoTunnel()
            locator = DemoLocator()
            post = DemoPostman()
        #else
            tunnel = RealTunnel()
            locator = Locator()
            post = Postman.shared
        #endif
        newsLanguage = shelf.load("news", String?.none)
        usesLocation = shelf.load("location", true)
        showsNextDNSTab = shelf.load("nextdns.tab", true)
        hasAskedPlace = shelf.load("asked", false)
        owes = shelf.load("owes", false)
        tookInternet = shelf.load("internet", Bool?.none)
        tookVPN = shelf.load("vpn", Bool?.none)
        shelf.save(seed, "seed")
        if !loadServers() { loadProfiles(isComplete: false) }
        // The iPhone may speak another language than last time.
        if tellsNews, newsLanguage != Words.code { setNews(true) }
        if usesLocation { position = PlaceFile.load() } else { try? PlaceFile.delete() }
        tellPlace()
        nextDNS.note = { [weak self] in self?.tunnel.note($0, isError: false) }
        nextDNS.used = { [weak self] in
            guard let self, usesNextDNS, case .nextDNS(let resolver) = settings.dns.chosen else { return nil }
            return resolver.profile
        }
        dns.tunnelWorks = { [weak self] in
            guard let self, case .works = await VPNCheck.run(settings, identityInUse, among: imported?.identities ?? []) else { return false }
            return true
        }
        tunnel.changed = { [weak self] in self?.tunnelChanged() }
        post.opened = { [weak self] in self?.openedCity = $0 }
        #if targetEnvironment(simulator)
            pose()
        #endif
    }

    // MARK: Life

    /// Runs as long as the app is in front.
    func live() async {
        await tunnel.load()
        loadAgain()
        checkPlace()
        await checkNews()
        // Beside the rest: both can take many seconds, and someone may connect meanwhile.
        let quiet = Task {
            // Not `phase`: right after the start of the app that is "off", even if the VPN runs.
            if tunnel.state == .off { await measure() }
            await refreshFacts()
        }
        defer { quiet.cancel() }
        while !Task.isCancelled {
            await look(atLog: false)
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func tunnelChanged() {
        isInstalled = tunnel.isInstalled
        Task { await look(atLog: false) }
    }

    /// From the tap on connect until the tap on disconnect.
    private var wasWanted = false
    private var isLooking = false
    private var silentSince: Date?
    /// iOS needs a moment after the start before it says anything but "off".
    private var hasBegun = false
    private var wantedAt = Date.distantPast
    private var isExpected: Bool { wasWanted && !hasBegun && Date.now.timeIntervalSince(wantedAt) < 5 }
    /// While the app starts or removes the VPN, iOS may still say "off" or report an end that
    /// was wanted. A number, because one of these can begin before another has ended.
    private var busy = 0
    private var isBusy: Bool { busy > 0 }

    /// Asks the tunnel how it is. iOS only knows whether the extension runs, which is not the
    /// same as being connected.
    private func look(atLog: Bool) async {
        // One at a time: an old answer must not overwrite a newer one.
        guard !isLooking else { return }
        isLooking = true
        defer { isLooking = false }
        let (mine, known, isOwed) = (era, changes, owes)
        var answer: Status?
        if tunnel.state != .off, case .status(let status) = await tunnel.send(.status) { answer = status }
        // Asked again, because it may have ended while the question was on its way.
        var state = tunnel.state
        if state == .on || state == .starting { hasBegun = true } else { answer = nil }
        if state == .on, answer == nil {
            await tryLoopback()
            await tryVPN()
            // That took a while.
            state = tunnel.state
        } else { (loopback, loopbackReason, loopbackTried, vpn, vpnReason, vpnTried) = (nil, "", .distantPast, nil, "", .distantPast) }
        // The VPN was chosen, but there is no file, and iOS started what was chosen before. "Connected"
        // would say that this is the VPN.
        if let answer, !answer.mode.hasVPN, !canConnect, !isBusy {
            wasWanted = false
            return await tunnel.stop()
        }
        let new: Phase
        switch state {
        case .off, .stopping: new = phase == .connecting && (isBusy || isExpected) ? .connecting : .off
        case .starting: new = .connecting
        case .on:
            switch answer?.phase {
            case .connected: new = .connected
            case .offline: new = .waiting
            // Without an answer the loopback alone can still be judged: it was just tried.
            case nil where settings.mode.way == .loopback && loopback != nil: new = .connected
            // And so can the VPN, and our own DNS.
            case nil where settings.mode.way != .loopback && vpn != nil: new = .connected
            default: new = .connecting
            }
        }
        // As long as it doesn't know the newest, its numbers may be about the servers of another profile.
        if let answer, !answer.latencies.isEmpty, mine == era, !isOwed { latencies.merge(answer.latencies) { _, new in new } }
        answer = ours(answer)
        if new != phase || answer != status {
            // The VPN may go to another server between two looks.
            let isElsewhere = new == phase && answer?.server != status?.server
            withAnimation(new == phase ? Motion.spatial : Motion.slow) { (phase, status) = (new, answer) }
            if isElsewhere { checkNames() }
        }
        // Something changed that the VPN part hasn't heard of, maybe because iOS started it alone.
        // Without the servers there is nothing to tell: it has to go on with its own.
        if answer != nil, owes, deliveries == 0, !isBusy, canConnect {
            if isStartedWrong { startAgain() } else { deliver(isAgain: true) }
        }
        // It runs, but says nothing. Turning forever would only hide that.
        if state == .on, answer == nil, new != .connected { silentSince = silentSince ?? .now } else { silentSince = nil }
        if let since = silentSince, Date.now.timeIntervalSince(since) > 15, isQuiet {
            silentSince = nil
            trouble = .silent
        }
        // Going from server to server forever would hide that something is wrong with all.
        if let answer {
            if answer.unanswered < 3 { hasToldNobody = false } else if !hasToldNobody, isQuiet, wasWanted {
                hasToldNobody = true
                trouble = .nobody
            }
        }
        // Before someone types something else nobody tries again. Said also if iOS started it alone. Not
        // while something newer is on its way to the VPN part: this is about what was there before.
        if let answer {
            if answer.isRefused != true { hasToldRefused = false } else if !hasToldRefused, isQuiet, !isBusy, !owes, deliveries == 0, known == changes {
                hasToldRefused = true
                askAgain()
            }
        }
        // It was wanted, and ended by itself.
        if state == .off, wasWanted, !isBusy, !isExpected {
            wasWanted = false
            if let problem = await tunnel.lastProblem() { trouble = .notStarted(problem) }
        }
        // Always, not only while someone looks: when it went wrong, the VPN part is gone and
        // can't be asked anymore. Every start of it counts from one again.
        // Asked even if there was no word about the state: that is when the log is needed most.
        if state == .off {
            lastLine = 0
        } else if case .log(let lines) = await tunnel.send(.log(after: lastLine)), let last = lines.last {
            lastLine = last.id
            tunnelLog += lines
            LogBook.shorten(&tunnelLog, to: 600)
        }
        if atLog { mixLog() }
    }

    /// Without a server that isn't in the profile in use. It was changed a moment ago, or while the VPN was
    /// off, and nobody knows what that ID stands for.
    private func ours(_ status: Status?) -> Status? {
        guard var status, let id = status.server, imported != nil, server(id) == nil else { return status }
        status.server = nil
        return status
    }

    /// Both sides in one, by time, with numbers of their own.
    private func mixLog() {
        let all = (tunnel.log.after(0) + tunnelLog).sorted { $0.date < $1.date }.enumerated()
            .map { LogLine(id: $0, date: $1.date, text: $1.text, isError: $1.isError) }
        if all != log { log = all }
    }

    private var tunnelLog: [LogLine] = []
    private var lastLine = 0

    /// Milliseconds, if the app reached itself through the loopback.
    private var loopback: Int?
    private var loopbackReason = ""
    private var loopbackTried = Date.distantPast

    /// When the VPN part says nothing: until it works, because the first try may be too early.
    private func tryLoopback() async {
        guard loopback == nil, settings.mode.hasLoopback, Date.now.timeIntervalSince(loopbackTried) > 3 else { return }
        switch await LoopbackCheck.run() {
        case .works(let milliseconds):
            loopback = milliseconds
            tunnel.note("Tried the loopback myself: it works, \(milliseconds) ms", isError: false)
        case .failed(let why):
            if why != loopbackReason { tunnel.note("Tried the loopback myself: \(why)", isError: true) }
            loopbackReason = why
        }
        loopbackTried = .now
    }

    private var hasToldNobody = false
    /// Nothing lies on the screen that would hide what comes next, or be pushed away by it.
    private var isQuiet: Bool { trouble == nil && asksLogin == nil && edits == nil }
    private var vpn: Int?
    private var vpnReason = ""
    private var vpnTried = Date.distantPast

    /// Again and again while the VPN part says nothing: it may connect later, or stop.
    private func tryVPN() async {
        guard settings.mode.way != .loopback, Date.now.timeIntervalSince(vpnTried) > (vpn == nil ? 3 : 15) else { return }
        let old = (vpn == nil, vpnReason)
        switch await VPNCheck.run(settings, identityInUse, among: imported?.identities ?? []) {
        case .works(let milliseconds): (vpn, vpnReason) = (milliseconds, "it works, \(milliseconds) ms")
        case .failed(let why): (vpn, vpnReason) = (nil, why)
        }
        if vpn == nil ? old.1 != vpnReason : old.0 { tunnel.note("Tried the \(settings.mode.hasVPN ? "VPN" : "tunnel") myself: \(vpnReason)", isError: vpn == nil) }
        vpnTried = .now
    }

    func followLog() async {
        while !Task.isCancelled {
            // One look can take long when nobody answers. What the app wrote is shown anyway.
            mixLog()
            await look(atLog: true)
            try? await Task.sleep(for: .seconds(1))
        }
    }

    // MARK: Connecting

    /// The one that belongs to the server the VPN part named last.
    private var identityInUse: Identity? {
        let named = status?.server.flatMap { server($0) }
        return named.flatMap { imported?.identity(of: $0) } ?? imported?.identities.first
    }

    var canConnect: Bool { imported != nil || !settings.mode.hasVPN }

    private var payload: Payload {
        // Numbers from another place would choose the wrong city.
        let fresh = Date.now.timeIntervalSince(measured) < 120 ? latencies : [:]
        return Payload(
            identities: imported?.identities ?? [], servers: imported?.servers ?? [], facts: facts, settings: settings, choice: choice,
            latencies: fresh, seed: seed, position: usesLocation ? position : nil, news: newsLanguage)
    }

    // MARK: News about the server

    /// Whether the VPN part tells when it changes the server by itself.
    var tellsNews: Bool { newsLanguage != nil }
    /// The language it was told to write in, or nothing if nobody wants to hear of it.
    private var newsLanguage: String? { didSet { shelf.save(newsLanguage, "news") } }
    /// False if it was forbidden in the iPhone's settings. Then iOS shows nothing.
    private(set) var mayPost = true
    /// The city of a notification that was tapped. The screens take it from here.
    var openedCity: String?

    private var isAskingNews = false

    /// iOS is asked here, and nowhere else.
    func tellNews(_ isOn: Bool) async {
        // One question at a time: the answer to a second tap could come after it was turned off again.
        guard isOn != tellsNews, !isAskingNews, !isDeleting else { return }
        if isOn {
            let mine = deletions
            isAskingNews = true
            let permission = await post.ask()
            isAskingNews = false
            guard mine == deletions else { return }
            withAnimation(Motion.color) { mayPost = permission != .denied }
            guard permission == .allowed else { return }
        } else { post.clear() }
        setNews(isOn)
    }

    private func setNews(_ isOn: Bool) {
        withAnimation(Motion.spatial) { newsLanguage = isOn ? Words.code : nil }
        pass()
    }

    /// When the app comes to the front. It can be allowed or forbidden in the iPhone's settings at any time.
    private func checkNews() async {
        let permission = await post.permission()
        mayPost = permission != .denied
        // The switch came with a backup, but this iPhone was never asked. Nothing would come.
        if permission == .unasked, tellsNews, !isAskingNews { setNews(false) }
        // While the app is open no new one comes, so what stands there would soon be wrong.
        post.clear()
    }

    func toggle() {
        Task {
            if phase == .off { return await connect() }
            // Also if it is only off for a moment, to start again.
            restarts += 1
            wasWanted = false
            ending += 1
            await tunnel.stop()
            ending -= 1
        }
    }

    /// Turned off by the user, and iOS still has to hear of it.
    private var ending = 0

    private var isStarting = false

    func connect() async {
        guard canConnect, !isDeleting, !isStarting else { return }
        if let file = fileWithoutLogin() { return askLogin(file: file.name, connects: true) }
        (isStarting, busy, hasToldRefused) = (true, busy + 1, false)
        defer { (isStarting, busy) = (false, busy - 1) }
        (wasWanted, hasBegun, wantedAt) = (true, false, .now)
        withAnimation(Motion.slow) { phase = .connecting }
        // iOS asks about the VPN the first time. Its two questions shouldn't lie on each other.
        let asksLater = !isInstalled
        if !asksLater { await waitForPlace() }
        // Someone may have tapped again meanwhile.
        guard wasWanted else { return withAnimation(Motion.slow) { phase = .off } }
        wantedAt = .now
        let (mine, payload) = (changes, payload)
        do { try await tunnel.start(payload, auto) } catch {
            wasWanted = false
            withAnimation(Motion.slow) { phase = .off }
            trouble = error as? Trouble ?? .other(error.localizedDescription)
            return
        }
        // Turned off while iOS was still saving: then there was nothing to stop yet.
        guard wasWanted else { return await tunnel.stop() }
        wantedAt = .now
        (tookInternet, tookVPN) = (payload.takesInternet, payload.settings.mode.hasVPN)
        if mine == changes { owes = false }
        if asksLater { Task { await waitForPlace() } }
    }

    // MARK: What a file's servers want to know

    /// The file of a server that would be taken for this choice, if all of those still want a login.
    /// Nothing if there is someone to connect to.
    private func fileWithoutLogin(for new: Choice? = nil) -> (name: String?, Void)? { fileWithoutLogin(imported, settings, new ?? choice) }

    private func fileWithoutLogin(_ servers: Import?, _ settings: TunnelSettings, _ choice: Choice) -> (name: String?, Void)? {
        guard let servers, settings.mode.hasVPN else { return nil }
        let payload = Payload(identities: servers.identities, servers: servers.servers, settings: settings, choice: choice)
        guard Selection(servers: payload.usable).queue(for: choice, latencies: [:]).isEmpty else { return nil }
        let all = Selection(servers: servers.servers).queue(for: choice, latencies: [:])
        guard let wanted = all.first(where: { servers.identity(of: $0.server)?.openVPN?.needsLogin == true }) else { return nil }
        return (wanted.server.file, ())
    }

    /// Whether the VPN could go on without this file, and with which profile.
    func goesOn(without file: String?) -> Profile? {
        var (library, profiles) = (library, profiles)
        library.remove(file)
        profiles.keepOnly(library.names)
        let left = library.content(of: profiles.current.files)
        return left?.servers.contains { left?.identity(of: $0)?.openVPN?.needsLogin != true } == true ? profiles.current : nil
    }

    func askLogin(file: String?, isRefused: Bool = false, connects: Bool = false, choice: Choice? = nil, profile: String? = nil) {
        guard let about = library[file]?.openVPN(ofFile: file) else { return }
        asksLogin = LoginQuestion(
            file: file, wantsLogin: about.wantsLogin, wantsKeyPassword: about.wantsKeyPassword, user: about.login?.user ?? "", isRefused: isRefused,
            connects: connects, choice: choice, profile: profile)
    }

    /// True while the VPN is on, but no server takes what was typed.
    var isRefused: Bool { phase != .off && status?.isRefused == true }

    /// A server said no. Also from Home, for whoever closed the question.
    func askAgain() {
        let refusing = status?.server.flatMap { server($0) }
        // Some files want nothing that could be typed again.
        guard let refusing, let about = imported?.identity(of: refusing)?.openVPN, about.wantsLogin || about.wantsKeyPassword else { return trouble = .turnedAway }
        askLogin(file: refusing.file, isRefused: true, connects: true)
    }

    func answer(_ question: LoginQuestion, with login: OpenVPN.Login) {
        // It may have been removed meanwhile.
        guard !isDeleting, library[question.file]?.openVPN(ofFile: question.file) != nil else { return }
        let (old, new) = (library, library.with(login, forFile: question.file))
        guard store(new) else { return }
        // Another no is told again.
        hasToldRefused = false
        if let profile = question.profile { use(profile: profile) }
        if let choice = question.choice { choose(choice) }
        guard question.connects else { return }
        if phase == .off { Task { await connect() } } else if isRefused, new == old {
            // The same once more, maybe because the account works again. That is nothing new to the VPN
            // part, and it wouldn't try.
            startAgain()
        }
    }

    private var isAsking = false

    /// The question iOS asks once. A second tap would add a second VPN.
    func allow() async {
        guard !isAsking, !isDeleting else { return }
        isAsking = true
        defer { isAsking = false }
        do { try await tunnel.install(settings, auto) } catch {
            trouble = error as? Trouble ?? .other(error.localizedDescription)
        }
    }

    func choose(_ new: Choice) {
        // The VPN would leave a server that works for one that can't. So first the question, and
        // without an answer all stays as it is.
        if phase != .off, let file = fileWithoutLogin(for: new) { return askLogin(file: file.name, connects: true, choice: new) }
        let old = payload.cutsOff
        withAnimation(Motion.spatial) { choice = new }
        remember()
        pass(cutOff: old)
    }

    // MARK: Profiles

    /// One that is being made or changed.
    struct ProfileDraft: Identifiable {
        var profile: Profile
        var isNew: Bool
        var id: String { profile.id }
    }
    /// The screen takes it from here.
    var edits: ProfileDraft?

    /// Nothing for a new one. It begins with the DNS and the loopback that are in use.
    func edit(_ id: String?) {
        if let id { edits = profiles[id].map { ProfileDraft(profile: $0, isNew: false) } } else {
            let files = library.files.count == 1 ? library.names : []
            edits = ProfileDraft(profile: Profile(files: files, mode: Mode(.vpn, hasLoopback: settings.mode.hasLoopback), dns: settings.dns), isNew: true)
        }
    }

    private func count() {
        counts = Dictionary(uniqueKeysWithValues: profiles.all.map { ($0.id, library.content(of: $0.files)?.servers.count ?? 0) })
    }

    /// What is in use, with the files it has and how it is used now.
    var profile: Profile { profiles.current }

    /// Everything that was imported. False if there is nothing, or if it can't be read right now.
    private func loadServers() -> Bool {
        guard let (library, facts, date) = shelf.loadServers() else { return false }
        (self.library, self.facts, factsDate) = (library, facts, date)
        loadProfiles(isComplete: true)
        showServers()
        if dropLostChoice() { pass() }
        return true
    }

    /// The Keychain may have been locked when the app started. Without a second look the next file
    /// would take the place of all that is there.
    private func loadAgain() {
        if library.isEmpty, !isDeleting, loadServers() { tellPlace() }
    }

    /// `isComplete` is false if there are no files, or if they can't be read right now.
    private func loadProfiles(isComplete: Bool) {
        let names = library.names
        if let saved = shelf.load("profiles", Profiles?.none) {
            profiles = saved
            // The app may have ended between the two. Files that nobody has wait on their page.
            if isComplete { profiles.keepOnly(names) }
            // Both are the same, unless an older version was here meanwhile. It knows no profiles, and
            // what was chosen there is the newest.
            if profiles.active != saved.active { (settings.mode, settings.dns, choice) = (profile.mode, profile.dns, profile.choice) }
        } else {
            profiles = Profiles(files: names, mode: settings.mode, dns: settings.dns, choice: choice)
        }
        // Without the files the next start finds them again.
        if isComplete || !profiles.current.isWaiting { remember() }
    }

    /// Everything that is chosen is kept in the profile in use.
    private func remember() {
        (profiles.current.mode, profiles.current.dns, profiles.current.choice) = (settings.mode, settings.dns, choice)
        shelf.save(profiles, "profiles")
        // Also where they were before there were profiles.
        shelf.save(settings, "settings")
        shelf.save(choice.text, "choice")
    }

    func use(profile id: String) {
        guard let new = profiles[id], id != profiles.active, !isDeleting else { return }
        // As for another server: first what is missing, and until then all stays as it is.
        if phase != .off {
            var wanted = settings
            wanted.mode = new.mode
            if let file = fileWithoutLogin(library.content(of: new.files), wanted, new.choice) { return askLogin(file: file.name, connects: true, profile: id) }
        }
        var all = profiles
        all.use(id)
        adopt(all)
    }

    /// The same as using the profile that has only this file.
    func use(file: String?) {
        guard !isDeleting else { return }
        var all = profiles
        let wanted = all.profile(for: [file])
        guard wanted.id != profiles.active else { return }
        // Kept also if the question for a login comes first.
        withAnimation(Motion.spatial) { profiles = all }
        shelf.save(profiles, "profiles")
        use(profile: wanted.id)
    }

    /// Saves one, new or changed. A new one is used at once.
    func save(_ new: Profile) {
        guard !isDeleting else { return }
        var (all, new) = (profiles, new)
        // Meanwhile a file may have been removed.
        new.files = new.files.filter(library.names.contains)
        let isNew = all[new.id] == nil
        all.put(new)
        if new.id == all.active { return adopt(all) }
        withAnimation(Motion.spatial) { profiles = all }
        shelf.save(profiles, "profiles")
        if isNew { use(profile: new.id) }
    }

    func remove(profile id: String) {
        guard !isDeleting else { return }
        var all = profiles
        all.remove(id)
        guard all.active == profiles.active else { return adopt(all) }
        withAnimation(Motion.spatial) { profiles = all }
        shelf.save(profiles, "profiles")
    }

    /// The one that would be used if this one were gone.
    func next(after id: String) -> Profile {
        var all = profiles
        all.remove(id)
        return all.current
    }

    /// Another profile is in use, or the same with other files. The VPN part goes from one to the other by
    /// itself, and nothing gets out in between. Only what iOS decides at the start needs a new one.
    private func adopt(_ new: Profiles) {
        let (old, oldCut, oldServers) = (settings, payload.cutsOff, imported?.servers)
        withAnimation(Motion.spatial) {
            profiles = new
            (settings.mode, settings.dns, choice) = (profile.mode, profile.dns, profile.choice)
            showServers()
            status = ours(status)
        }
        dropLostChoice()
        remember()
        hasToldRefused = false
        // A city can be the same, but not who is there.
        let isOther = imported?.servers != oldServers
        if isOther { dropNumbers() }
        tellPlace()
        settingsChanged(from: old, isDeeper: payload.cutsOff != oldCut)
        guard isOther else { return }
        Task {
            await refreshFacts()
            await measure(isRefresh: phase == .off)
        }
    }

    func change(_ work: (inout TunnelSettings) -> Void) {
        let old = settings
        withAnimation(Motion.spatial) { work(&settings) }
        guard settings != old else { return }
        remember()
        // It was for a DNS or the loopback alone. All files together, as long as nobody picks some.
        if profile.isWaiting, !library.isEmpty {
            withAnimation(Motion.spatial) {
                profiles.current.files = library.names
                showServers()
            }
            remember()
            tellPlace()
        }
        settingsChanged(from: old)
    }

    private func settingsChanged(from old: TunnelSettings, isDeeper: Bool = false) {
        // Nobody looked while there was no VPN.
        if settings.mode.hasVPN, !old.mode.hasVPN {
            checkPlace()
            Task { await refreshFacts() }
        }
        if settings.dns != old.dns || settings.mode.way != old.mode.way {
            #if targetEnvironment(simulator)
                isNamesPosed = false
            #endif
            checkNames()
        }
        // These belong to the VPN as iOS keeps it, not to the running tunnel.
        let isDeeper = isDeeper || old.blocksWithoutVPN != settings.blocksWithoutVPN || old.allowsLocalNetwork != settings.allowsLocalNetwork || old.mode.hasVPN != settings.mode.hasVPN
        if isDeeper, isInstalled { startAgain() } else { pass() }
    }

    // MARK: DNS

    /// The switch "override": off means that the DNS of the VPN file answers. The choice is kept.
    func overrideDNS(_ isOn: Bool) { change { $0.dns.overrides = isOn } }

    /// Picks a server and turns the override on. Without a VPN there is nothing to override, so
    /// that only decides it if nobody did.
    func chooseDNS(_ server: DNSServer) {
        change {
            $0.dns.server = server
            if $0.mode.way == .vpn || $0.dns.overrides == nil { $0.dns.overrides = true }
        }
    }

    func chooseDNSWay(_ way: DNSWay) { change { $0.dns.way = way } }

    /// Who answers lookups, or nothing if that is left to the VPN or the iPhone.
    var ownDNS: DNSServer? {
        switch settings.mode.way {
        case .vpn: settings.dns.isOverriding ? settings.dns.chosen : nil
        case .dns: settings.dns.alone
        case .loopback: nil
        }
    }

    /// True while lookups are sent to NextDNS, whatever its answer is.
    var usesNextDNS: Bool { if case .nextDNS = ownDNS { true } else { false } }

    /// The profile whose numbers are shown. If NextDNS is in use, lookups go there as well.
    func chooseNextDNS(profile: String) {
        nextDNS.choose(profile: profile)
        // Also while the override is off: it would come back with the old one otherwise.
        guard case .nextDNS = settings.dns.chosen, let resolver = NextDNS.Resolver(profile: profile) else { return }
        change { $0.dns.server = .nextDNS(resolver) }
    }

    /// NextDNS has a place in the bar at the bottom once there is an account.
    private(set) var showsNextDNSTab = true

    func showNextDNSTab(_ isOn: Bool) {
        withAnimation(Motion.spatial) { showsNextDNSTab = isOn }
        shelf.save(isOn, "nextdns.tab")
    }

    /// Deletes the API key. NextDNS stays the DNS if it was.
    func forgetNextDNSKey() {
        do { try nextDNS.forget() } catch { trouble = error as? Trouble ?? .noKeychain }
    }

    private var namesCheck: Task<Void, Never>?
    #if targetEnvironment(simulator)
        /// For pictures: what was posed stays until another DNS is chosen.
        private var isNamesPosed = false
    #endif

    /// Whether names are found, and by whom, is only true for one connection and one DNS.
    private func checkNames() {
        #if targetEnvironment(simulator)
            if isNamesPosed { return }
        #endif
        namesCheck?.cancel()
        namesCheck = nil
        dns.reset()
        nextDNS.connectionChanged()
        guard phase == .connected, settings.mode.way != .loopback else { return }
        dns.expect()
        namesCheck = Task {
            // The VPN part waits half a second for more taps, and iOS needs a moment for a new DNS.
            try? await Task.sleep(for: .seconds(2))
            // Sometimes several seconds. Until then the one from before answers, and would count as
            // the new one.
            while deliveries > 0, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(500)) }
            guard !Task.isCancelled else { return }
            await dns.check()
            guard !Task.isCancelled, usesNextDNS else { return }
            await nextDNS.checkUsage()
        }
    }

    // MARK: Where the phone is

    /// What the screens say about it.
    enum Whereabouts: Equatable {
        /// The user turned it off in Loopway.
        case off
        /// iOS wasn't asked yet: the time zone decides until then.
        case unasked
        case searching
        /// `city` is a code like `us-lax`: the nearest city with a server, not the user's own.
        case near(city: String, at: Date)
        /// Found, but no file says in which city a server is.
        case found(at: Date)
        /// iOS doesn't allow it. Only the iPhone's settings can change that.
        case denied
        case failed
    }

    private(set) var whereabouts = Whereabouts.unasked
    private(set) var usesLocation = true
    /// While the place is looked up and the cities are measured again.
    private(set) var isRefreshing = false

    private var position: Position?
    /// Connecting asks once. After that only the button does.
    private var hasAskedPlace = false
    private var hasFailedPlace = false
    private var seeking: Task<Void, Never>?
    /// Counts up when the place must be forgotten. What was on its way then doesn't count.
    private var placeWave = 0

    func useLocation(_ isOn: Bool) {
        guard isOn != usesLocation else { return }
        usesLocation = isOn
        shelf.save(isOn, "location")
        // Not a reason to ask by itself once more. The button beside it does.
        if isOn { checkPlace() } else {
            forgetPlace()
            tellPlace()
        }
    }

    /// Looks where the phone is, measures again, and lets the VPN choose again.
    func refreshPlace() async {
        guard !isRefreshing else { return }
        withAnimation(Motion.color) { isRefreshing = true }
        defer { withAnimation(Motion.color) { isRefreshing = false } }
        if usesLocation { await seekPlace(.tapped).value }
        guard imported != nil, settings.mode.hasVPN else { return }
        // Numbers from another place would choose the wrong city.
        dropNumbers()
        guard phase != .off else {
            // For the next time iOS starts the VPN by itself.
            pass()
            return await measure(isRefresh: true)
        }
        // It brings the whole profile along. Another one chosen meanwhile may arrive first, so this counts
        // like `deliver`: then the newest is sent once more.
        deliveries += 1
        if deliveries > 1 { hasOverlapped = true }
        let answer = await tunnel.send(.refresh(payload))
        deliveries -= 1
        if deliveries == 0 { hasOverlapped = false }
        guard answer != nil else { return pass() }
        // A look that was on its way still brought the old ones.
        dropNumbers()
        // The VPN part answers at once and measures then. New numbers mean that it is done.
        let start = ContinuousClock.now
        while phase != .off, status?.latencies.isEmpty != false, start.duration(to: .now) < .seconds(12) {
            try? await Task.sleep(for: .milliseconds(400))
            // Asking is pointless for a task that has ended, and would never pause.
            if Task.isCancelled { return }
            await look(atLog: false)
        }
    }

    private func dropNumbers() {
        era += 1
        measured = .distantPast
        withAnimation(Motion.spatial) {
            latencies = [:]
            status?.latencies = [:]
        }
    }

    /// When the app comes to the front. Quietly: iOS shows no question here.
    private func checkPlace() {
        if locator.permission == .denied { forgetPlace() }
        tellPlace()
        guard usesLocation, settings.mode.hasVPN, locator.permission == .allowed, position?.isOld() ?? true else { return }
        seekPlace(.other)
    }

    /// Before connecting, if the place helps to choose. It never takes long: without a place the
    /// time zone decides, and a place that comes later is handed over then.
    private func waitForPlace() async {
        guard usesLocation, settings.mode.hasVPN, position?.isUsable() != true else { return }
        switch choice {
        case .city, .server: return
        case .smart, .country: break
        }
        switch locator.permission {
        case .denied: return
        case .unasked: guard AskRule.asks(.connecting, hasAsked: hasAskedPlace, hasPlace: hasPlace) else { return }
        case .allowed: break
        }
        seekPlace(.connecting)
        for _ in 0..<40 where seeking != nil && wasWanted { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// It was allowed once, and iOS has forgotten that. So every tap on the arrow brings its question
    /// back, and only a choice in the iPhone's settings ends that.
    /// Only with a place from then: while the question is open, or without an answer, nothing was allowed.
    var isAllowedOnce: Bool { usesLocation && hasPlace && locator.permission == .unasked }

    /// Whether connecting brings up iOS's question, to say so before.
    var asksForPlace: Bool { usesLocation && locator.permission == .unasked && AskRule.asks(.connecting, hasAsked: hasAskedPlace, hasPlace: hasPlace) }

    /// One search at a time. Whoever comes later waits for the same one.
    @discardableResult private func seekPlace(_ reason: AskRule.Reason) -> Task<Void, Never> {
        if let seeking { return seeking }
        let mine = placeWave
        let task = Task {
            await findPlace(reason, mine)
            if mine == placeWave { seeking = nil }
        }
        seeking = task
        return task
    }

    private func findPlace(_ reason: AskRule.Reason, _ mine: Int) async {
        var permission = locator.permission
        if permission == .unasked, AskRule.asks(reason, hasAsked: hasAskedPlace, hasPlace: hasPlace) {
            hasAskedPlace = true
            shelf.save(true, "asked")
            permission = await locator.ask()
            guard mine == placeWave else { return }
        }
        guard permission == .allowed else {
            if permission == .denied { forgetPlace() }
            return tellPlace()
        }
        // Without a place yet, or when asked for one, it says that it is looking.
        if reason != .other || !hasPlace { withAnimation(Motion.color) { whereabouts = .searching } }
        let found = await locator.find()
        guard mine == placeWave else { return }
        // A quiet look that found nothing changes nothing: the place from before still counts.
        hasFailedPlace = found == nil && (reason != .other || !hasPlace)
        if let found { keepPlace(found) } else { tunnel.note("iOS didn't say where the phone is", isError: false) }
        tellPlace()
    }

    /// One from before a journey is none.
    private var hasPlace: Bool { position?.isUsable() == true }

    private func keepPlace(_ new: Position) {
        let isElsewhere = new.isFar(from: position)
        position = new
        PlaceFile.save(new)
        // `refreshPlace` hands it over and measures by itself.
        if isRefreshing { return }
        pass()
        // While the VPN runs, its part measures when the place is far from the one before.
        guard isElsewhere, phase == .off else { return }
        dropNumbers()
        Task { await measure(isRefresh: true) }
    }

    /// Not only here: the VPN part gets everything again without it.
    private func forgetPlace() {
        placeWave += 1
        (seeking, hasFailedPlace) = (nil, false)
        try? PlaceFile.delete()
        guard position != nil else { return }
        position = nil
        pass()
    }

    private func tellPlace() {
        let known = position.flatMap { place -> Whereabouts? in
            guard place.isUsable() else { return nil }
            let city = Places.nearest(place, among: cities.map(\.id))
            return city.map { .near(city: $0, at: place.date) } ?? .found(at: place.date)
        }
        let new: Whereabouts
        switch locator.permission {
        case _ where !usesLocation: new = .off
        case .denied: new = .denied
        // An old answer doesn't hide that the last look found nothing.
        case .allowed where hasFailedPlace: new = .failed
        case .allowed where known == nil && seeking != nil: new = .searching
        case .allowed, .unasked: new = known ?? .unasked
        }
        if new != whereabouts { withAnimation(Motion.color) { whereabouts = new } }
    }

    /// iOS only looks at some settings when it starts the VPN.
    private func startAgain() {
        // Until it has started with the newest, it is owed. If the VPN is off now, iOS may start
        // it later with the old copy.
        changes += 1
        owes = true
        Task { await restart() }
    }

    /// Counts up when an older restart must not go on: a newer one does, or it was turned off.
    private var restarts = 0

    private func restart() async {
        if ending > 0 {
            // What was turned off stays off. At the same time, iOS would be told two different things.
            while ending > 0 { try? await Task.sleep(for: .milliseconds(50)) }
            return saveVPN()
        }
        guard phase != .off else { return saveVPN() }
        restarts += 1
        let mine = restarts
        busy += 1
        defer { busy -= 1 }
        // iOS would ignore a second start, and with it what is new.
        while isStarting, mine == restarts { try? await Task.sleep(for: .milliseconds(50)) }
        guard mine == restarts, phase != .off else { return }
        wasWanted = false
        guard canConnect else { return await tunnel.stop() }
        withAnimation(Motion.slow) { phase = .connecting }
        await tunnel.stop()
        for _ in 0..<60 where tunnel.state != .off && mine == restarts { try? await Task.sleep(for: .milliseconds(50)) }
        guard mine == restarts else { return }
        await connect()
    }

    /// Before the VPN is removed: what was on its way would bring it back.
    private func endStarts() async {
        (wasWanted, restarts) = (false, restarts + 1)
        for _ in 0..<200 where isStarting { try? await Task.sleep(for: .milliseconds(50)) }
    }

    func change(_ work: (inout AutoConnect) -> Void) {
        let old = auto
        withAnimation(Motion.spatial) { work(&auto) }
        guard auto != old else { return }
        shelf.save(auto, "auto")
        if isInstalled { saveVPN() }
    }

    private func saveVPN() {
        guard !isDeleting else { return }
        Task { do { try await tunnel.install(settings, auto) } catch { trouble = error as? Trouble } }
    }

    /// True while the VPN part doesn't know the newest. It keeps a copy for the times iOS starts
    /// it without the app, and that copy can only be changed while it runs.
    private var owes = false { didSet { if owes != oldValue { shelf.save(owes, "owes") } } }
    private var changes = 0
    private var deliveries = 0
    /// Whether the server led into the whole internet when the app last started the VPN. iOS starts
    /// it the same way by itself, whatever was chosen since.
    private var tookInternet: Bool? { didSet { shelf.save(tookInternet, "internet") } }
    /// The same for whether there was a VPN at all, or only a DNS or the loopback.
    private var tookVPN: Bool? { didSet { shelf.save(tookVPN, "vpn") } }
    /// Told the newest only, it would cut the phone off, or let something out around the VPN.
    private var isStartedWrong: Bool {
        if let tookVPN, tookVPN != settings.mode.hasVPN { return true }
        guard settings.mode.hasVPN, settings.blocksWithoutVPN, let tookInternet else { return false }
        return payload.takesInternet != tookInternet
    }
    private var hasOverlapped = false

    /// Tells the running tunnel. Also saves its copy, for the next time iOS starts it.
    private func pass() {
        changes += 1
        owes = true
        if phase != .off { deliver() }
    }

    /// The same after a change that may decide whether iOS lets something out around the VPN. iOS
    /// only looks at that when it starts the VPN. `cutOff` is how it was before.
    private func pass(cutOff: Bool) {
        if phase != .off, payload.cutsOff != cutOff { startAgain() } else { pass() }
    }

    private func deliver(isAgain: Bool = false) {
        let (mine, payload) = (changes, payload)
        deliveries += 1
        if deliveries > 1 { hasOverlapped = true }
        Task {
            let answer = await tunnel.send(.apply(payload))
            deliveries -= 1
            if deliveries == 0 {
                // Two at once may arrive the other way around. Then it stays owed, and the next
                // look sends the newest once more. If that is nothing new, nothing happens.
                if answer != nil, mine == changes, !hasOverlapped { owes = false }
                hasOverlapped = false
            }
            // Nobody is left who could be connected to without a login. The VPN part would look for
            // someone forever, so it ends, and the question comes.
            if phase != .off, mine == changes, fileWithoutLogin() != nil { return startAgain() }
            if !isAgain { await look(atLog: false) }
        }
    }

    // MARK: Servers

    func isFavourite(_ choice: Choice) -> Bool { favourites.contains(choice.text) }

    func toggleFavourite(_ choice: Choice) {
        withAnimation(Motion.spatial) {
            if let place = favourites.firstIndex(of: choice.text) { favourites.remove(at: place) } else { favourites.append(choice.text) }
        }
        shelf.save(favourites, "favourites")
    }

    func server(_ id: String) -> Server? { byID[id] }

    /// The servers of the profile in use.
    private func showServers() {
        imported = library.content(of: profile.files)
        // Nobody can answer for a file that is gone.
        if let asked = asksLogin, library[asked.file]?.openVPN(ofFile: asked.file) == nil || asked.profile.map({ profiles[$0] == nil }) == true { asksLogin = nil }
        let servers = imported?.servers ?? []
        byID = Dictionary(servers.map { ($0.id, $0) }) { $1 }
        let all = Dictionary(grouping: servers, by: \.city)
            .map { City(id: $0.key, country: $0.value[0].country, servers: $0.value) }
        cities = all.filter { !$0.isUnplaced }.sorted { $0.id < $1.id }
        // Sorted once here: "Relay 2" comes before "Relay 10".
        unplaced = all.filter(\.isUnplaced).map { ($0, Names.server($0.servers[0])) }
            .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }.map(\.0)
    }

    /// `wanted` is what the button asked for. What is in the file decides, whatever that was.
    func add(_ urls: [URL], as wanted: Import.Kind? = nil) async {
        let mine = deletions
        withAnimation(Motion.color) { reading += 1 }
        defer { withAnimation(Motion.color) { reading -= 1 } }
        // Read and unpacked away from the screen.
        let result = await Task.detached { () -> Result<Import, Import.Problem>? in
            // The picker and the share sheet leave copies with us. They hold keys, so all of them
            // go, also when one can't be read. Files that lie elsewhere are never touched.
            defer { for url in urls where AppModel.isCopy(url) { try? FileManager.default.removeItem(at: url) } }
            var files: [(name: String, data: Data)] = []
            // One that can't be used doesn't stop the others, but it is told.
            var skipped: [Import.Left] = []
            var (total, isTooLarge) = (0, false)
            for url in urls {
                let isOpen = url.startAccessingSecurityScopedResource()
                defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
                let name = url.lastPathComponent
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
                if let size, size > 32 << 20 || total + size > 128 << 20 {
                    isTooLarge = true
                } else if size != nil, let data = try? Data(contentsOf: url) {
                    total += data.count
                    files.append((name, data))
                    continue
                }
                skipped.append(Import.Left(.file(.notText), name: name))
            }
            guard !files.isEmpty else { return isTooLarge ? .failure(.tooLarge) : nil }
            do throws(Import.Problem) {
                var found = try Import.read(files)
                found.left += skipped
                return .success(found)
            } catch { return .failure(error) }
        }.value
        // Removing takes seconds. What was imported meanwhile would go with it.
        while isDeleting { try? await Task.sleep(for: .milliseconds(50)) }
        // "Delete everything" came after this file, so it counts for it too.
        guard mine == deletions else { return }
        switch result {
        case nil: tell(.unreadable)
        case .failure(let problem): tell(.failed(problem))
        case .success(let new): keep(new, other: wanted == nil || new.kind == wanted ? nil : new.kind)
        }
    }

    nonisolated private static func isCopy(_ url: URL) -> Bool {
        url.path.contains("/Documents/Inbox/") || url.path.contains("-Inbox/")
    }

    private func tell(_ new: Notice) {
        told += 1
        withAnimation(Motion.spatial) { (notice, result) = (new, new) }
    }

    private func keep(_ new: Import, other: Import.Kind? = nil) {
        loadAgain()
        var (library, profiles) = (library, profiles)
        let names = library.add(new)
        // What is in use stays, unless it was waiting for a file.
        var another = profiles.took(names, hasLoopback: new.asksForLoopback)
        // Or has none anymore, like after a backup came to a new iPhone.
        if let new = another, settings.mode.hasVPN, library.content(of: profile.files) == nil {
            profiles.use(new.id)
            another = nil
        }
        guard store(library, profiles) else { return }
        // It was in the file, so it was wanted. The result says so, and it can be turned off again.
        if another == nil, new.asksForLoopback, !settings.mode.hasLoopback { change { $0.mode = Mode($0.mode.way, hasLoopback: true) } }
        tell(.imported(servers: new.servers.count, left: new.left, other: other, loopback: new.asksForLoopback, profile: another?.id))
        // While the file is still at hand. The picker has closed by now, see `ImportButton`.
        if let name = names.first(where: { library[$0]?.openVPN(ofFile: $0)?.needsLogin == true }) { askLogin(file: name) }
        Task {
            await refreshFacts()
            // There may be numbers from a moment ago, but none for the new cities.
            await measure(isRefresh: phase == .off)
        }
    }

    /// A choice whose servers are gone would never connect. True if it was one.
    @discardableResult private func dropLostChoice() -> Bool {
        guard let imported, Selection(servers: imported.servers).queue(for: choice, latencies: [:]).isEmpty else { return false }
        withAnimation(Motion.spatial) { choice = .smart }
        remember()
        return true
    }

    /// Saves it, shows it and tells the VPN part. False if it couldn't be saved: then all stays as it was.
    private func store(_ all: Library, _ profiles: Profiles? = nil) -> Bool {
        do { try shelf.save(all, facts: facts, date: factsDate) } catch {
            trouble = error as? Trouble ?? .other(error.localizedDescription)
            return false
        }
        if let profiles, profiles.active != self.profiles.active {
            // The last file of the one in use is gone, so another takes its place.
            withAnimation(Motion.spatial) { library = all }
            adopt(profiles)
            return true
        }
        let old = payload.cutsOff
        withAnimation(Motion.spatial) {
            library = all
            if let profiles { self.profiles = profiles }
            showServers()
        }
        tellPlace()
        dropLostChoice()
        remember()
        pass(cutOff: old)
        return true
    }

    /// Takes out the servers of one file. If the VPN runs, it goes on with what is left.
    func remove(file: String?) async {
        guard library.names.contains(file), !isDeleting else { return }
        var (rest, profiles) = (library, profiles)
        rest.remove(file)
        profiles.keepOnly(rest.names)
        guard !rest.isEmpty else { return await removeLast(profiles) }
        guard store(rest, profiles) else { return }
        withAnimation(Motion.spatial) { result = nil }
    }

    /// Without servers there is no VPN, so it is as after the first start. Settings and
    /// favourites stay for the next file. Whoever only uses the loopback notices nothing.
    private func removeLast(_ rest: Profiles) async {
        (isDeleting, busy) = (true, busy + 1)
        defer { (isDeleting, busy) = (false, busy - 1) }
        let goesOn = !settings.mode.hasVPN && phase != .off
        do {
            // This also deletes the copy of the keys in the VPN part. A loopback that runs
            // gets a new copy without them instead.
            if !goesOn {
                await endStarts()
                try await tunnel.remove()
            }
            try shelf.deleteServers()
        } catch {
            trouble = error as? Trouble ?? .other(error.localizedDescription)
            return
        }
        era += 1
        withAnimation(Motion.slow) {
            dropServers()
            (profiles, choice) = (rest, .smart)
            if !goesOn { (status, phase, owes) = (nil, .off, false) }
            if settings.mode.hasVPN { hasStarted = false }
        }
        remember()
        tellPlace()
        if goesOn { pass() }
    }

    private func dropServers() {
        (library, imported, facts, factsDate, cities, unplaced, byID) = (Library(), nil, [:], nil, [], [], [:])
        (latencies, measured, notice, result, asksLogin) = ([:], .distantPast, nil, nil, nil)
    }

    /// Times for the cities people are likely to want. While connected, the tunnel measures
    /// by itself: it knows the network better.
    func measure() async { await measure(isRefresh: false) }

    /// `isRefresh`: again, even if there are numbers from a moment ago.
    private func measure(isRefresh: Bool) async {
        guard imported != nil, settings.mode.hasVPN else { return }
        guard phase == .off else {
            if !isRefresh { _ = await tunnel.send(.measure) }
            return
        }
        // The running one may have begun in another place.
        while isRefresh, isMeasuring, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
        // Another profile may be in use by now.
        guard !isMeasuring, let imported, isRefresh || Date.now.timeIntervalSince(measured) > 60 else { return }
        isMeasuring = true
        defer { isMeasuring = false }
        let mine = era
        #if targetEnvironment(simulator)
            // Long enough to see that something happens.
            if isRefresh { try? await Task.sleep(for: .milliseconds(700)) }
            guard mine == era else { return }
            measured = .now
            withAnimation(Motion.spatial) { latencies = Demo.latencies }
        #else
            // Past any other VPN app that may still be on. Its server would be the one that is near.
            guard let way = await Probe.wayOut() else { return }
            let selection = Selection(servers: imported.servers, facts: facts, position: usesLocation ? position : nil)
            var codes = selection.cities(for: choice)
            for code in [Choice.smart, .country("ca"), .country("us")].flatMap(selection.cities) where !codes.contains(code) { codes.append(code) }
            let targets = codes.compactMap { city in selection.probe(for: city).map { Probe.Target(city: city, host: $0.host) } }
            let result = await Probe.measure(targets, over: way)
            guard phase == .off, mine == era else { return }
            guard !result.isEmpty else { return tunnel.note("Nobody answered the app's measurement over \(way.name)", isError: false) }
            measured = .now
            withAnimation(Motion.spatial) { latencies = result }
            let quickest = result.sorted { $0.value < $1.value }.prefix(4).map { "\($0.key) \(Selection.shown($0.value)) ms" }
            tunnel.note("The app measured over \(way.name): " + quickest.joined(separator: ", "), isError: false)
        #endif
    }

    private var isAskingFacts = false

    /// The public list of one provider, at most twice a day, and only with its servers. Nothing about the
    /// user is in the request.
    private func refreshFacts() async {
        guard let imported, ServerList.isNeeded(for: imported.servers), settings.mode.hasVPN, !isAskingFacts,
            Date.now.timeIntervalSince(factsDate ?? .distantPast) > 43200
        else { return }
        #if !targetEnvironment(simulator)
            isAskingFacts = true
            defer { isAskingFacts = false }
            let quiet = URLSessionConfiguration.ephemeral
            quiet.httpCookieStorage = nil
            quiet.timeoutIntervalForRequest = 15
            guard let (data, response) = try? await URLSession(configuration: quiet).data(from: URL(string: ServerList.address)!),
                (response as? HTTPURLResponse)?.statusCode == 200, let new = ServerList.read(data)
            else { return }
            // Meanwhile another file may have come, or everything was deleted.
            guard !library.isEmpty else { return }
            (facts, factsDate) = (new, .now)
            try? shelf.save(library, facts: facts, date: factsDate)
        #endif
    }

    // MARK: Other

    func speak(_ new: Words.Language) {
        language = new
        shelf.save(new.rawValue, "language")
        Words.use(new)
        // The VPN part writes in the same one.
        if tellsNews { setNews(true) }
    }

    /// It takes seconds, and a second tap would get in the way of the first.
    private(set) var isDeleting = false
    /// Counts up when everything is deleted.
    private var deletions = 0

    func deleteAll() async {
        guard !isDeleting else { return }
        (isDeleting, busy) = (true, busy + 1)
        deletions += 1
        defer { (isDeleting, busy) = (false, busy - 1) }
        await endStarts()
        do {
            try await tunnel.remove()
            try nextDNS.forget()
            placeWave += 1
            try PlaceFile.delete()
            try shelf.deleteAll()
        } catch {
            deletions -= 1
            // Saying "deleted" when it isn't would be the worst answer.
            trouble = error as? Trouble ?? .other(error.localizedDescription)
            return
        }
        withAnimation(Motion.slow) {
            dropServers()
            (log, tunnelLog) = ([], [])
            (choice, settings, auto, favourites, status, phase) = (.smart, TunnelSettings(), AutoConnect(), [], nil, .off)
            (profiles, hasStarted) = (Profiles(), false)
            (position, seeking, usesLocation, hasAskedPlace, hasFailedPlace, owes) = (nil, nil, true, false, false, false)
            (tookInternet, tookVPN) = (nil, nil)
            (showsNextDNSTab, newsLanguage, openedCity) = (true, nil, nil)
        }
        era += 1
        post.clear()
        tellPlace()
    }

    #if targetEnvironment(simulator)
        /// For pictures: `-state connected -mode dark -language fr -color rose`.
        private func pose() {
            let wanted = UserDefaults.standard
            if let mode = wanted.string(forKey: "mode").flatMap(Look.Mode.init) { look.mode = mode }
            if let color = wanted.string(forKey: "color").flatMap(ColorChoice.init) { look.color = color }
            if let language = wanted.string(forKey: "language").flatMap(Words.Language.init) { speak(language) }
            look.isBlack = wanted.bool(forKey: "black")
            guard let state = wanted.string(forKey: "state"), let demo = tunnel as? DemoTunnel else { return }
            (choice, settings, favourites, auto) = (.smart, TunnelSettings(), ["city:ca-mtr", "server:gone-wg-001", "server:us-lax-wg-002"], AutoConnect())
            // Not what an earlier test left behind. `loadAgain` would find its files.
            try? shelf.deleteServers()
            newsLanguage = wanted.string(forKey: "news") == "on" ? Words.code : nil
            pose(place: wanted.string(forKey: "place") ?? (state == "welcome" ? "unasked" : "near"))
            if let server = Self.server(wanted.string(forKey: "dns")) { settings.dns = DNSChoice(overrides: true, server: server) }
            isNamesPosed = wanted.string(forKey: "dnsstate") != nil
            if wanted.string(forKey: "dnsstate") == "fails" { dns.pose(.fails) }
            switch wanted.string(forKey: "nextdns") {
            case "key": nextDNS.pose()
            case "unclear": nextDNS.pose(isUnclear: true)
            default: break
            }
            if state == "welcome" {
                dropServers()
                profiles = Demo.profiles(nil, files: [], settings)
                hasStarted = false
                pose(result: wanted.string(forKey: "import"))
                return
            }
            dropServers()
            if let all = Demo.servers(wanted.string(forKey: "servers")) { (library, facts, factsDate) = (Library(all), Demo.facts, .now) }
            profiles = Demo.profiles(wanted.string(forKey: "profiles"), files: library.names, settings)
            (settings.mode, settings.dns) = (profile.mode, profile.dns)
            showServers()
            if let news = wanted.string(forKey: "news"), let post = post as? DemoPostman {
                (mayPost, post.state) = (news != "denied", news == "denied" ? .denied : .allowed)
            }
            openedCity = wanted.string(forKey: "opened")
            if let chosen = wanted.string(forKey: "chosen").flatMap(Choice.init) { choice = chosen }
            // `-login new` or `refused`: what is asked for an OpenVPN file.
            if let login = wanted.string(forKey: "login") { askLogin(file: "openvpn.zip", isRefused: login == "refused", connects: login == "refused") }
            pose(result: wanted.string(forKey: "import"))
            tellPlace()
            hasStarted = state != "step2" && state != "step3"
            (latencies, measured) = (Demo.latencies, .now)
            switch state {
            case "step3": Task { try? await demo.install(settings, auto) }
            case "connecting":
                demo.isStuck = true
                demo.begin(payload, since: .now)
            case "connected": demo.begin(payload, since: .now.addingTimeInterval(-4322))
            case "loopback", "dns":
                settings.mode = state == "dns" ? .dnsAndLoopback : .loopbackOnly
                demo.begin(payload, since: .now.addingTimeInterval(-752))
            case "noEntitlement": trouble = .noEntitlement
            case "noExtension": trouble = .noExtension
            default: break
            }
            (profiles.current.mode, profiles.current.dns, profiles.current.choice) = (settings.mode, settings.dns, choice)
            // `-edit new` or `first`.
            if let one = wanted.string(forKey: "edit") { edit(one == "new" ? nil : profiles.active) }
        }

        /// `-place near`, `unasked`, `once`, `searching`, `failed`, `denied` or `off`, and `-refreshing YES`.
        private func pose(place: String) {
            guard let demo = locator as? DemoLocator else { return }
            (usesLocation, hasAskedPlace, hasFailedPlace) = (place != "off", place == "once", place == "failed")
            demo.permission = ["unasked", "once"].contains(place) ? .unasked : place == "denied" ? .denied : .allowed
            demo.findsNothing = place == "failed"
            // Longer than anyone looks at a picture.
            demo.pace = place == "searching" ? 1000 : 1
            position = ["near", "once"].contains(place) ? DemoLocator.made : nil
            isRefreshing = UserDefaults.standard.bool(forKey: "refreshing")
            tellPlace()
        }

        /// `-dns nextdns`, `typed` or a known one like `quad9`: that one instead of the VPN's own.
        private static func server(_ name: String?) -> DNSServer? {
            switch name {
            case nil: nil
            case "nextdns": NextDNS.Resolver(profile: "abc123").map(DNSServer.nextDNS)
            case "typed": .typed(TypedDNS(kind: .plain, addresses: ["192.0.2.53"]))
            case let name?: KnownDNS(rawValue: name).map(DNSServer.known)
            }
        }

        /// `-import left`, `good`, `missing`, `nothing`, `damaged` or `file`: what came of one.
        private func pose(result name: String?) {
            switch name {
            case "good": result = .imported(servers: 1, left: [], other: nil)
            case "left": result = .imported(servers: Demo.configuration.servers.count, left: Demo.configuration.left, other: .configuration, loopback: true)
            case "missing": result = .failed(.unreadable("home.ovpn", .missing))
            case "nothing": result = .failed(.nothingUsable([Import.Left(.servers("vmess"), count: 12), Import.Left(.downloads)]))
            case "damaged": result = .failed(.damaged)
            case "file": result = .failed(.unreadable("notes.conf", .noKey))
            default: break
            }
        }

        /// What a file picker would bring, for trying the start in the simulator.
        func addDemo(_ kind: Import.Kind?) { keep(kind == .configuration ? Demo.configuration : kind == .openVPN ? Demo.openVPN : Demo.made) }
    #endif
}
