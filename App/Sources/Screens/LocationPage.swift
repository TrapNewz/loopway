import LoopwayCore
import SwiftUI

/// Which servers are near, and a button to look again. One quiet line, on Home and under Smart.
/// It always has the same height, so that nothing around it moves when the words change.
struct PlaceLine: View {
    var ink = Tone.onSurfaceVariant
    var paper = Tone.surfaceContainer
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 4) {
            switch model.whereabouts {
            case .unasked:
                pill(t("place.ask"), "location", id: "place.ask") { Task { await model.refreshPlace() } }
            case .denied:
                pill(t("place.denied"), "arrow.up.right", id: "place.settings") { openURL.settings() }
            case .off:
                line
            case .searching, .near, .found, .failed:
                line
                PlaceRefresh(paper: paper)
            }
        }
        .frame(minHeight: 44)
        .animation(Motion.color, value: model.whereabouts)
    }

    private var line: some View {
        Text(Sentences.whereabouts(model))
            .font(.label1)
            .foregroundStyle(palette[ink])
            .contentTransition(.opacity)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("whereabouts")
    }

    private func pill(_ words: String, _ icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(words, systemImage: icon)
                .font(.label1)
                .foregroundStyle(palette[ink])
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .background(palette[paper], in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(Soft(scale: 0.94))
        .accessibilityIdentifier(id)
    }
}

/// Checks where the phone is, and says what came of it.
struct PlaceRefresh: View {
    var paper = Tone.surfaceHigh
    @Environment(AppModel.self) private var model

    var body: some View {
        RefreshButton(words: t("place.refresh"), isTurning: model.isRefreshing, paper: paper) {
            await model.refreshPlace()
            AccessibilityNotification.Announcement(Sentences.whereabouts(model)).post()
        }
        .accessibilityIdentifier("place.refresh")
    }
}

extension OpenURLAction {
    /// The page of this app in the iPhone's settings.
    @MainActor func settings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { self(url) }
    }
}

struct LocationPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        SwitchRow(title: t("location.use"), text: t("location.use.text"), isOn: Binding { model.usesLocation } set: { model.useLocation($0) })
            .accessibilityIdentifier("location.use")
        Note(t("location.note"))
        if model.settings.mode.hasVPN {
            StateCard(icon: icon, isGood: isNear, title: Sentences.whereabouts(model), text: text) { trailing }
                .animation(Motion.color, value: model.whereabouts)
            action
            // Not while iOS is still asking: nobody has chosen anything yet.
            if model.isAllowedOnce, !model.isRefreshing {
                Note(t("location.once") + (isNear ? " " + t("location.once.place") : ""))
                Button(t("place.denied")) { openURL.settings() }.buttonStyle(MaterialButton(kind: .tonal, isWide: true)).accessibilityIdentifier("location.once")
            }
        }
        Note(t("location.vpn"))
    }

    private var isNear: Bool {
        switch model.whereabouts {
        case .near, .found: true
        default: false
        }
    }

    private var icon: String {
        switch model.whereabouts {
        case .off, .denied: "location.slash.fill"
        case .unasked: "location"
        case .searching, .near, .found, .failed: "location.fill"
        }
    }

    private var text: String? {
        switch model.whereabouts {
        case .near(_, let date), .found(let date): t("location.checked", Sentences.time(date))
        case .searching: t("location.searching")
        case .unasked, .denied: t("location.zone")
        // An older place may still count, so this doesn't say that the time zone decides.
        case .failed: t("location.failed")
        // The title says it already.
        case .off: nil
        }
    }

    @ViewBuilder private var trailing: some View {
        switch model.whereabouts {
        case .searching, .near, .found, .failed: PlaceRefresh()
        case .off, .unasked, .denied: EmptyView()
        }
    }

    @ViewBuilder private var action: some View {
        switch model.whereabouts {
        case .unasked:
            Button(t("place.ask")) { Task { await model.refreshPlace() } }
                .buttonStyle(MaterialButton(isWide: true))
                .padding(.top, 9)
        case .denied:
            Button(t("place.denied")) { openURL.settings() }
                .buttonStyle(MaterialButton(isWide: true))
                .padding(.top, 9)
        case .off, .searching, .near, .found, .failed: EmptyView()
        }
    }
}

extension Sentences {
    /// The nearest city with a server, never the user's own: Loopway doesn't know more.
    static func whereabouts(_ model: AppModel) -> String {
        switch model.whereabouts {
        case .off: t("place.off")
        // iOS forgot "Allow Once", and the place from then doesn't count anymore.
        case .unasked: t(model.isAllowedOnce ? "place.unknown" : "place.unasked")
        case .searching: t("place.searching")
        case .near(let city, _): t("place.near", Names.city(city))
        // None of the servers says where it is, so there is no nearest.
        case .found: t("place.found")
        case .denied: t("place.notAllowed")
        case .failed: t("place.failed")
        }
    }

    /// "2:31 PM", with the day if it isn't today.
    static func time(_ date: Date) -> String {
        let clock = Date.FormatStyle.dateTime.hour().minute().locale(Words.locale)
        guard !Calendar.current.isDateInToday(date) else { return date.formatted(clock) }
        return date.formatted(clock.month(.abbreviated).day())
    }
}
