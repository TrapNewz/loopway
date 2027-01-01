import SwiftUI

/// Material's names for what a colour is for. The order is the one in `paletteTable`.
enum Tone: Int, CaseIterable {
    case primary, onPrimary, primaryContainer, onPrimaryContainer, secondaryContainer, onSecondaryContainer
    case tertiary, tertiaryContainer, onTertiaryContainer, error, errorContainer, onErrorContainer
    case surface, surfaceLow, surfaceContainer, surfaceHigh, surfaceHighest
    case onSurface, onSurfaceVariant, outline, outlineVariant
}

struct Palette: Equatable {
    private var colors: [Color]
    /// A check or a round mark on `secondaryContainer`. With more contrast that is dark, and `primary` as well.
    let mark: Color

    subscript(_ tone: Tone) -> Color { colors[tone.rawValue] }

    init(_ choice: ColorChoice, isDark: Bool, isBlack: Bool = false, isStrong: Bool = false) {
        let name = "\(choice.rawValue)-\(isDark ? "dark" : "light")\(isStrong ? "-strong" : "")"
        let values = paletteTable[name] ?? []
        colors = Tone.allCases.map { tone in
            let value = tone.rawValue < values.count ? values[tone.rawValue] : 0x808080
            return Color(value, dimmed: isDark && isBlack ? Self.black[tone] ?? 1 : 1)
        }
        mark = colors[(isStrong ? Tone.onSecondaryContainer : .primary).rawValue]
    }

    /// What lies higher stays a bit lighter, or nobody would see where a card ends.
    private static let black: [Tone: Double] = [
        .surface: 0, .surfaceLow: 0.45, .surfaceContainer: 0.6, .surfaceHigh: 0.7, .surfaceHighest: 0.85,
    ]
}

extension Color {
    fileprivate init(_ value: UInt32, dimmed part: Double = 1) {
        let piece = { (shift: UInt32) in Double(value >> shift & 0xFF) / 255 * part }
        self.init(.sRGB, red: piece(16), green: piece(8), blue: piece(0))
    }
}

enum ColorChoice: String, CaseIterable, Identifiable {
    case lagoon, sky, fern, iris, rose, ember, honey, mocha

    var id: Self { self }
}

extension EnvironmentValues {
    @Entry var palette = Palette(.lagoon, isDark: false)
}

/// How the app looks, chosen in Settings.
@MainActor @Observable
final class Look {
    enum Mode: String, CaseIterable { case system, light, dark }

    var mode: Mode { didSet { save(mode.rawValue, "look.mode") } }
    var color: ColorChoice { didSet { save(color.rawValue, "look.color") } }
    /// Dark is really black then, which saves power on an iPhone's screen.
    var isBlack: Bool { didSet { UserDefaults.standard.set(isBlack, forKey: "look.black") } }

    init() {
        let saved = UserDefaults.standard
        mode = saved.string(forKey: "look.mode").flatMap(Mode.init) ?? .system
        color = saved.string(forKey: "look.color").flatMap(ColorChoice.init) ?? .lagoon
        isBlack = saved.bool(forKey: "look.black")
    }

    private func save(_ value: String, _ key: String) { UserDefaults.standard.set(value, forKey: key) }
}

/// Puts the right palette into the environment and the phone's own parts into the right mode.
struct Themed<Content: View>: View {
    var look: Look
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var system
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let palette = Palette(look.color, isDark: scheme == .dark, isBlack: look.isBlack, isStrong: contrast == .increased)
        content
            .environment(\.palette, palette)
            .environment(\.colorScheme, scheme)
            .foregroundStyle(palette[.onSurface])
            .tint(palette[.primary])
            .font(.body1)
            .animation(Motion.color, value: palette)
            // For the clock and the keyboard.
            .preferredColorScheme(look.mode == .system ? nil : scheme)
    }

    private var scheme: ColorScheme {
        switch look.mode {
        case .system: system
        case .light: .light
        case .dark: .dark
        }
    }
}

// MARK: Type

extension Font {
    /// Google Sans Flex (OFL), in sizes that follow the phone's text size.
    private static func google(_ size: CGFloat, _ weight: Font.Weight, _ style: Font.TextStyle) -> Font {
        .custom("GoogleSansFlex-Regular", size: size, relativeTo: style).weight(weight)
    }

    static let display = google(40, .semibold, .largeTitle)
    static let headline1 = google(30, .semibold, .title)
    static let title1 = google(20, .semibold, .title3)
    static let title2 = google(17, .semibold, .headline)
    static let body1 = google(16, .regular, .body)
    static let label1 = google(15, .medium, .subheadline)
    static let small = google(13, .medium, .footnote)
}
