import SwiftUI

/// Gives way a little under a finger. For cards and rows.
struct Soft: ButtonStyle {
    var scale = 0.975

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !Motion.isReduced ? scale : 1)
            .opacity(configuration.isPressed && Motion.isReduced ? 0.7 : 1)
            .animation(Motion.fast, value: configuration.isPressed)
    }
}

/// A button that squares off while it is pressed.
struct MaterialButton: ButtonStyle {
    enum Kind { case filled, tonal, text, danger }

    var kind = Kind.filled
    var isWide = false
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: isWide ? .infinity : nil, minHeight: 56)
            .foregroundStyle(ink)
            .background(paper, in: RoundedRectangle(cornerRadius: configuration.isPressed ? 14 : 28, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Rectangle())
            .animation(Motion.fast, value: configuration.isPressed)
    }

    private var ink: Color {
        switch kind {
        case .filled: palette[.onPrimary]
        case .tonal: palette[.onSecondaryContainer]
        case .text: palette[.primary]
        case .danger: palette[.onErrorContainer]
        }
    }

    private var paper: Color {
        switch kind {
        case .filled: palette[.primary]
        case .tonal: palette[.secondaryContainer]
        case .text: .clear
        case .danger: palette[.errorContainer]
        }
    }
}

/// Material's switch: the knob grows when it is on.
struct MaterialSwitch: ToggleStyle {
    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 16) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                Capsule()
                    .fill(isOn ? palette[.primary] : palette[.surfaceHighest])
                    .strokeBorder(isOn ? .clear : palette[.outline], lineWidth: 2)
                    .frame(width: 52, height: 32)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle()
                            .fill(isOn ? palette[.onPrimary] : palette[.outline])
                            .overlay {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(palette[.primary])
                                    .opacity(isOn ? 1 : 0)
                            }
                            .frame(width: isOn ? 24 : 16, height: isOn ? 24 : 16)
                            .padding(.horizontal, isOn ? 4 : 8)
                    }
            }
            .animation(Motion.fast, value: isOn)
        }
        .buttonStyle(Soft(scale: 0.99))
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// A filter. Round while it is chosen.
struct Chip: View {
    var words: String
    var isOn: Bool
    var action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Text(words)
                .font(.label1)
                .foregroundStyle(isOn ? palette[.onPrimary] : palette[.onSurface])
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: 40)
                .background(
                    isOn ? palette[.primary] : palette[.surfaceHigh],
                    in: RoundedRectangle(cornerRadius: isOn ? 20 : 12, style: .continuous))
                .padding(.vertical, 2)
        }
        .buttonStyle(Soft(scale: 0.94))
        .animation(Motion.fast, value: isOn)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Rows that belong together: one group, large corners outside, small ones between them.
struct CardGroup: ViewModifier {
    var isFirst: Bool
    var isLast: Bool
    var tone = Tone.surfaceContainer
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        let (large, little) = (24.0, 6.0)
        content.background(
            palette[tone],
            in: UnevenRoundedRectangle(
                topLeadingRadius: isFirst ? large : little, bottomLeadingRadius: isLast ? large : little,
                bottomTrailingRadius: isLast ? large : little, topTrailingRadius: isFirst ? large : little, style: .continuous))
    }
}

extension View {
    func card(_ place: Int = 0, of count: Int = 1, tone: Tone = .surfaceContainer) -> some View {
        modifier(CardGroup(isFirst: place == 0, isLast: place == count - 1, tone: tone))
    }
}

/// An icon in a soft shape of its own.
struct Badge: View {
    var icon: String
    var isStrong = false
    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .body) private var size = 44

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: min(size, 64) * 0.42, weight: .semibold))
            .foregroundStyle(isStrong ? palette[.onPrimary] : palette[.onSecondaryContainer])
            .frame(width: min(size, 64), height: min(size, 64))
            .background(isStrong ? palette[.primary] : palette[.secondaryContainer], in: MorphShape(square: 0, wave: 0.045, scallops: 8))
            .accessibilityHidden(true)
    }
}

/// Text above a group.
struct Heading: View {
    var words: String
    @Environment(\.palette) private var palette

    var body: some View {
        Text(words)
            .font(.label1)
            .foregroundStyle(palette[.primary])
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.top, 20)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Wraps chips onto as many lines as they need.
struct Flow: Layout {
    var spacing = 8.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, place(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func place(_ subviews: Subviews, width: Double) -> (points: [CGPoint], size: CGSize) {
        var (x, y, line, widest) = (0.0, 0.0, 0.0, 0.0)
        var points: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { (x, y, line) = (0, y + line + spacing, 0) }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            (line, widest) = (max(line, size.height), max(widest, x - spacing))
        }
        return (points, CGSize(width: widest, height: y + line))
    }
}
