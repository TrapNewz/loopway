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
    static func city(_ code: String) -> String { Places.name(code, french: Words.isFrench) }

    static func country(_ code: String) -> String {
        let region = code == "uk" ? "GB" : code.uppercased()
        return Words.locale.localizedString(forRegionCode: region) ?? region
    }

    /// "California" would be nicer than "CA", but that is what people there write.
    static func region(_ city: String) -> String? { Places.place(city).flatMap { $0.region.isEmpty ? nil : $0.region } }
}
