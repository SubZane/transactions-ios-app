import Foundation
import SwiftUI

/// Amounts and dates as the app shows them (docs/PLAN.md, chapter 7).
nonisolated enum Formatters {
    /// The number style amounts use, whatever the currency: Swedish ("12 345 kr", "12 345 €").
    private static let numberLocale = Locale(identifier: "sv_SE")

    /// An amount in whole units, without decimals. Views pass the household's currency from the environment
    /// (`EnvironmentValues.currencyCode`).
    static func amount(_ amount: Int, currencyCode: String) -> String {
        amount.formatted(.currency(code: currencyCode).precision(.fractionLength(0)).locale(numberLocale))
    }

    /// The currency's symbol, e.g. "kr" or "€", for the amount field.
    static func currencySymbol(for currencyCode: String) -> String {
        var components = Locale.Components(locale: numberLocale)
        components.currency = Locale.Currency(currencyCode)
        return Locale(components: components).currencySymbol ?? currencyCode
    }

    /// "12 nov", with the year when it isn't this year ("12 nov. 2024").
    static func day(_ day: Day, today: Day = .today, locale: Locale = .current) -> String {
        guard let date = day.date() else { return day.string }
        var style = Date.FormatStyle(locale: locale).day().month(.abbreviated)
        if day.year != today.year { style = style.year() }
        return date.formatted(style)
    }

    /// "November 2025".
    static func month(_ month: Month, locale: Locale = .current) -> String {
        guard let date = month.firstDay.date() else { return month.id }
        let text = date.formatted(Date.FormatStyle(locale: locale).month(.wide).year())
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

extension EnvironmentValues {
    /// The household's currency (`HouseholdSettings.currencyCode`), set by `RootView` from `HouseholdSettingsStore`.
    /// One currency per household and no conversion: changing it changes only how amounts are shown, and every
    /// view that shows an amount follows (docs/ARKITEKTUR.md, 3.5).
    @Entry var currencyCode: String = "SEK"
}
