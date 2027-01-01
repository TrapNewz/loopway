import LoopwayCore
import SwiftUI

/// What the devices of the NextDNS profile looked up, new ones first as they come.
struct LookupLog: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scene
    @State private var typed = ""

    /// The line is opened again when one of these changes, and closed when the app isn't seen.
    private struct Moment: Hashable {
        var profile: String?
        var filter: NextDNS.LogFilter
        var isLive: Bool
        var isSeen: Bool
        var round: Int
        var visit: Int?
    }
    @State private var round = 0
    @State private var visit: Int?

    var body: some View {
        let log = model.nextDNS.log
        LogState { round += 1 }
        // Also a single one, if the chosen one is gone, as in the dashboard.
        if model.nextDNS.profiles.count > 1 || (log.state == .failed(.noProfile) && !model.nextDNS.profiles.isEmpty) { ProfileChips() }
        Field(prompt: t("nextdns.log.search"), text: $typed, keyboard: .URL) {}
            .accessibilityIdentifier("nextdns.log.search")
            .opacity(isCovered ? 0 : 1)
            .padding(.top, 9)
        Flow {
            ForEach([false, true], id: \.self) { isBlockedOnly in
                Chip(words: t(isBlockedOnly ? "nextdns.log.blocked" : "nextdns.log.all"), isOn: log.filter.isBlockedOnly == isBlockedOnly) {
                    log.filter.isBlockedOnly = isBlockedOnly
                }
                .accessibilityIdentifier(isBlockedOnly ? "nextdns.log.blocked" : "nextdns.log.all")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        if log.hidesDomains { Note(t("nextdns.log.hidden")) }
        // New rows only move what someone reads if the first one is above the edge. With large text
        // or many profiles it starts below the screen, and there it may move.
        Color.clear.frame(height: 1).onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY >= 0 } action: { log.isAtTop = $0 }
        // One after the other, because there can be a thousand.
        LazyVStack(spacing: 3) {
            ForEach(log.lookups) { lookup in
                LookupRow(lookup: lookup)
                    .card(place(lookup), of: 3)
                    .transition(.opacity)
            }
            end
        }
        .opacity(isCovered ? 0 : 1)
        .privacySensitive()
        .onAppear { visit = log.enter(wanted) }
        .task(id: moment) {
            await log.run(model.nextDNS.resolver, for: visit, isSeen: moment.isSeen)
        }
        // Not for every letter: NextDNS counts the questions.
        .task(id: typed) {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { log.filter.words = wanted }
        }
        .onDisappear { log.leave(visit) }
    }

    /// A space more at the end isn't another question.
    private var wanted: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Nothing of it is in the picture iOS keeps of the app for its overview.
    private var isCovered: Bool { scene == .background }

    private var moment: Moment {
        let log = model.nextDNS.log
        return Moment(profile: model.nextDNS.resolver?.profile, filter: log.filter, isLive: log.isLive, isSeen: scene != .background, round: round, visit: visit)
    }

    /// Only the ends of the list have large corners.
    private func place(_ lookup: NextDNS.Lookup) -> Int {
        let all = model.nextDNS.log.lookups
        return lookup.id == all.first?.id ? 0 : lookup.id == all.last?.id ? 2 : 1
    }

    @ViewBuilder private var end: some View {
        let log = model.nextDNS.log
        if log.lookups.isEmpty {
            if log.state == .live || log.state == .paused || log.state == .notRecording {
                Text(t(log.filter == NextDNS.LogFilter() ? "nextdns.log.empty" : "nextdns.log.nothing"))
                    .font(.label1)
                    .foregroundStyle(palette[.onSurfaceVariant])
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        } else if log.hasOlder {
            Button(t(log.hasOlderFailed ? "nextdns.log.older.failed" : log.isLoadingOlder ? "nextdns.loading" : "nextdns.log.older")) { Task { await log.loadOlder() } }
                .buttonStyle(MaterialButton(kind: .text, isWide: true))
                .disabled(log.isLoadingOlder)
                .accessibilityIdentifier("nextdns.log.older")
        }
    }
}

/// Whether new ones come, and a button to stop or go on.
private struct LogState: View {
    var again: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    /// How this iPhone gets to the internet.
    private struct Way: Equatable {
        var phase: AppModel.Phase
        var server: String?
    }

    var body: some View {
        let log = model.nextDNS.log
        StateCard(icon: icon, isGood: log.state == .live, title: title, text: text) {
            switch log.state {
            case .live, .paused, .waiting, .loading:
                Button { log.isLive.toggle() } label: {
                    Image(systemName: log.isLive ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(palette[.onSurfaceVariant])
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .background(palette[.surfaceHigh], in: Circle())
                }
                .buttonStyle(Soft(scale: 0.88))
                .sensoryFeedback(.selection, trigger: log.isLive)
                .accessibilityLabel(t(log.isLive ? "nextdns.log.pause" : "nextdns.log.continue"))
                .accessibilityIdentifier("nextdns.log.live")
            case .failed, .notRecording:
                RefreshButton(words: t("nextdns.log.again"), isTurning: false) { again() }
            }
        }
        .animation(Motion.color, value: log.state)
        // A line through a server that isn't used anymore can stay silent for minutes before it
        // ends. And without a way there was no log, but now there may be one.
        .onChange(of: Way(phase: model.phase, server: model.status?.server)) { again() }
        if log.state == .notRecording, let profile = model.nextDNS.resolver?.profile, let page = URL(string: "https://my.nextdns.io/\(profile)/settings") {
            Link(destination: page) { Label(t("nextdns.log.open"), systemImage: "arrow.up.right") }
                .buttonStyle(MaterialButton(kind: .tonal, isWide: true))
                .padding(.top, 9)
        }
    }

    private var icon: String {
        switch model.nextDNS.log.state {
        case .live: "dot.radiowaves.left.and.right"
        case .paused: "pause.fill"
        case .loading, .waiting: "ellipsis"
        case .notRecording: "minus"
        case .failed: "exclamationmark"
        }
    }

    private var title: String {
        switch model.nextDNS.log.state {
        case .live: t("nextdns.log.live")
        case .paused: t("nextdns.log.paused")
        case .loading: t("nextdns.loading")
        case .waiting: t("nextdns.log.waiting")
        case .notRecording: t("nextdns.log.off")
        case .failed: t("nextdns.log.failed")
        }
    }

    private var text: String {
        let log = model.nextDNS.log
        return switch log.state {
        case .live where log.held > 0: t(log.held == 1 ? "nextdns.log.held.one" : "nextdns.log.held", log.held)
        case .live: t("nextdns.log.live.text")
        case .paused: t("nextdns.log.paused.text")
        case .loading, .waiting: t("nextdns.log.waiting.text")
        case .notRecording: t("nextdns.log.off.text")
        case .failed(let problem): words(for: problem)
        }
    }
}

private struct LookupRow: View {
    var lookup: NextDNS.Lookup
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(palette[lookup.verdict == .blocked || lookup.verdict == .failed ? .error : .onSurfaceVariant])
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: lookup.domain ?? t("nextdns.log.noName")).foregroundStyle(palette[.onSurface]).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                if let why { Text(verbatim: why).font(.small).foregroundStyle(palette[.onSurfaceVariant]).lineLimit(3) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(time).font(.small).monospacedDigit().foregroundStyle(palette[.onSurfaceVariant]).fixedSize()
        }
        .font(.label1)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        switch lookup.verdict {
        case .plain: "arrow.right"
        case .blocked: "hand.raised.fill"
        case .allowed: "checkmark"
        case .rewritten: "arrow.triangle.branch"
        case .failed: "exclamationmark"
        }
    }

    /// Why it was blocked, and which device asked.
    private var why: String? {
        let by = lookup.reasons.formatted(.list(type: .and).locale(Words.locale))
        let verdict: String? = switch lookup.verdict {
        case .plain: nil
        case .blocked: by.isEmpty ? t("nextdns.blocked") : t("nextdns.log.by", by)
        case .allowed: by.isEmpty ? t("nextdns.allowed") : t("nextdns.log.allowed", by)
        case .rewritten: t("nextdns.log.rewritten")
        case .failed: t("nextdns.log.noAnswer")
        }
        let parts = [verdict, lookup.device].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    /// With seconds, and with the day if it isn't today.
    private var time: String {
        let clock = Date.FormatStyle.dateTime.hour().minute().second().locale(Words.locale)
        let time = lookup.date.formatted(clock)
        return Calendar.current.isDateInToday(lookup.date) ? time : lookup.date.formatted(.dateTime.day().month(.abbreviated).locale(Words.locale)) + "\n" + time
    }
}
