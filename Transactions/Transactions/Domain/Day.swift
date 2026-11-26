import Foundation

/// A calendar day without time or time zone ("2025-11-19"). Transactions are dated by day, so a transaction made
/// late in the evening never moves to another day when it's read in another time zone (docs/PLAN.md, chapter 4).
///
/// Stored and synced as the `yyyy-MM-dd` string, which also sorts correctly as text.
nonisolated struct Day: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in `calendar` (the user's calendar and time zone by default).
    init(_ date: Date, calendar: Calendar = .current) {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: components.year ?? 1970, month: components.month ?? 1, day: components.day ?? 1)
    }

    static var today: Day { Day(.now) }

    /// Parses `yyyy-MM-dd`. `nil` for anything else, including impossible dates such as 2025-02-30.
    init?(string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        let candidate = Day(year: year, month: month, day: day)
        // Round-trip through the calendar to reject days that don't exist.
        guard let date = candidate.date(), Day(date) == candidate else { return nil }
        self = candidate
    }

    /// `yyyy-MM-dd`.
    var string: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    var description: String { string }

    /// Midnight at the start of the day in `calendar`.
    func date(calendar: Calendar = .current) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    static func < (lhs: Day, rhs: Day) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    // Codable as the plain string, the same as in the database and in CloudKit.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let day = Day(string: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Inte ett datum (yyyy-MM-dd): \(text)")
        }
        self = day
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}
