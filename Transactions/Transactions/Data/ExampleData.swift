#if DEBUG || STAGING
import Foundation

/// Example household for previews and for trying the app before sharing works (Inställningar → Felsökning).
/// Adds a partner placeholder and a couple of months of transactions, once: nothing happens if the example partner
/// already exists. Debug and staging builds only; also at launch with `-exampleData YES` (screenshots, a fresh simulator).
enum ExampleData {
    static let partnerUserRecordName = "_examplePartner"

    /// Launched with `-exampleData YES`.
    static var isRequestedAtLaunch: Bool { UserDefaults.standard.bool(forKey: "exampleData") }

    static func add(to repositories: AppDependencies.Repositories, userRecordName: String, today: Day = .today) async throws {
        let members = try await repositories.members.fetchAll()
        guard let me = members.first(where: { $0.userRecordName == userRecordName }),
              !members.contains(where: { $0.userRecordName == partnerUserRecordName }) else { return }
        let partner = Member(userRecordName: partnerUserRecordName, displayName: "Kim", colorIndex: me.colorIndex == 0 ? 1 : 0)
        try await repositories.members.save(partner)

        func day(_ daysAgo: Int) -> Day {
            let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: today.date() ?? .now) ?? .now
            return Day(date)
        }
        let examples: [Transaction] = [
            Transaction(kind: .expense, amount: 1_254, note: "ICA Maxi", day: day(0), memberID: me.id, categoryID: "groceries"),
            Transaction(kind: .expense, amount: 489, note: "Willys", day: day(1), memberID: partner.id, categoryID: "groceries"),
            Transaction(kind: .withdrawal, amount: 2_000, day: day(2), memberID: me.id),
            Transaction(kind: .expense, amount: 650, note: "Pizza", day: day(4), memberID: partner.id, categoryID: "restaurant"),
            Transaction(kind: .expense, amount: 899, note: "Vinterjacka", day: day(6), memberID: partner.id, categoryID: "children"),
            Transaction(kind: .expense, amount: 720, note: "Bensin", day: day(9), memberID: me.id, categoryID: "car"),
            Transaction(kind: .expense, amount: 3_450, note: "Elräkning", day: day(15), memberID: me.id, categoryID: "bills"),
            Transaction(kind: .withdrawal, amount: 1_500, day: day(18), memberID: partner.id),
            Transaction(kind: .expense, amount: 1_980, note: "Färg till hallen", day: day(27), memberID: partner.id, categoryID: "renovation"),
            Transaction(kind: .expense, amount: 310, note: "Present till kalas", day: day(33), memberID: me.id, categoryID: "other"),
            Transaction(kind: .expense, amount: 4_600, note: "Tåg till Göteborg", day: day(40), memberID: partner.id, categoryID: "travel"),
            Transaction(kind: .expense, amount: 1_120, note: "ICA Kvantum", day: day(44), memberID: me.id, categoryID: "groceries"),
        ]
        try await repositories.transactions.save(examples)
    }
}
#endif
