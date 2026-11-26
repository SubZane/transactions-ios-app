import Foundation
import Observation

/// All transactions in the household, newest first.
@Observable
final class TransactionStore {
    private(set) var transactions: [Transaction] = []

    @ObservationIgnored private let repository: TransactionRepository
    @ObservationIgnored private let errors: AppErrorCenter

    init(repository: TransactionRepository, errors: AppErrorCenter) {
        self.repository = repository
        self.errors = errors
    }

    func load() async {
        do {
            transactions = try await repository.fetchAll()
        } catch {
            errors.report(error, while: String(localized: "Kunde inte läsa transaktionerna"))
        }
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
            await load()
            return true
        } catch {
            errors.report(error, while: String(localized: "Kunde inte spara transaktionen"))
            return false
        }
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
