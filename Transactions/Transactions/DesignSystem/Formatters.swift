import Foundation

/// Amounts and dates as the app shows them (docs/PLAN.md, chapter 7).
nonisolated enum Formatters {
    /// Swedish kronor without decimals, always formatted the Swedish way ("12 345 kr").
    static func kronor(_ amount: Int) -> String {
        amount.formatted(.currency(code: "SEK").precision(.fractionLength(0)).locale(Locale(identifier: "sv_SE")))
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
