import LoopwayCore
import SwiftUI

// MARK: The pill and its list

/// The profile in use. A tap opens all of them.
struct ProfilePill: View {
    /// `home` or `files`.
    var id: String
    @Environment(AppModel.self) private var model
    @Environment(Dropdown.self) private var dropdown
    @Environment(\.palette) private var palette
    @AccessibilityFocusState private var isFocused: Bool

    var body: some View {
        Button { dropdown.open(id) } label: {
            ProfileLabel(isOpen: false).background(palette[.surfaceContainer], in: Capsule())
        }
        .buttonStyle(Soft(scale: 0.96))
        .opens(id, dropdown)
        .accessibilityLabel(t("profile.current", model.name(of: model.profile)))
        .accessibilityHint(t("profile.hint"))
        .accessibilityFocused($isFocused)
        // VoiceOver goes on where it was, unless something else comes now.
        .onChange(of: dropdown.source) { old, new in if old == id, new == nil, model.edits == nil, model.asksLogin == nil { isFocused = true } }
        .accessibilityIdentifier("profiles")
    }
}

/// The same in the pill and on top of its list.
private struct ProfileLabel: View {
    var isOpen: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        NoWider(than: 320) {
            HStack(spacing: 8) {
                // The end often says what makes two names different.
                Text(model.name(of: model.profile)).font(.title2).lineLimit(size.isAccessibilitySize ? 2 : 1).truncationMode(.middle).contentTransition(.opacity)
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .bold))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(palette[.onSurface])
            .padding(.leading, 20)
            .padding(.trailing, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// As wide as its words, up to a limit. A frame with a limit takes all of it, also for a short name.
private struct NoWider: Layout {
    var width: Double

    init(than width: Double) { self.width = width }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: min(proposal.width ?? width, width), height: proposal.height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Every profile, a check at the one in use, and a way to make another.
struct ProfileDropdown: View {
    @Environment(AppModel.self) private var model
    @Environment(Dropdown.self) private var dropdown
    @Environment(\.palette) private var palette
    @Namespace private var mark
    @AccessibilityFocusState private var isFocused: Bool

    var body: some View {
        DropdownLayer(dropdown: dropdown, shown: model.profiles.active) {
            Button { dropdown.close() } label: { ProfileLabel(isOpen: dropdown.progress > 0.5).animation(Motion.spatial, value: dropdown.progress > 0.5) }
                .buttonStyle(Soft(scale: 0.96))
                .accessibilityLabel(t("profile.current", model.name(of: model.profile)))
                .accessibilityHint(t("close"))
                .accessibilityFocused($isFocused)
                .accessibilityIdentifier("profiles.close")
        } content: {
            // Not a lazy one: that only guesses how high it is, and the paper has to fit.
            VStack(spacing: 2) {
                ForEach(model.profiles.all) { profile in row(profile).matchedGeometryEffect(id: profile.id, in: mark) }
                new
            }
            // One for all, below them, so that it never lies over a name on its way.
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(palette[.secondaryContainer]).matchedGeometryEffect(id: model.profiles.active, in: mark, isSource: false)
            }
            .padding(8)
        }
        .onAppear { isFocused = true }
    }

    private func row(_ profile: Profile) -> some View {
        let isOn = profile.id == model.profiles.active
        return Button { pick(profile) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.name(of: profile)).font(.title2).lineLimit(2).truncationMode(.middle)
                    Text(Sentences.profile(profile, model)).font(.label1).foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurfaceVariant])
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Keeps its room, so that no name breaks anew when the check moves.
                ZStack {
                    if isOn {
                        Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundStyle(palette.mark).matchedGeometryEffect(id: "check", in: mark)
                    }
                }
                .frame(width: 24)
                .accessibilityHidden(true)
            }
            .foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurface])
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 60)
        }
        .buttonStyle(Soft(scale: 0.98))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("profile:\(model.name(of: profile))")
    }

    private var new: some View {
        Button {
            dropdown.close()
            model.edit(nil)
        } label: {
            HStack(spacing: 12) {
                Text(t("profile.new")).font(.title2).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "plus").font(.system(size: 17, weight: .bold)).frame(width: 24).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(palette[.primary])
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
        }
        .buttonStyle(Soft(scale: 0.98))
        .accessibilityIdentifier("profile.new")
    }

    private func pick(_ profile: Profile) {
        guard !dropdown.isLeaving else { return }
        model.use(profile: profile.id)
        // The question for a login comes over it.
        guard model.asksLogin == nil, profile.id == model.profiles.active else { return dropdown.close() }
        Task {
            // Long enough to see the check arrive.
            try? await Task.sleep(for: .milliseconds(Motion.isReduced ? 150 : 280))
            dropdown.close()
        }
    }
}

// MARK: In Settings

/// All of them, to pick one, to change them and to make new ones.
struct ProfilesPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        let all = model.profiles.all
        LazyVStack(spacing: 3) {
            ForEach(all.indexed, id: \.element.id) { place, profile in
                row(profile).card(place, of: all.count, tone: profile.id == model.profiles.active ? .secondaryContainer : .surfaceContainer)
            }
        }
        Button { model.edit(nil) } label: { Label(t("profile.new"), systemImage: "plus") }
            .buttonStyle(MaterialButton(kind: .tonal, isWide: true))
            .accessibilityIdentifier("profile.new")
            .padding(.top, 9)
        Note(t("profile.note"))
    }

    private func row(_ profile: Profile) -> some View {
        let isOn = profile.id == model.profiles.active
        let name = model.name(of: profile)
        return HStack(spacing: 6) {
            PickRow(title: name, text: Sentences.profile(profile, model), isOn: isOn) { model.use(profile: profile.id) }
                .accessibilityIdentifier("use.profile:\(name)")
            Button { model.edit(profile.id) } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurfaceVariant])
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(Soft(scale: 0.85))
            .accessibilityLabel(t("profile.change", name))
            .accessibilityIdentifier("edit:\(name)")
        }
        .padding(.trailing, 8)
    }
}

/// One of several, with a round mark, and room for a button beside it. What is felt comes from `RootScreen`:
/// several can go on at once, also behind the list.
struct PickRow: View {
    var title: String
    var text: String
    var more: String?
    var isOn: Bool
    var action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: isOn ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isOn ? palette.mark : palette[.outline])
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    // The end says what kind it is, so a long name loses its middle.
                    Text(title).font(.title2).foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurface]).lineLimit(2).truncationMode(.middle)
                    Group {
                        Text(text)
                        if let more { Text(more) }
                    }
                    .font(.label1)
                    .foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurfaceVariant])
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 18)
            .padding(.vertical, 12)
        }
        .buttonStyle(Soft(scale: 0.985))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: One of them

/// The screen below, with the colors that a sheet doesn't get by itself.
struct ProfileSheet: View {
    var draft: AppModel.ProfileDraft
    @Environment(AppModel.self) private var model

    var body: some View {
        Themed(look: model.look) { ProfileScreen(draft: draft) }.environment(model).presentationDragIndicator(.visible)
    }
}

struct ProfileScreen: View {
    var draft: AppModel.ProfileDraft
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var profile: Profile
    @State private var name: String
    @State private var isDone = false

    init(draft: AppModel.ProfileDraft) {
        self.draft = draft
        _profile = State(wrappedValue: draft.profile)
        _name = State(wrappedValue: draft.profile.name ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                Text(t(draft.isNew ? "profile.new" : "profile.edit")).font(.headline1).accessibilityAddTraits(.isHeader).accessibilityIdentifier("profile").padding(.bottom, 9)
                // Without one it is called like its files, and that shows here.
                Field(prompt: isComplete ? model.name(of: unnamed) : t("profile.name"), label: t("profile.name"), text: $name, capitals: .sentences) {}
                    .accessibilityIdentifier("profile.name")
                Heading(words: t("profile.way"))
                ForEach(Mode.Way.allCases.indexed, id: \.element) { place, way in
                    ChoiceCard(title: t("way.\(way.rawValue)"), isOn: profile.mode.way == way, place: place, count: Mode.Way.allCases.count) {
                        withAnimation(Motion.spatial) { profile.mode = Mode(way, hasLoopback: hasLoopback) }
                    }
                    .accessibilityIdentifier("profile.way.\(way.rawValue)")
                }
                if profile.mode.way == .vpn { files.transition(.opacity) }
                Button(t(draft.isNew ? "profile.create" : "profile.save"), action: save)
                    .buttonStyle(MaterialButton(isWide: true))
                    .disabled(!isComplete)
                    .accessibilityIdentifier("profile.save")
                    .padding(.top, 18)
                Button(t("cancel")) { dismiss() }.buttonStyle(MaterialButton(kind: .text, isWide: true)).accessibilityIdentifier("profile.cancel")
                Note(t("profile.keeps"))
                if !draft.isNew, model.profiles.all.count > 1 {
                    AskedTwice(words: t("profile.delete"), question: question, yes: t("profile.delete.yes")) {
                        dismiss()
                        // As below. The question would also change its words while it closes.
                        try? await Task.sleep(for: .milliseconds(500))
                        model.remove(profile: draft.profile.id)
                    }
                    .padding(.top, 18)
                }
            }
            .frame(maxWidth: 480)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { palette[.surface].ignoresSafeArea() }
    }

    @ViewBuilder private var files: some View {
        let all = model.library.files
        Heading(words: t("profile.files"))
        if all.isEmpty { Note(t("profile.files.none")) }
        LazyVStack(spacing: 3) {
            ForEach(all.indexed, id: \.element.id) { place, file in
                let isOn = profile.files.contains(file.name)
                Button { withAnimation(Motion.spatial) { if isOn { profile.files.removeAll { $0 == file.name } } else { profile.files.append(file.name) } } } label: {
                    HStack(spacing: 14) {
                        Image(systemName: isOn ? "checkmark.square.fill" : "square")
                            .font(.system(size: 22))
                            .foregroundStyle(isOn ? palette.mark : palette[.outline])
                            .contentTransition(.symbolEffect(.replace))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.name ?? t("files.earlier")).font(.title2).lineLimit(2).truncationMode(.middle)
                            Text(Sentences.servers(file.content.servers.count)).font(.label1).foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurfaceVariant])
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurface])
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .card(place, of: all.count, tone: isOn ? .secondaryContainer : .surfaceContainer)
                }
                .buttonStyle(Soft(scale: 0.985))
                .sensoryFeedback(.selection, trigger: isOn)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("profile.file:\(file.name ?? t("files.earlier"))")
            }
        }
    }

    private var question: String {
        let title = t("profile.delete.sure", model.name(of: draft.profile))
        guard draft.profile.id == model.profiles.active else { return "\(title) \(t("profile.delete.text"))" }
        return "\(title) \(t("profile.delete.used", model.name(of: model.next(after: draft.profile.id)))) \(t("profile.delete.text"))"
    }

    /// Kept while another way is looked at, which may have none.
    private var hasLoopback: Bool { profile.mode.way == .loopback ? draft.profile.mode.hasLoopback : profile.mode.hasLoopback }

    private var isComplete: Bool { profile.mode.way != .vpn || !profile.files.isEmpty }

    /// A new one that isn't for a VPN has no files, and isn't called like one that was ticked before.
    private var wanted: Profile {
        var wanted = profile
        if draft.isNew, profile.mode.way != .vpn { wanted.files = [] }
        return wanted
    }

    private var unnamed: Profile {
        var unnamed = wanted
        unnamed.name = nil
        return unnamed
    }

    private func save() {
        guard isComplete, !isDone else { return }
        isDone = true
        var new = wanted
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        new.name = typed.isEmpty ? nil : String(typed.prefix(80))
        let target = model
        dismiss()
        Task {
            // A question for a login can't come while this is still closing.
            try? await Task.sleep(for: .milliseconds(500))
            target.save(new)
        }
    }
}

extension Sentences {
    static func servers(_ count: Int) -> String { count == 1 ? t("servers.one") : t("servers.count", count) }

    /// What a profile is, in a line under its name.
    static func profile(_ profile: Profile, _ model: AppModel) -> String {
        guard profile.mode.hasVPN else { return t("mode.\(profile.mode.rawValue)") }
        let servers = servers(model.counts[profile.id] ?? 0)
        return profile.files.isEmpty ? t("files.none") : profile.files.count == 1 ? servers : t("profile.several", profile.files.count, servers)
    }
}

extension AppModel {
    /// What the user called it, or else what is in it.
    func name(of profile: Profile) -> String {
        if let name = profile.name { return name }
        let files = profile.files
        guard let first = files.first.map({ $0.map(short) ?? t("files.earlier") }) else { return profile.mode.hasVPN ? t("profile.first") : t("way.\(profile.mode.way.rawValue)") }
        if files.count == 1 { return first }
        return files.count == library.files.count ? t("profile.all") : t("profile.more", first, files.count - 1)
    }

    /// `home.conf` is `home`, as long as no other file is called that as well.
    private func short(_ name: String) -> String {
        let text = (name as NSString).deletingPathExtension
        let isShared = library.names.contains { other in other != name && other.map { ($0 as NSString).deletingPathExtension } == text }
        return text.isEmpty || isShared ? name : text
    }
}
