import Foundation
import Observation

/// All transactions in the household, newest first.
@Observable
final class TransactionStore {
    private(set) var transactions: [Transaction] = []
    /// Deleted from the list, but not yet from the database: the user can still undo (`undoDelete`). Left out of
    /// `transactions`, so the balance and statistics already leave it out.
    private(set) var pendingDeletion: Transaction?
    @ObservationIgnored private var pendingDeletionTask: Task<Void, Never>?
    /// How long "Ångra" is offered.
    @ObservationIgnored var undoInterval: Duration = .seconds(5)

    @ObservationIgnored private let repository: TransactionRepository
    @ObservationIgnored private let errors: AppErrorCenter
    @ObservationIgnored private let policy: HouseholdPolicy
    /// Who the user is and who logged each transaction, for `canEdit`.
    @ObservationIgnored private let members: MemberStore

    init(repository: TransactionRepository, policy: HouseholdPolicy, members: MemberStore, errors: AppErrorCenter) {
        self.repository = repository
        self.policy = policy
        self.members = members
        self.errors = errors
    }

    /// Whether the user may change or delete the transaction (`HouseholdPolicy.canEdit`). Upheld by `save` and
    /// `delete` too, not just by the views.
    func canEdit(_ transaction: Transaction) -> Bool {
        policy.canEdit(transaction, me: members.me, members: members.byID)
    }

    /// The stored version decides, so a transaction can't be taken over by changing who logged it.
    private func mayChange(_ transaction: Transaction) -> Bool {
        let stored = transactions.first { $0.id == transaction.id }
        return canEdit(transaction) && stored.map(canEdit) ?? true
    }

    func load() async {
        do {
            let pendingID = pendingDeletion?.id
            replace(with: try await repository.fetchAll().filter { $0.id != pendingID })
        } catch {
            errors.report(error, while: String(localized: "Kunde inte läsa transaktionerna"))
        }
    }

    /// The list's order, the same as the repository's: newest day first, then newest created.
    static func newestFirst(_ lhs: Transaction, _ rhs: Transaction) -> Bool {
        lhs.day != rhs.day ? lhs.day > rhs.day : lhs.createdAt > rhs.createdAt
    }

    // MARK: Derived, cached (docs/ANALYS.md, P3)

    // The balance, the filtered and grouped lists and one member's summary are worked out once per change to the
    // transactions, not on every redraw: a keystroke in the search or the bar pinning redraws the screen.
    // Reading `transactions` inside each still lets SwiftUI see that the view depends on them.

    /// Bumped by every change to `transactions`; the caches belong to one revision.
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var cache = DerivedCache()

    private func replace(with transactions: [Transaction]) {
        self.transactions = transactions
        revision &+= 1
    }

    private func currentCache() -> DerivedCache {
        _ = transactions
        if cache.revision != revision { cache = DerivedCache(revision: revision) }
        return cache
    }

    /// One member's transactions, totals and transactions per day (Mina and its day strip).
    func summary(of memberID: UUID?) -> MemberSummary {
        let cache = currentCache()
        if let cached = cache.summaries[memberID] { return cached }
        let mine = memberID.map { id in transactions.filter { $0.memberID == id } } ?? []
        let summary = MemberSummary(
            transactions: mine, totals: BalanceCalculator.totals(of: mine),
            dayCounts: Dictionary(grouping: mine, by: \.day).mapValues(\.count)
        )
        cache.summaries[memberID] = summary
        return summary
    }

    func transactions(of memberID: UUID?) -> [Transaction] {
        summary(of: memberID).transactions
    }

    func balance(members: [Member]) -> HouseholdBalance {
        let cache = currentCache()
        if let cached = cache.balance, cached.members == members { return cached.balance }
        let balance = BalanceCalculator.balance(of: transactions, members: members)
        cache.balance = (members, balance)
        return balance
    }

    /// The list a feed shows: everyone's or one member's transactions, filtered by the query and grouped by month
    /// with each month's expenses.
    func feed(
        _ query: TransactionQuery, memberID: UUID??, categories: [String: TransactionCategory], members: [UUID: Member]
    ) -> Feed {
        let cache = currentCache()
        let key = FeedKey(query: query, memberID: memberID, categories: categories, members: members)
        if let cached = cache.feeds[key] { return cached }
        let scope = memberID.map { transactions(of: $0) } ?? transactions
        let visible = query.apply(to: scope, categories: categories, members: members)
        let feed = Feed(visible: visible, sections: Month.sections(of: visible).map { section in
            Feed.Section(month: section.month, transactions: section.transactions,
                         expenses: BalanceCalculator.totals(of: section.transactions).expenses)
        })
        // Each search keystroke is a new key; a few are enough to keep.
        if cache.feeds.count > 16 { cache.feeds.removeAll() }
        cache.feeds[key] = feed
        return feed
    }

    /// `false` when it failed; the editor then stays open so nothing typed is lost.
    @discardableResult
    func save(_ transaction: Transaction) async -> Bool {
        await save([transaction])
    }

    @discardableResult
    func save(_ transactions: [Transaction]) async -> Bool {
        await save(transactions, allowed: mayChange, while: String(localized: "Kunde inte spara transaktionen"))
    }

    /// New transactions from a file. The owner may import everyone's (`HouseholdPolicy.canImport`).
    @discardableResult
    func importTransactions(_ transactions: [Transaction]) async -> Bool {
        await save(transactions, allowed: { [policy, members] in policy.canImport($0, me: members.me, members: members.byID) },
                   while: String(localized: "Kunde inte importera"))
    }

    private func save(_ transactions: [Transaction], allowed: (Transaction) -> Bool, while action: String) async -> Bool {
        do {
            guard transactions.allSatisfy(allowed) else { throw NotAllowedError() }
            try await repository.save(transactions)
            // Updated in memory instead of reading every transaction back (docs/ANALYS.md, P4).
            let saved = Dictionary(transactions.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            var updated = self.transactions.filter { saved[$0.id] == nil }
            updated += saved.values
            replace(with: updated.sorted(by: Self.newestFirst))
            return true
        } catch {
            errors.report(error, while: action)
            return false
        }
    }

    // MARK: Delete with undo

    /// Takes the transaction out of the list now and deletes it after `undoInterval`, unless the user undoes it.
    /// A second delete meanwhile finishes the first one at once.
    func scheduleDelete(_ transaction: Transaction) {
        guard mayChange(transaction) else {
            errors.report(NotAllowedError(), while: String(localized: "Kunde inte ta bort transaktionen"))
            return
        }
        if pendingDeletion != nil { Task { await commitPendingDeletion() } }
        pendingDeletion = transaction
        replace(with: transactions.filter { $0.id != transaction.id })
        let interval = undoInterval
        pendingDeletionTask = Task { [weak self] in
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            await self?.commitPendingDeletion()
        }
    }

    /// Puts the transaction back, as if it was never deleted.
    func undoDelete() {
        guard let transaction = pendingDeletion else { return }
        pendingDeletionTask?.cancel()
        pendingDeletionTask = nil
        pendingDeletion = nil
        replace(with: (transactions + [transaction]).sorted(by: Self.newestFirst))
    }

    /// Deletes the pending transaction now, e.g. when the list goes away.
    func commitPendingDeletion() async {
        guard let transaction = pendingDeletion else { return }
        pendingDeletionTask?.cancel()
        pendingDeletionTask = nil
        pendingDeletion = nil
        if !(await delete(id: transaction.id)) { await load() }
    }

    @discardableResult
    func delete(id: UUID) async -> Bool {
        do {
            if let stored = transactions.first(where: { $0.id == id }), !mayChange(stored) { throw NotAllowedError() }
            try await repository.delete(id: id)
            replace(with: transactions.filter { $0.id != id })
            return true
        } catch {
            errors.report(error, while: String(localized: "Kunde inte ta bort transaktionen"))
            return false
        }
    }
}

/// One member's part of the household: Mina's list, header and day strip.
nonisolated struct MemberSummary: Sendable {
    let transactions: [Transaction]
    let totals: Totals
    let dayCounts: [Day: Int]
}

/// What a feed shows, worked out once per change (`TransactionStore.feed`).
nonisolated struct Feed: Sendable {
    struct Section: Sendable {
        let month: Month
        let transactions: [Transaction]
        let expenses: Int
    }

    let visible: [Transaction]
    let sections: [Section]
}

private nonisolated struct FeedKey: Hashable {
    let query: TransactionQuery
    /// `nil` is everyone; `.some(id)` one member.
    let memberID: UUID??
    let categories: [String: TransactionCategory]
    let members: [UUID: Member]
}

private final class DerivedCache {
    let revision: Int
    var summaries: [UUID?: MemberSummary] = [:]
    var balance: (members: [Member], balance: HouseholdBalance)?
    var feeds: [FeedKey: Feed] = [:]

    init(revision: Int = -1) {
        self.revision = revision
    }
}
