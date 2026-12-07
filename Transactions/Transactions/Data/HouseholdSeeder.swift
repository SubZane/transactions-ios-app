import CloudKit
import Foundation

/// What a household needs before it can be used: the built-in categories, the settings and a member for the user.
///
/// Only the owner creates categories and settings. A participant waits for the owner's from iCloud, so a joined
/// household never gets a second set of defaults (docs/PLAN.md, 3.5). Everyone gets their own member.
///
/// New rows start at `modifiedAt = distantPast`, so a version already in iCloud with the same id wins.
struct HouseholdSeeder {
    /// The user's member record in their own household. CloudKit names the current user like this in their own
    /// private database; in a joined household it's the real user record name (phase 4, docs/PLAN.md 3.4).
    static let ownerUserRecordName = CKCurrentUserDefaultName

    let repositories: AppDependencies.Repositories
    let role: HouseholdRole
    let userRecordName: String
    /// The name the user's new member gets: "Jag" in the own household, the chosen name when joining.
    let displayName: String

    init(
        repositories: AppDependencies.Repositories, role: HouseholdRole, userRecordName: String = Self.ownerUserRecordName,
        displayName: String = String(localized: "Jag")
    ) {
        self.repositories = repositories
        self.role = role
        self.userRecordName = userRecordName
        self.displayName = displayName
    }

    func seed() async throws {
        let policy = HouseholdPolicy(role: role)
        if policy.canManageCategories {
            try await seedCategories()
        }
        if policy.canManageSettings {
            if try await repositories.householdSettings.fetch() == nil {
                // The phone's currency to start with; the welcome screen lets the user pick another.
                try await repositories.householdSettings.save(HouseholdSettings(currencyCode: Currency.suggested))
            }
        }
        try await seedMember()
    }

    /// Adds the built-in categories that are missing. Ones that exist (renamed, archived) are left as they are.
    private func seedCategories() async throws {
        let existing = Set(try await repositories.categories.fetchAll().map(\.id))
        let missing = BuiltInCategories.all.filter { !existing.contains($0.id) }
        try await repositories.categories.save(missing)
    }

    private func seedMember() async throws {
        let members = try await repositories.members.fetchAll()
        guard !members.contains(where: { $0.userRecordName == userRecordName }) else { return }
        let usedColors = Set(members.map(\.colorIndex))
        let color = (0...).first { !usedColors.contains($0) } ?? 0
        try await repositories.members.save(Member(userRecordName: userRecordName, displayName: displayName, colorIndex: color))
    }
}
