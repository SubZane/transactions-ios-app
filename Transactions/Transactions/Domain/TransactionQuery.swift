import Foundation

/// The list's filter and search (the web app's `FilterTabs`).
nonisolated struct TransactionQuery: Hashable, Sendable {
    enum Filter: String, CaseIterable, Hashable, Sendable {
        case all
        case withdrawals
        case expenses

        var kind: TransactionKind? {
            switch self {
            case .all: nil
            case .withdrawals: .withdrawal
            case .expenses: .expense
            }
        }
    }

    var filter: Filter = .all
    var searchText = ""
    /// One day only: the day strip in Mina (docs/DESIGN.md, chapter 3). `nil` is every day.
    var day: Day?

    var isActive: Bool { filter != .all || day != nil || !searchText.allSatisfy(\.isWhitespace) }

    /// Search matches the note, the category name and the member's name, ignoring case and diacritics
    /// ("ovrigt" finds "Övrigt"). Every word must match somewhere. Digits separated by spaces are one number.
    func apply(to transactions: [Transaction], categories: [String: TransactionCategory], members: [UUID: Member]) -> [Transaction] {
        // "1 254" (as amounts are shown) is one word, not "1" and "254".
        let joinedDigits = searchText.replacing(/(\d)\s+(?=\d)/) { String($0.output.1) }
        let words = joinedDigits.split(whereSeparator: \.isWhitespace).map(String.init)
        return transactions.filter { transaction in
            if let kind = filter.kind, transaction.kind != kind { return false }
            if let day, transaction.day != day { return false }
            guard !words.isEmpty else { return true }
            let fields = [
                transaction.note,
                transaction.categoryID.flatMap { categories[$0]?.allNames.joined(separator: " ") } ?? "",
                transaction.memberID.flatMap { members[$0]?.displayName } ?? "",
                String(transaction.amount),
            ]
            return words.allSatisfy { word in
                fields.contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            }
        }
    }
}

/// A calendar month, for grouping the list.
nonisolated struct Month: Hashable, Comparable, Sendable, Identifiable {
    let year: Int
    let month: Int

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    init(_ day: Day) {
        self.init(year: day.year, month: day.month)
    }

    var id: String { String(format: "%04d-%02d", year, month) }

    var firstDay: Day { Day(year: year, month: month, day: 1) }

    static func < (lhs: Month, rhs: Month) -> Bool { (lhs.year, lhs.month) < (rhs.year, rhs.month) }

    /// Transactions grouped by month, newest month first, keeping the order within each month.
    static func sections(of transactions: [Transaction]) -> [(month: Month, transactions: [Transaction])] {
        let grouped = Dictionary(grouping: transactions, by: { Month($0.day) })
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0] ?? []) }
    }
}
