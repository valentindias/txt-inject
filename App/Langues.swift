// Langues de l'interface, les mêmes que dans TXT-DIRECT.
import Foundation

enum Lang: String, CaseIterable, Identifiable {
    case fr, en, pt, es, de, it
    var id: String { rawValue }
    var label: String {
        switch self {
        case .fr: return "Français"
        case .en: return "English"
        case .pt: return "Português"
        case .es: return "Español"
        case .de: return "Deutsch"
        case .it: return "Italiano"
        }
    }
    var locale: Locale {
        switch self {
        case .fr: return Locale(identifier: "fr_FR")
        case .en: return Locale(identifier: "en_GB")
        case .pt: return Locale(identifier: "pt_PT")
        case .es: return Locale(identifier: "es_ES")
        case .de: return Locale(identifier: "de_DE")
        case .it: return Locale(identifier: "it_IT")
        }
    }
}

extension Lang {
    /// Jeu de caractères télétexte d'une nouvelle page (é, ñ, ü… n'existent pas dans tous les jeux).
    var jeu: Int { switch self { case .en: return 0; case .de: return 1; case .it: return 3; case .fr: return 4; case .pt, .es: return 5 } }
}

/// Langue courante, mémorisée entre deux lancements ; sinon celle du système.
var appLang: Lang = Lang(rawValue: UserDefaults.standard.string(forKey: "lang") ?? "")
    ?? Lang(rawValue: String((Locale.preferredLanguages.first ?? "fr").prefix(2))) ?? .en

/// Texte dans la langue choisie : français, anglais, portugais, espagnol, allemand, italien.
func tr(_ fr: String, _ en: String, _ pt: String, _ es: String, _ de: String, _ it: String) -> String {
    switch appLang { case .fr: return fr; case .en: return en; case .pt: return pt; case .es: return es; case .de: return de; case .it: return it }
}
