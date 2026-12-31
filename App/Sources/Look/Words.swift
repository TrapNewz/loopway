import Foundation
import LoopwayCore
import Synchronization

/// The language chosen in Settings, or the phone's.
enum Words {
    enum Language: String, CaseIterable { case system, en, fr }

    private struct Chosen {
        var bundle: Bundle
        var code: String
    }
    private static let chosen = Mutex(find(.system))

    static func use(_ language: Language) { chosen.withLock { $0 = find(language) } }

    static var code: String { chosen.withLock(\.code) }
    static var isFrench: Bool { code == "fr" }
    static var locale: Locale {
        // The region stays the phone's: a French speaker in Canada keeps their dates.
        var parts = Locale.Components(locale: .current)
        parts.languageComponents = .init(identifier: code)
        return Locale(components: parts)
    }

    fileprivate static func text(_ key: String) -> String {
        chosen.withLock { $0.bundle.localizedString(forKey: key, value: nil, table: nil) }
    }

    private static func find(_ language: Language) -> Chosen {
        let code = language == .system ? Bundle.main.preferredLocalizations.first ?? "en" : language.rawValue
        let bundle = Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        return Chosen(bundle: bundle, code: code)
    }
}

/// The words for a key in `Localizable.strings`. tools/words.py checks that every key exists
/// in both languages.
func t(_ key: String, _ values: any CVarArg...) -> String {
    let text = Words.text(key)
    return values.isEmpty ? text : String(format: text, locale: Words.locale, arguments: values)
}

/// Names of places, in the language of the app.
enum Names {
    /// Of `ca-xxx` only the country is known, so that is its name.
    static func city(_ code: String) -> String {
        if isUnplaced(code) { return t("servers.unplaced") }
        return hasCity(code) ? Places.name(code, french: Words.isFrench) : country(String(code.prefix(2)))
    }

    private static func hasCity(_ code: String) -> Bool { !code.hasSuffix("-\(Server.unknownCity)") }
    private static func isUnplaced(_ code: String) -> Bool { code.hasPrefix(Server.unknownPlace) }

    /// What people call a server: its name in the file, or `us-lax-wg-002`.
    static func server(_ server: Server) -> String { server.name ?? server.id }

    /// For the large line on Home: its city, its country, or its own name if nobody knows more.
    static func place(_ server: Server) -> String { isUnplaced(server.city) ? self.server(server) : city(server.city) }

    /// Below the name of a server, where its own city has to be said.
    static func whole(_ city: String) -> String {
        guard !isUnplaced(city), hasCity(city) else { return self.city(city) }
        let (name, about) = (self.city(city), about(city))
        // Singapore is both.
        return name == about ? name : "\(name), \(about)"
    }

    static func country(_ code: String) -> String {
        if isUnplaced(code) { return t("servers.unplaced") }
        let region = code == "uk" ? "GB" : code.uppercased()
        return Words.locale.localizedString(forRegionCode: region) ?? region
    }

    /// The state in full. "CA" could be California or Canada.
    static func region(_ city: String) -> String? {
        guard let short = Places.place(city)?.region, let names = states[short] else { return nil }
        return Words.isFrench ? names.1 : names.0
    }

    /// Where a city is: its state in the USA, its country elsewhere.
    static func about(_ city: String) -> String {
        guard isUnplaced(city) || hasCity(city) else { return t("servers.cityless") }
        return region(city) ?? country(String(city.prefix(2)))
    }

    private static let states = [
        "AZ": ("Arizona", "Arizona"), "CA": ("California", "Californie"), "CO": ("Colorado", "Colorado"), "FL": ("Florida", "Floride"),
        "GA": ("Georgia", "Géorgie"), "IL": ("Illinois", "Illinois"), "MA": ("Massachusetts", "Massachusetts"), "MI": ("Michigan", "Michigan"),
        "MO": ("Missouri", "Missouri"), "NC": ("North Carolina", "Caroline du Nord"), "NJ": ("New Jersey", "New Jersey"),
        "NY": ("New York", "New York"), "OK": ("Oklahoma", "Oklahoma"), "OR": ("Oregon", "Oregon"), "TX": ("Texas", "Texas"),
        "UT": ("Utah", "Utah"), "VA": ("Virginia", "Virginie"), "WA": ("Washington", "Washington"),
    ]
}
