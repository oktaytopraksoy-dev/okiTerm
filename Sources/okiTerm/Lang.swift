import Foundation

/// UI language: Turkish or English. Follows macOS until picked in settings ("language" default).
/// ponytail: two languages, inline pairs next to the code; a String Catalog if a third ever comes.
enum Lang {
    static let key = "language"
    static var current: String {
        UserDefaults.standard.string(forKey: key)
            ?? (Locale.preferredLanguages.first?.hasPrefix("tr") == true ? "tr" : "en")
    }
    static var en: Bool { current == "en" }
    static var locale: Locale { Locale(identifier: current) }
}

/// The UI string for the current language.
func L(_ tr: String, _ en: String) -> String { Lang.en ? en : tr }
