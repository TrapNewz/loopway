import Accessibility
import LoopwayCore
import SwiftUI

// The bars are drawn here and not with Swift Charts: on iOS 27 that leaves out some bars and
// draws others too thin (Apple's forum, threads 835801 and 830677).

/// Lookups over time. What was blocked is the lower part of each bar, with a gap above it, so
/// that nobody has to tell colours apart.
struct ChartCard: View {
    var dashboard: NextDNS.Dashboard
    var isLoaded: Bool
    @Environment(\.palette) private var palette
    /// The bar that was tapped.
    @State private var chosen: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(caption)
                .font(.label1)
                .foregroundStyle(palette[.onSurfaceVariant])
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            // The same height with and without bars.
            QueryBars(slots: slots, chosen: picked, choose: { chosen = $0 })
                .frame(height: 150)
                .overlay { if isLoaded, slots.isEmpty { empty } }
                .accessibilityElement()
                .accessibilityLabel(t("nextdns.chart"))
                .accessibilityValue(summary)
                .accessibilityChartDescriptor(QueryWords(dashboard: dashboard))
            ends
            legend
        }
        .padding(18)
        .card()
        .padding(.top, 9)
        .onChange(of: dashboard.range) { chosen = nil }
    }

    private var slots: [NextDNS.Slot] { dashboard.total > 0 ? dashboard.slots : [] }

    /// With new numbers the tapped bar may be gone. Then none is.
    private var picked: Date? { slots.contains { $0.start == chosen } ? chosen : nil }

    /// Without bars. If there were queries, only the bars couldn't be loaded.
    private var nothing: String { dashboard.total > 0 ? t("nextdns.notLoaded") : t("nextdns.empty") }

    private var empty: some View {
        Text(nothing).foregroundStyle(palette[.onSurfaceVariant]).multilineTextAlignment(.center)
    }

    /// The numbers of the tapped bar, or how high the highest one is.
    private var caption: String {
        if let slot = slots.first(where: { $0.start == picked }) { return QueryWords(dashboard: dashboard).text(slot) }
        guard let most = slots.map(\.total).max() else { return t("nextdns.chart") }
        return t(dashboard.range == .day ? "nextdns.chart.most" : "nextdns.chart.most.daily", most.formatted(.number.locale(Words.locale)))
    }

    private var summary: String {
        guard isLoaded else { return t("nextdns.notLoaded") }
        guard let most = slots.max(by: { $0.total < $1.total }) else { return nothing }
        return t("nextdns.chart.summary", QueryWords(dashboard: dashboard).text(most))
    }

    private var ends: some View {
        HStack {
            Text(label(slots.first))
            Spacer(minLength: 8)
            // One bar has one time, and needs it only once.
            if slots.count != 1 { Text(label(slots.last)) }
        }
        .font(.small)
        .foregroundStyle(palette[.onSurfaceVariant])
        .accessibilityHidden(true)
    }

    private func label(_ slot: NextDNS.Slot?) -> String {
        // A space keeps the height of the line.
        slot.map { QueryWords(dashboard: dashboard).time($0.start) } ?? " "
    }

    private var legend: some View {
        Flow(spacing: 16) {
            sign(.primary, t("nextdns.blocked"))
            sign(.outlineVariant, t("nextdns.allowed"))
        }
        .accessibilityHidden(true)
    }

    private func sign(_ tone: Tone, _ words: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(palette[tone]).frame(width: 10, height: 10)
            Text(words).font(.small).foregroundStyle(palette[.onSurfaceVariant])
        }
    }
}

private struct QueryBars: View {
    var slots: [NextDNS.Slot]
    var chosen: Date?
    var choose: (Date?) -> Void

    var body: some View {
        let most = Double(max(1, slots.map(\.total).max() ?? 1))
        GeometryReader { area in
            HStack(alignment: .bottom, spacing: slots.count > 40 ? 1 : 3) {
                ForEach(slots) { slot in
                    Bar(
                        allowed: Double(slot.total - slot.blocked) / most * area.size.height,
                        blocked: Double(slot.blocked) / most * area.size.height,
                        isQuiet: chosen != nil && chosen != slot.start)
                }
            }
            .frame(width: area.size.width, height: area.size.height, alignment: .bottom)
            .contentShape(Rectangle())
            // One bar is too narrow for a finger, so the nearest one counts.
            .onTapGesture { point in tap(at: point.x / max(1, area.size.width)) }
        }
        .animation(Motion.spatial, value: slots)
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private func tap(at part: Double) {
        guard !slots.isEmpty else { return }
        let place = min(slots.count - 1, max(0, Int(part * Double(slots.count))))
        let start = slots[place].start
        withAnimation(Motion.color) { choose(chosen == start ? nil : start) }
    }

    private struct Bar: View {
        var allowed: Double
        var blocked: Double
        var isQuiet: Bool
        @Environment(\.palette) private var palette

        var body: some View {
            VStack(spacing: 2) {
                piece(allowed - (blocked > 0 ? 2 : 0), .outlineVariant)
                piece(blocked, .primary)
            }
            .frame(maxWidth: 24)
            .frame(maxWidth: .infinity)
            .opacity(isQuiet ? 0.4 : 1)
        }

        @ViewBuilder private func piece(_ height: Double, _ tone: Tone) -> some View {
            // Even a little has to be seen.
            if height > 0 {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(palette[tone]).frame(height: max(2, height))
            }
        }
    }
}

/// The chart for VoiceOver, which can read it bar by bar or play it as a sound.
private struct QueryWords: AXChartDescriptorRepresentable {
    var dashboard: NextDNS.Dashboard

    func makeChartDescriptor() -> AXChartDescriptor {
        let slots = dashboard.slots
        let names = slots.map { self.time($0.start) }
        let most = Double(max(1, slots.map(\.total).max() ?? 1))
        let times = AXCategoricalDataAxisDescriptor(title: t("nextdns.range"), categoryOrder: names)
        let queries = AXNumericDataAxisDescriptor(title: t("nextdns.queries"), range: 0...most, gridlinePositions: []) { value in
            Int(value).formatted(.number.locale(Words.locale))
        }
        let all = AXDataSeriesDescriptor(
            name: t("nextdns.queries"), isContinuous: false,
            dataPoints: zip(names, slots).map { name, slot in AXDataPoint(x: name, y: Double(slot.total)) })
        let blocked = AXDataSeriesDescriptor(
            name: t("nextdns.blocked"), isContinuous: false,
            dataPoints: zip(names, slots).map { name, slot in AXDataPoint(x: name, y: Double(slot.blocked)) })
        return AXChartDescriptor(
            title: t("nextdns.chart"), summary: nil, xAxis: times, yAxis: queries, additionalAxes: [], series: [all, blocked])
    }

    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let new = makeChartDescriptor()
        descriptor.xAxis = new.xAxis
        descriptor.yAxis = new.yAxis
        descriptor.series = new.series
    }

    /// "Mon 3 PM: 120 lookups, 14 blocked"
    func text(_ slot: NextDNS.Slot) -> String {
        let number = { (value: Int) in value.formatted(.number.locale(Words.locale)) }
        return t("nextdns.chart.slot", time(slot.start), number(slot.total), number(slot.blocked))
    }

    func time(_ date: Date) -> String {
        let style = Date.FormatStyle.dateTime.locale(Words.locale)
        // A week begins and ends with the same weekday, so the number of the day has to be there.
        let day = switch dashboard.range {
        case .day: style.weekday(.abbreviated).hour()
        case .week: style.weekday(.abbreviated).day()
        case .month: style.month(.abbreviated).day()
        }
        return date.formatted(day)
    }
}
