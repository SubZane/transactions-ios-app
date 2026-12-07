import Foundation

/// One member's totals. Ported from the web app's `TransactionsPage.getUserStats`.
nonisolated struct MemberBalance: Identifiable, Hashable, Sendable {
    let member: Member
    let expenses: Int
    let withdrawals: Int
    /// The day of the member's latest transaction, `nil` without any. Picks the pair when there are more than two.
    var lastDay: Day?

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

    /// The two people being compared, in the members' order. With more than two (an unclaimed placeholder from the
    /// import, or an earlier partner still in the household) it's the two who logged something most recently, so
    /// the balance keeps working until the extra person is merged away.
    var compared: [MemberBalance] {
        guard members.count > 2 else { return members }
        let ranked = members.enumerated().sorted { lhs, rhs in
            switch (lhs.element.lastDay, rhs.element.lastDay) {
            case let (l?, r?) where l != r: l > r
            case (.some, .none): true
            case (.none, .some): false
            default: lhs.offset < rhs.offset
            }
        }
        let chosen = Set(ranked.prefix(2).map(\.element.id))
        return members.filter { chosen.contains($0.id) }
    }

    /// The pair being compared. `nil` with fewer than two members.
    var pair: (first: MemberBalance, second: MemberBalance)? {
        let compared = compared
        return compared.count == 2 ? (compared[0], compared[1]) : nil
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

    /// The tug-of-war bar's lean (docs/ANALYS.md, B8): −1 is all the way to the first member, 1 to the second, 0 is
    /// even. The difference relative to both nets together, so it's right with negative nets too (someone who took
    /// out more than they put in), and never past the ends, since |a − b| ≤ |a| + |b|.
    var tilt: Double {
        guard let pair else { return 0 }
        let total = abs(pair.first.net) + abs(pair.second.net)
        guard total > 0 else { return 0 }
        return Double(pair.second.net - pair.first.net) / Double(total)
    }

    /// Each person's share in the split bar, in whole percent that add up to 100; the goal is 50/50. Read from
    /// `tilt`, so with two positive nets it's each one's part of the sum (3 000 and 1 000 → 75/25), and a negative
    /// net counts as far behind instead of turning the shares around. 50/50 without a pair.
    var percentages: (first: Int, second: Int) {
        let first = Int(((1 - tilt) / 2 * 100).rounded())
        return (first, 100 - first)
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
            let own = byMember[member.id] ?? []
            let totals = totals(of: own)
            return MemberBalance(
                member: member, expenses: totals.expenses, withdrawals: totals.withdrawals, lastDay: own.map(\.day).max()
            )
        })
    }
}
