import Foundation
import Observation

/// Imports the web app's data (docs/PLAN.md, chapter 6). The partner taking over their placeholder afterwards is
/// `MemberService.claim`.
@Observable
final class WebAppImportService {
    /// How the import went, with the totals per web user compared to the export's.
    struct Result: Hashable {
        struct Check: Hashable, Identifiable {
            let name: String
            let expected: Totals
            let actual: Totals
            var id: String { name }
            var matches: Bool { expected == actual }
        }

        let imported: Int
        let skipped: Int
        let createdCategories: Int
        let createdPlaceholders: Int
        let checks: [Check]

        var allMatch: Bool { checks.allSatisfy(\.matches) }
    }

    private let repositories: AppDependencies.Repositories
    private let memberStore: MemberStore
    private let policy: HouseholdPolicy
    private let loader: HouseholdLoader
    private let errors: AppErrorCenter

    init(
        repositories: AppDependencies.Repositories, memberStore: MemberStore, policy: HouseholdPolicy, loader: HouseholdLoader,
        errors: AppErrorCenter
    ) {
        self.repositories = repositories
        self.memberStore = memberStore
        self.policy = policy
        self.loader = loader
        self.errors = errors
    }

    /// Inställningar shows the import only to whoever may import.
    var canImport: Bool { policy.canImport }

    /// Owner only: it creates categories. Everything goes through the syncing repositories, so it reaches iCloud,
    /// and the partner sees it once they've joined. `nil` when it failed (the error is reported).
    func importFromWebApp(_ export: WebAppExport, options: WebAppImportOptions) async -> Result? {
        guard policy.canImport, var me = memberStore.me else { return nil }
        do {
            let plan = WebAppImporter.plan(
                export, options: options, me: me,
                existingCategories: try await repositories.categories.fetchAll(),
                existingMembers: try await repositories.members.fetchAll(),
                existingTransactions: try await repositories.transactions.fetchAll()
            )
            try await repositories.categories.save(plan.categories)
            for member in plan.members { try await repositories.members.save(member) }
            if me.legacyUserID == nil, let mine = options.targets.first(where: { $0.value == .me })?.key {
                me.legacyUserID = mine
                try await repositories.members.save(me)
            }
            try await repositories.transactions.save(plan.transactions)
            await loader.reload()

            // The check reads back what's stored, per web user, by the web app's ids.
            let stored = try await repositories.transactions.fetchAll()
            let expected = export.totalsByUser
            let checks: [Result.Check] = export.users.compactMap { user in
                guard options.targets[user.id] ?? .skip != .skip else { return nil }
                let ids = Set(export.transactions.filter { $0.userID == user.id }.map(\.id))
                let mine = stored.filter { $0.legacyID.map(ids.contains) == true }
                return Result.Check(
                    name: user.firstname,
                    expected: adjusted(expected[user.id] ?? Totals(), user: user.id, export: export, options: options),
                    actual: BalanceCalculator.totals(of: mine)
                )
            }
            return Result(
                imported: plan.transactions.count, skipped: plan.skipped, createdCategories: plan.categories.count,
                createdPlaceholders: plan.members.count, checks: checks
            )
        } catch {
            errors.report(error, while: String(localized: "Kunde inte importera"))
            await loader.reload()
            return nil
        }
    }

    /// The export's totals with the owner's choices applied: expenses in categories that became withdrawals count
    /// as withdrawals, as in the app.
    private func adjusted(_ totals: Totals, user: Int, export: WebAppExport, options: WebAppImportOptions) -> Totals {
        let moved = export.transactions
            .filter { $0.userID == user && !WebAppExport.isWithdrawal($0.type) }
            .filter { $0.categoryID.map(options.categoriesAsWithdrawals.contains) == true }
            .reduce(0) { $0 + $1.amount }
        return Totals(expenses: totals.expenses - moved, withdrawals: totals.withdrawals + moved)
    }
}
