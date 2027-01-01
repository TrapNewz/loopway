import LoopwayCore
import SwiftUI
import UniformTypeIdentifiers

/// The files with the servers: what came of the last one, which are here, and one card for each
/// kind that can be added.
struct FilesPage: View {
    var stage: Stage
    @Environment(AppModel.self) private var model

    var body: some View {
        ProfilePill(id: "files").padding(.bottom, 6)
        if let result = model.result {
            ResultCard(report: Report(result, model)).id(model.told).transition(.opacity)
        }
        if !model.library.isEmpty { ImportedFiles() }
        Heading(words: t("files.add"))
        ImportKinds()
        Note(t("files.key"))
        // Far away from everything else.
        VStack(alignment: .leading, spacing: 3) {
            Heading(words: t("files.delete"))
            Note(t("files.delete.note"))
            AskedTwice(words: t("files.delete"), question: t(model.library.isEmpty ? "files.delete.sure.empty" : "files.delete.sure"), yes: t("files.delete.yes")) {
                await model.deleteAll()
                if model.trouble == nil { stage.close() }
            }
        }
        .padding(.top, 36)
    }
}

// MARK: What came of an import

/// A result in words. All that couldn't be used is in it.
struct Report {
    enum Mood { case good, partly, bad }

    var mood: Mood
    var title: String
    /// One line for each kind of thing that was left out.
    var left: [String] = []
    /// Why, or what helps.
    var text: String?
    /// The one that has the files, as long as another is in use.
    var profile: Profile?

    /// For the bar that goes away: the long part is on the page.
    var short: String {
        guard mood != .partly else { return "\(title). \(t("import.partly"))" }
        return text.map { "\(title). \($0)" } ?? title
    }

    /// For VoiceOver, all of it in one.
    var whole: String {
        let left = left.isEmpty ? nil : "\(t("import.left")) \(left.joined(separator: ", "))"
        return [title, left, text].compactMap(\.self).joined(separator: ". ")
    }

    @MainActor init(_ notice: AppModel.Notice, _ model: AppModel) {
        switch notice {
        case .imported(let servers, let left, let other, let loopback, let id):
            self.init(left.isEmpty ? .good : .partly, title: servers == 1 ? t("import.one") : t("import.done", servers))
            var more: [String] = []
            if let other { more.append(t("import.other", t("kind.\(other.rawValue).title"))) }
            // With the loopback alone it was on anyway, and Home has no switch for it.
            if loopback, id == nil, model.settings.mode.way != .loopback { more.append(t("import.loopback")) }
            if let id, id != model.profiles.active, let profile = model.profiles[id] {
                self.profile = profile
                more.append(t("import.profile", model.name(of: profile)))
            } else if !model.settings.mode.hasVPN { more.append(t("import.mode", t("mode.\(model.settings.mode.rawValue)"))) }
            fill(left, more)
        case .unreadable: self.init(.bad, title: t("import.unreadable"), text: t("import.unreadable.text"))
        case .failed(let problem):
            switch problem {
            case .nothingFound: self.init(.bad, title: t("import.nothing"), text: t("import.nothing.text"))
            case .notAZip, .damaged: self.init(.bad, title: t("import.damaged"), text: t("import.damaged.text"))
            case .locked: self.init(.bad, title: t("import.locked"), text: t("import.locked.text"))
            case .tooLarge: self.init(.bad, title: t("import.large"), text: t("import.large.text"))
            case .nothingUsable(let left):
                self.init(.bad, title: t("import.unusable"))
                fill(left, [])
                text = [text, t("import.unusable.text")].compactMap(\.self).joined(separator: " ")
            case .unreadable(let name, let problem):
                // The same file once more only helps if something is wrong with this one.
                let isOther = problem == .severalServers || problem == .special
                let help = problem == .missing ? "import.file.missing" : isOther ? "import.file.other" : "import.file.text"
                self.init(.bad, title: t("import.file"), text: t(help, name, Self.words(problem)))
            }
        }
    }

    private init(_ mood: Mood, title: String, text: String? = nil) { (self.mood, self.title, self.text) = (mood, title, text) }

    private mutating func fill(_ all: [Import.Left], _ more: [String]) {
        var others: [(word: String, count: Int)] = []
        var (special, rules, groups, loopbacks, downloads, dns) = (0, 0, 0, 0, 0, 0)
        var files: [(problem: ConfReader.Problem, count: Int, name: String)] = []
        for one in all {
            switch one.kind {
            case .servers(let word): others.append((word, one.count))
            case .special: special += one.count
            case .rules: rules += one.count
            case .groups: groups += one.count
            case .loopbacks: loopbacks += one.count
            case .downloads: downloads += one.count
            case .dns: dns += one.count
            case .file(let problem):
                // Fifty files with the same problem are one line.
                if let place = files.firstIndex(where: { $0.problem == problem }) {
                    files[place].count += one.count
                } else {
                    files.append((problem, one.count, one.name ?? ""))
                }
            }
        }
        let other = others.reduce(0) { $0 + $1.count }
        if other > 0 {
            let words = others.sorted { $0.count > $1.count }.prefix(6).map { others.count == 1 ? $0.word : "\($0.count) \($0.word)" }.joined(separator: ", ")
            left.append(other == 1 ? t("left.servers.one", words) : t("left.servers.many", other, words))
        }
        let amounts = [
            (special, "left.special.one", "left.special.many"), (rules, "left.rules.one", "left.rules.many"),
            (groups, "left.groups.one", "left.groups.many"), (loopbacks, "left.loopbacks.one", "left.loopbacks.many"), (downloads, "left.downloads.one", "left.downloads.many"),
            // However many there are, it is one thing to people.
            (min(1, dns), "left.dns", "left.dns"),
        ]
        left += amounts.filter { $0.0 > 0 }.map { $0.0 == 1 ? t($0.1) : t($0.2, $0.0) }
        left += files.map { $0.count == 1 ? t("left.file.one", $0.name, Self.words($0.problem)) : t("left.file.many", $0.count, Self.words($0.problem), $0.name) }

        var why = more
        if other > 0 { why.append(t("left.servers.why")) }
        if rules + groups > 0, mood == .partly { why.append(t("left.rules.why")) }
        if loopbacks > 0 { why.append(t("left.loopbacks.why")) }
        if downloads > 0 { why.append(t("left.downloads.why")) }
        if !why.isEmpty { text = why.joined(separator: " ") }
    }

    /// A few words that fit behind the name of a file.
    private static func words(_ problem: ConfReader.Problem) -> String {
        switch problem {
        case .notText: t("problem.notText")
        case .noKey: t("problem.noKey")
        case .badKey: t("problem.badKey")
        case .noAddress: t("problem.noAddress")
        case .badAddress: t("problem.badAddress")
        case .noServer: t("problem.noServer")
        case .badServer: t("problem.badServer")
        case .severalServers: t("problem.severalServers")
        case .special: t("problem.special")
        case .missing: t("problem.missing")
        }
    }
}

extension Report.Mood {
    var icon: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .partly: "checkmark.circle.badge.questionmark.fill"
        case .bad: "exclamationmark.triangle.fill"
        }
    }

    var paper: Tone { self == .bad ? .errorContainer : .tertiaryContainer }
    var ink: Tone { self == .bad ? .onErrorContainer : .onTertiaryContainer }
}

/// The whole result. It stays, so that nobody has to read against the clock.
struct ResultCard: View {
    var report: Report
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 14) {
            words.accessibilityElement(children: .combine).accessibilityIdentifier("result")
            if let profile = report.profile {
                Button(t("import.use")) { model.use(profile: profile.id) }
                    .buttonStyle(MaterialButton(isWide: true))
                    .accessibilityIdentifier("import.use")
                    .transition(.opacity)
            }
        }
        .padding(18)
        .card(tone: report.mood.paper)
    }

    private var words: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: report.mood.icon).font(.system(size: 20, weight: .semibold)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(report.title).font(.title2)
                if !report.left.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t("import.left"))
                        ForEach(report.left, id: \.self) { line in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(verbatim: "–").accessibilityHidden(true)
                                Text(line)
                            }
                        }
                    }
                }
                if let text = report.text { Text(text) }
            }
            .font(.label1)
            .lineSpacing(3)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(palette[report.mood.ink])
    }
}

// MARK: What is here

private struct ImportedFiles: View {
    @Environment(AppModel.self) private var model
    @State private var asked: File?
    @State private var isShowingAll = false

    struct File: Identifiable, Equatable {
        /// Nothing for what was imported before 0.3.0.
        var id: String?
        var count: Int
    }

    /// Someone may have chosen a hundred single files at once.
    private static let most = 5

    var body: some View {
        let all = files
        let shown = isShowingAll || all.count <= Self.most ? all : Array(all.prefix(Self.most - 1))
        let count = shown.count == all.count ? all.count : shown.count + 1
        Heading(words: t("files.here"))
        LazyVStack(spacing: 3) {
            ForEach(shown.indexed, id: \.element.id) { place, file in
                row(file, isLast: all.count == 1).card(place, of: count, tone: isUsed(file) ? .secondaryContainer : .surfaceContainer)
            }
            if count > shown.count {
                Button { withAnimation(Motion.spatial) { isShowingAll = true } } label: {
                    Text(t("files.all", all.count)).font(.title2).frame(maxWidth: .infinity, minHeight: 56).card(count - 1, of: count)
                }
                .buttonStyle(Soft())
                .accessibilityIdentifier("files.all")
            }
        }
        Note(t("files.pick"))
    }

    private func isUsed(_ file: File) -> Bool { model.profile.mode.hasVPN && model.profile.files.contains(file.id) }

    private var files: [File] {
        model.library.files.map { File(id: $0.name, count: $0.content.servers.count) }
            .sorted { a, b in
                guard let first = a.id, let second = b.id else { return a.id != nil }
                return first.localizedStandardCompare(second) == .orderedAscending
            }
    }

    private func row(_ file: File, isLast: Bool) -> some View {
        VStack(spacing: 0) {
            let about = model.library[file.id]?.openVPN(ofFile: file.id)
            FileRow(name: name(file), count: file.count, login: about.map { .init(user: $0.login?.user ?? "", isMissing: $0.needsLogin, isOnlyKey: !$0.wantsLogin) }, isUsed: isUsed(file), isAsking: asked == file) {
                model.use(file: file.id)
            } openLogin: {
                model.askLogin(file: file.id)
            } ask: {
                withAnimation(Motion.spatial) { asked = asked == file ? nil : file }
            }
            if asked == file {
                Question(words: question(file, isLast: isLast), yes: t("files.remove.yes"), cancel: { withAnimation(Motion.spatial) { asked = nil } }) {
                    await model.remove(file: file.id)
                }
                .padding([.horizontal, .bottom], 12)
                .transition(.opacity)
            }
        }
        .clipped()
    }

    private func name(_ file: File) -> String { file.id ?? t("files.earlier") }

    private func question(_ file: File, isLast: Bool) -> String {
        let title = t("files.remove.sure", name(file))
        guard !isLast else { return "\(title) \(t("files.remove.last.\(model.settings.mode.way.rawValue)"))" }
        let used = model.phase == .off ? nil : model.status?.server.flatMap { model.server($0) }
        guard used != nil, used?.file == file.id, let next = model.goesOn(without: file.id) else { return "\(title) \(t("files.remove.text"))" }
        return "\(title) \(next.id == model.profiles.active ? t("files.remove.used") : t("files.remove.next", model.name(of: next)))"
    }
}

private struct FileRow: View {
    struct Login {
        var user: String
        var isMissing: Bool
        /// Its key is locked, and the server wants nothing else.
        var isOnlyKey: Bool

        var words: String {
            if isMissing { return t(isOnlyKey ? "login.missing.key" : "login.missing") }
            return user.isEmpty ? t("login.there") : t("login.as", user)
        }
    }

    var name: String
    var count: Int
    /// Nothing if its servers want none.
    var login: Login?
    /// The profile in use has it.
    var isUsed: Bool
    var isAsking: Bool
    var pick: () -> Void
    var openLogin: () -> Void
    var ask: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 6) {
            PickRow(title: name, text: isUsed ? t("files.used", Sentences.servers(count)) : Sentences.servers(count), more: login?.words, isOn: isUsed, action: pick)
                .accessibilityIdentifier("use:\(name)")
            if let login, !isAsking {
                Button(action: openLogin) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette[login.isMissing ? .onErrorContainer : isUsed ? .onSecondaryContainer : .onSurfaceVariant])
                        .frame(width: 48, height: 48)
                        .background(login.isMissing ? palette[.errorContainer] : .clear, in: Circle())
                }
                .buttonStyle(Soft(scale: 0.85))
                .accessibilityLabel(t(login.isOnlyKey ? "login.change.key" : "login.change", name))
                .accessibilityIdentifier("login:\(name)")
            }
            Button(action: ask) {
                Image(systemName: isAsking ? "xmark" : "trash.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(palette[isUsed ? .onSecondaryContainer : .onSurfaceVariant])
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(Soft(scale: 0.85))
            .accessibilityLabel(isAsking ? t("cancel") : t("files.remove", name))
            .accessibilityIdentifier("remove:\(name)")
        }
        .padding(.trailing, 8)
    }
}

// MARK: What can be added

extension Import.Kind {
    fileprivate var icon: String {
        switch self {
        case .wireGuard: "doc.zipper"
        case .configuration: "list.bullet.rectangle.fill"
        case .openVPN: "lock.doc.fill"
        }
    }

    /// What is in the strings, `kind.configuration.1` and so on.
    fileprivate var steps: Int { 3 }
}

/// One card for each kind of file. It opens to its own steps and its own button, one at a time.
struct ImportKinds: View {
    /// What to do with the picked files, if not simply import them.
    var picked: (() -> Void)?
    @Environment(AppModel.self) private var model
    @State private var opened: Import.Kind?

    var body: some View {
        let kinds = Import.Kind.allCases
        VStack(spacing: 3) {
            ForEach(kinds.indexed, id: \.element) { place, kind in
                KindCard(kind: kind, isOpen: opened == kind, picked: picked) {
                    withAnimation(Motion.spatial) { opened = opened == kind ? nil : kind }
                }
                .card(place, of: kinds.count, tone: opened == kind ? .surfaceHigh : .surfaceContainer)
            }
        }
        // Done, so the result is all that is left to look at.
        .onChange(of: model.told) { withAnimation(Motion.spatial) { opened = nil } }
        .onAppear {
            #if targetEnvironment(simulator)
                // For pictures: `-open configuration`.
                if let wanted = UserDefaults.standard.string(forKey: "open").flatMap(Import.Kind.init) { opened = wanted }
            #endif
        }
    }
}

private struct KindCard: View {
    var kind: Import.Kind
    var isOpen: Bool
    var picked: (() -> Void)?
    var toggle: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) { header }
                .buttonStyle(Soft(scale: 0.985))
                .sensoryFeedback(.selection, trigger: isOpen)
                .accessibilityValue(t(isOpen ? "kind.open" : "kind.shut"))
                .accessibilityIdentifier("kind.\(kind.rawValue)")
            if isOpen { detail.padding([.horizontal, .bottom], 14).transition(.opacity) }
        }
        // The steps come out from under the title instead of lying over the next card.
        .clipped()
    }

    private var header: some View {
        HStack(spacing: 14) {
            Badge(icon: kind.icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(t("kind.\(kind.rawValue).title")).font(.title2).foregroundStyle(palette[.onSurface])
                Text(t("kind.\(kind.rawValue).text")).font(.label1).foregroundStyle(palette[.onSurfaceVariant])
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.down")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(palette[.onSurfaceVariant])
                .rotationEffect(.degrees(isOpen ? 180 : 0))
                .accessibilityHidden(true)
                .padding(.trailing, 4)
        }
        .padding(14)
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(1...kind.steps, id: \.self) { number in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(verbatim: "\(number)").font(.title2).foregroundStyle(palette[.primary]).frame(minWidth: 18)
                    Text(t("kind.\(kind.rawValue).\(number)")).font(.label1).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
            ImportButton(words: t("import.choose"), kind: kind, picked: picked).padding(.top, 4)
        }
        .padding(.top, 4)
    }
}

// MARK: Choosing a file

/// Opens the file picker. The same in the first launch and in Settings. `kind` only says what was
/// asked for: any file that Loopway can read is fine.
struct ImportButton: View {
    var words: String
    var kind: Import.Kind?
    var picked: (() -> Void)?
    @Environment(AppModel.self) private var model
    @State private var isPicking = false

    var body: some View {
        Button {
            #if targetEnvironment(simulator)
                picked?()
                model.addDemo(kind)
            #else
                isPicking = true
            #endif
        } label: { Label(model.isReading ? t("import.reading") : words, systemImage: "folder.fill") }
            .buttonStyle(MaterialButton(isWide: true))
            .disabled(model.isReading || model.isDeleting)
            .accessibilityIdentifier(kind.map { "choose.\($0.rawValue)" } ?? "import")
            .fullScreenCover(isPresented: $isPicking) {
                FilePicker { urls in
                    isPicking = false
                    // Closing the picker is no mistake, so nothing is said then.
                    guard !urls.isEmpty else { return }
                    picked?()
                    let (target, wanted) = (model, kind)
                    Task {
                        // Behind the picker nobody would see the result come, and iOS shows no
                        // explanation of a problem while something else is still closing.
                        try? await Task.sleep(for: .milliseconds(500))
                        await target.add(urls, as: wanted)
                    }
                }
                .ignoresSafeArea()
            }
    }
}

/// Apple's picker, asked for a copy. SwiftUI's `fileImporter` opens the file where it lies, and
/// apps that were signed again often have no right to that: the picker closes and nothing comes.
/// The copy lies in the app's own folder and is deleted once it was read.
private struct FilePicker: UIViewControllerRepresentable {
    var done: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Everything can be tapped: iOS doesn't know `.conf` on every phone and would grey it
        // out. The app says itself when a file is the wrong one.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let done: ([URL]) -> Void

        init(done: @escaping ([URL]) -> Void) { self.done = done }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done([]) }
    }
}
