import Foundation

/// The app's own language, chosen in Settings. iOS has a per-app language under Settings → Housebalance, but shows
/// it only when the phone has more than one preferred language, so the app offers the choice itself.
///
/// The choice is the app's `AppleLanguages` default, the same value iOS's per-app setting writes, so the two always
/// agree. iOS reads it at launch: a new choice takes effect the next time the app starts.
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    /// Follows the phone's languages.
    case automatic
    case swedish = "sv"
    case english = "en"

    var id: String { rawValue }

    static let preferencesKey = "AppleLanguages"

    /// The language's name in that language, the way language pickers show them.
    var nativeName: String? {
        switch self {
        case .automatic: nil
        case .swedish: "Svenska"
        case .english: "English"
        }
    }

    /// The choice stored in `domain` (the app's own defaults, not the global ones `UserDefaults` falls back to).
    static func current(in defaults: UserDefaults = .standard, domain: String? = Bundle.main.bundleIdentifier) -> AppLanguage {
        guard let domain,
              let first = (defaults.persistentDomain(forName: domain)?[preferencesKey] as? [String])?.first,
              let code = Locale.Language(identifier: first).languageCode?.identifier
        else { return .automatic }
        return AppLanguage(rawValue: code) ?? .automatic
    }

    static func set(_ language: AppLanguage, in defaults: UserDefaults = .standard) {
        if language == .automatic {
            defaults.removeObject(forKey: preferencesKey)
        } else {
            defaults.set([language.rawValue], forKey: preferencesKey)
        }
    }

    /// The choice the running app started with: when the current choice differs, a restart is needed.
    static let atLaunch = current()
}
