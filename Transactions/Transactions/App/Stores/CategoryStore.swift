import Foundation
import Observation

/// The household's categories. Only the owner changes them (docs/PLAN.md, 3.5).
@Observable
final class CategoryStore {
    /// By `sortOrder`, archived ones included.
    private(set) var categories: [TransactionCategory] = []
    private(set) var byID: [String: TransactionCategory] = [:]

    @ObservationIgnored private let repository: CategoryRepository
    @ObservationIgnored private let errors: AppErrorCenter
    @ObservationIgnored private let policy: HouseholdPolicy

    init(repository: CategoryRepository, policy: HouseholdPolicy, errors: AppErrorCenter) {
        self.repository = repository
        self.policy = policy
        self.errors = errors
    }

    var canManage: Bool { policy.canManageCategories }

    func load() async {
        do {
            categories = try await repository.fetchAll()
            byID = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        } catch {
            errors.report(error, while: String(localized: "Kunde inte läsa kategorierna"))
        }
    }

    /// The picker's choices: active expense categories alphabetically, plus `currentID` if it's archived, so an
    /// old transaction keeps showing its category.
    func pickerCategories(including currentID: String? = nil) -> [TransactionCategory] {
        categories
            .filter { $0.kind == .expense && (!$0.isArchived || $0.id == currentID) }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    /// Owner only. `false` for a participant or when saving failed.
    @discardableResult
    func save(_ categories: [TransactionCategory]) async -> Bool {
        guard canManage else { return false }
        do {
            try await repository.save(categories)
            await load()
            return true
        } catch {
            errors.report(error, while: String(localized: "Kunde inte spara kategorin"))
            return false
        }
    }
}
