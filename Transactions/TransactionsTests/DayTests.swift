import Foundation
import Testing
@testable import Transactions

@Suite("Day")
struct DayTests {
    @Test func parsesAndFormats() throws {
        let day = try #require(Day(string: "2025-11-19"))
        #expect(day == Day(year: 2025, month: 11, day: 19))
        #expect(day.string == "2025-11-19")
        #expect(Day(year: 2026, month: 1, day: 5).string == "2026-01-05")
    }

    @Test(arguments: ["", "2025-11", "2025-1-19", "25-11-19", "2025-02-30", "2025-13-01", "abcd-ef-gh", "2025-11-19T10:00"])
    func rejectsInvalid(_ text: String) {
        #expect(Day(string: text) == nil)
    }

    @Test func sortsChronologicallyLikeItsString() {
        let days = [Day(year: 2025, month: 11, day: 2), Day(year: 2024, month: 12, day: 31), Day(year: 2025, month: 2, day: 10)]
        #expect(days.sorted().map(\.string) == days.map(\.string).sorted())
    }

    @Test func dayOfDateFollowsTheCalendarsTimeZone() throws {
        // 23:30 UTC on 19 Nov is already 20 Nov in Stockholm.
        let date = try #require(ISO8601DateFormatter().date(from: "2025-11-19T23:30:00Z"))
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        var stockholm = Calendar(identifier: .gregorian)
        stockholm.timeZone = try #require(TimeZone(identifier: "Europe/Stockholm"))
        #expect(Day(date, calendar: utc).string == "2025-11-19")
        #expect(Day(date, calendar: stockholm).string == "2025-11-20")
    }

    @Test func codableAsPlainString() throws {
        let data = try JSONEncoder().encode([Day(year: 2025, month: 11, day: 19)])
        #expect(String(decoding: data, as: UTF8.self) == #"["2025-11-19"]"#)
        #expect(try JSONDecoder().decode([Day].self, from: data) == [Day(year: 2025, month: 11, day: 19)])
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([Day].self, from: Data(#"["19/11/2025"]"#.utf8)) }
    }
}
