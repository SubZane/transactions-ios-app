import Foundation

/// One member's totals. Ported from the web app's `TransactionsPage.getUserStats`.
nonisolated struct MemberBalance: Identifiable, Hashable, Sendable {
    let member: Member
    let expenses: Int
    let withdrawals: Int

    var id: UUID { member.id }
    /// What the member has put in minus what they've taken out. Higher is "ahead".
    var net: Int { expenses - withdrawals }
}

/// Totals for a set of transactions, e.g. one member's ("Mina").
nonisolated struct Totals: Hashable, Sendable {
    var expenses = 0
    var withdrawals = 0
    var net: Int { expenses - withdrawals }
}

/// The household's balance: per member, and the gap between the two people.
nonisolated struct HouseholdBalance: Hashable, Sendable {
    /// One per member, in the members' order, including members with no transactions.
    let members: [MemberBalance]

    /// The two people being compared. `nil` until there are exactly two members.
    var pair: (first: MemberBalance, second: MemberBalance)? {
        members.count == 2 ? (members[0], members[1]) : nil
    }

    /// `abs(net_A − net_B)`, shown as "X kr isär". 0 without a pair.
    var difference: Int {
        guard let pair else { return 0 }
        return abs(pair.first.net - pair.second.net)
    }

    /// The member with the higher net. `nil` when they're even or there's no pair.
    var leader: MemberBalance? {
        guard let pair, pair.first.net != pair.second.net else { return nil }
        return pair.first.net > pair.second.net ? pair.first : pair.second
    }

    /// Each member's share of the bar: `abs(net)` of the total, 50/50 when both are 0 (as in the web app).
    var shares: (first: Double, second: Double) {
        guard let pair else { return (0.5, 0.5) }
        let total = abs(pair.first.net) + abs(pair.second.net)
        guard total > 0 else { return (0.5, 0.5) }
        let first = Double(abs(pair.first.net)) / Double(total)
        return (first, 1 - first)
    }
}

nonisolated enum BalanceCalculator {
    static func totals(of transactions: [Transaction]) -> Totals {
        transactions.reduce(into: Totals()) { totals, transaction in
            switch transaction.kind {
            case .expense: totals.expenses += transaction.amount
            case .withdrawal: totals.withdrawals += transaction.amount
            }
        }
    }

    /// Transactions whose member isn't in `members` (not synced yet, or removed) aren't counted for anyone.
    static func balance(of transactions: [Transaction], members: [Member]) -> HouseholdBalance {
        let byMember = Dictionary(grouping: transactions.filter { $0.memberID != nil }, by: { $0.memberID! })
        return HouseholdBalance(members: members.map { member in
            let totals = totals(of: byMember[member.id] ?? [])
            return MemberBalance(member: member, expenses: totals.expenses, withdrawals: totals.withdrawals)
        })
    }
}
