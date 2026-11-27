import Foundation

/// The currencies offered when the household picks one (docs/ANALYS.md, U8). One per household, chosen at the
/// first start and changeable in Inställningar; amounts are never converted.
nonisolated enum Currency {
    /// The Nordic currencies first, then the common ones.
    static let common = ["SEK", "NOK", "DKK", "EUR", "ISK", "GBP", "USD", "CHF", "PLN"]

    /// The phone's currency when it's one of the offered ones, else Swedish kronor.
    static var suggested: String {
        let code = Locale.current.currency?.identifier ?? "SEK"
        return common.contains(code) ? code : "SEK"
    }

    /// The choices, with `current` added if it's not a common one (from an older version or another device).
    static func choices(including current: String) -> [String] {
        common.contains(current) ? common : [current] + common
    }

    /// "Svensk krona (SEK)".
    static func name(of code: String, locale: Locale = .current) -> String {
        let name = locale.localizedString(forCurrencyCode: code) ?? code
        return "\(name.prefix(1).uppercased() + name.dropFirst()) (\(code))"
    }
}
