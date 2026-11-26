import Foundation

/// The numbers behind the Statistik tab (docs/DESIGN.md, chapter 3). Expenses only: they're what the household
/// spends. Withdrawals are shown as a total.
nonisolated enum Statistics {
    enum Period: String, CaseIterable, Hashable, Sendable {
        case sixMonths
        case twelveMonths
        case all
    }

    /// One bar: a member's expenses in a month.
    struct MonthlyAmount: Hashable, Sendable, Identifiable {
        let month: Month
        let memberID: UUID
        let amount: Int
        var id: String { "\(month.id)-\(memberID.uuidString)" }
    }

    /// One bar: a category's expenses in the period. `nil` is a missing category.
    struct CategoryAmount: Hashable, Sendable, Identifiable {
        let categoryID: String?
        let amount: Int
        var id: String { categoryID ?? "-" }
    }

    /// The months in the period, oldest first, ending with `today`'s month. `.all` starts at the oldest transaction.
    static func months(in period: Period, transactions: [Transaction], today: Day = .today) -> [Month] {
        let current = Month(today)
        let count: Int = switch period {
        case .sixMonths: 6
        case .twelveMonths: 12
        case .all:
            if let oldest = transactions.map(\.day).min().map(Month.init) {
                (current.year - oldest.year) * 12 + (current.month - oldest.month) + 1
            } else {
                1
            }
        }
        return (0..<max(1, count)).reversed().map { offset in
            let index = current.year * 12 + (current.month - 1) - offset
            return Month(year: index / 12, month: index % 12 + 1)
        }
    }

    /// Every member in every month, zeros included, so the bars line up.
    static func monthlyExpenses(_ transactions: [Transaction], members: [Member], months: [Month]) -> [MonthlyAmount] {
        let wanted = Set(months)
        var sums: [Month: [UUID: Int]] = [:]
        for transaction in transactions where transaction.kind == .expense {
            let month = Month(transaction.day)
            guard wanted.contains(month), let memberID = transaction.memberID else { continue }
            sums[month, default: [:]][memberID, default: 0] += transaction.amount
        }
        return months.flatMap { month in
            members.map { MonthlyAmount(month: month, memberID: $0.id, amount: sums[month]?[$0.id] ?? 0) }
        }
    }

    /// Expenses per category in the months, largest first.
    static func expensesByCategory(_ transactions: [Transaction], months: [Month]) -> [CategoryAmount] {
        let wanted = Set(months)
        var sums: [String?: Int] = [:]
        for transaction in transactions where transaction.kind == .expense && wanted.contains(Month(transaction.day)) {
            sums[transaction.categoryID, default: 0] += transaction.amount
        }
        return sums.map { CategoryAmount(categoryID: $0.key, amount: $0.value) }
            .sorted { $0.amount != $1.amount ? $0.amount > $1.amount : ($0.categoryID ?? "") < ($1.categoryID ?? "") }
    }

    static func totals(_ transactions: [Transaction], months: [Month]) -> Totals {
        let wanted = Set(months)
        return BalanceCalculator.totals(of: transactions.filter { wanted.contains(Month($0.day)) })
    }
}
