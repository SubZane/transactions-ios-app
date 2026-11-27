import Foundation

/// Importing the web app's data, and the partner taking over their placeholder (docs/PLAN.md, chapter 6).
extension AppDependencies {
    /// How the import went, with the totals per web user compared to the export's.
    struct ImportResult: Hashable {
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

    /// Owner only: it creates categories. Everything goes through the syncing repositories, so it reaches iCloud,
    /// and the partner sees it once they've joined. `nil` when it failed (the error is reported).
    func importFromWebApp(_ export: WebAppExport, options: WebAppImportOptions) async -> ImportResult? {
        guard role == .owner, var me = memberStore.me else { return nil }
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
            await reload()

            // The check reads back what's stored, per web user, by the web app's ids.
            let stored = try await repositories.transactions.fetchAll()
            let expected = export.totalsByUser
            let checks: [ImportResult.Check] = export.users.compactMap { user in
                guard options.targets[user.id] ?? .skip != .skip else { return nil }
                let ids = Set(export.transactions.filter { $0.userID == user.id }.map(\.id))
                let mine = stored.filter { $0.legacyID.map(ids.contains) == true }
                return ImportResult.Check(
                    name: user.firstname,
                    expected: adjusted(expected[user.id] ?? Totals(), user: user.id, export: export, options: options),
                    actual: BalanceCalculator.totals(of: mine)
                )
            }
            return ImportResult(
                imported: plan.transactions.count, skipped: plan.skipped, createdCategories: plan.categories.count,
                createdPlaceholders: plan.members.count, checks: checks
            )
        } catch {
            errors.report(error, while: String(localized: "Kunde inte importera"))
            await reload()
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

    // MARK: Placeholders

    private static let dismissedClaimsKey = "dismissedPlaceholderClaims"

    /// Imported people nobody has claimed yet, that the user hasn't said "no" to. Only for participants: the owner
    /// mapped themselves when importing.
    var claimablePlaceholders: [Member] {
        guard role == .participant, memberStore.me != nil else { return [] }
        let dismissed = Set(UserDefaults.standard.stringArray(forKey: Self.dismissedClaimsKey) ?? [])
        return memberStore.members.filter { $0.isPlaceholder && !dismissed.contains($0.id.uuidString) }
    }

    func dismissClaim(_ placeholder: Member) {
        var dismissed = UserDefaults.standard.stringArray(forKey: Self.dismissedClaimsKey) ?? []
        dismissed.append(placeholder.id.uuidString)
        UserDefaults.standard.set(dismissed, forKey: Self.dismissedClaimsKey)
        // Observation only sees the store, so reload it for the banner to go away.
        Task { await memberStore.load() }
    }

    /// "Det är jag": the placeholder becomes the user's member, with the history from the web app. The user's own
    /// new member is merged into it and removed.
    @discardableResult
    func claim(_ placeholder: Member) async -> Bool {
        guard let me = memberStore.me, placeholder.isPlaceholder, placeholder.id != me.id else { return false }
        return await merge(me, into: placeholder)
    }

    /// Owner: the people who can be merged into `member` (everyone else).
    func mergeCandidates(for member: Member) -> [Member] {
        memberStore.members.filter { $0.id != member.id }
    }

    /// Moves `source`'s transactions to `target` and removes `source`. When `target` is a placeholder and `source`
    /// a real person, the target takes over the person's iCloud identity and name, so it becomes theirs (what
    /// claiming a placeholder does). Used to clean up a household with more than two people.
    @discardableResult
    func merge(_ source: Member, into target: Member) async -> Bool {
        guard source.id != target.id else { return false }
        do {
            let moved = try await repositories.transactions.fetchAll()
                .filter { $0.memberID == source.id }
                .map { transaction in
                    var transaction = transaction
                    transaction.memberID = target.id
                    return transaction
                }
            try await repositories.transactions.save(moved)
            try await repositories.members.delete(id: source.id)
            if target.isPlaceholder, !source.isPlaceholder {
                var claimed = target
                claimed.userRecordName = source.userRecordName
                claimed.displayName = source.displayName
                try await repositories.members.save(claimed)
            }
            await reload()
            return true
        } catch {
            errors.report(error, while: String(localized: "Kunde inte slå ihop"))
            await reload()
            return false
        }
    }
}
