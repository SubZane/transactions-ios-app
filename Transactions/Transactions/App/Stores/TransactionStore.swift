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

    init(repository: TransactionRepository, errors: AppErrorCenter) {
        self.repository = repository
        self.errors = errors
    }

    func load() async {
        do {
            let pendingID = pendingDeletion?.id
            transactions = try await repository.fetchAll().filter { $0.id != pendingID }
        } catch {
            errors.report(error, while: String(localized: "Kunde inte läsa transaktionerna"))
        }
    }

    /// The list's order, the same as the repository's: newest day first, then newest created.
    static func newestFirst(_ lhs: Transaction, _ rhs: Transaction) -> Bool {
        lhs.day != rhs.day ? lhs.day > rhs.day : lhs.createdAt > rhs.createdAt
    }

    func transactions(of memberID: UUID?) -> [Transaction] {
        guard let memberID else { return [] }
        return transactions.filter { $0.memberID == memberID }
    }

    /// `false` when it failed; the editor then stays open so nothing typed is lost.
    @discardableResult
    func save(_ transaction: Transaction) async -> Bool {
        await save([transaction])
    }

    @discardableResult
    func save(_ transactions: [Transaction]) async -> Bool {
        do {
            try await repository.save(transactions)
            // Updated in memory instead of reading every transaction back (docs/ANALYS.md, P4).
            let saved = Dictionary(transactions.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            var updated = self.transactions.filter { saved[$0.id] == nil }
            updated += saved.values
            self.transactions = updated.sorted(by: Self.newestFirst)
            return true
        } catch {
            errors.report(error, while: String(localized: "Kunde inte spara transaktionen"))
            return false
        }
    }

    // MARK: Delete with undo

    /// Takes the transaction out of the list now and deletes it after `undoInterval`, unless the user undoes it.
    /// A second delete meanwhile finishes the first one at once.
    func scheduleDelete(_ transaction: Transaction) {
        if pendingDeletion != nil { Task { await commitPendingDeletion() } }
        pendingDeletion = transaction
        transactions.removeAll { $0.id == transaction.id }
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
        transactions.append(transaction)
        transactions.sort(by: Self.newestFirst)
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
            try await repository.delete(id: id)
            transactions.removeAll { $0.id == id }
            return true
        } catch {
            errors.report(error, while: String(localized: "Kunde inte ta bort transaktionen"))
            return false
        }
    }
}
