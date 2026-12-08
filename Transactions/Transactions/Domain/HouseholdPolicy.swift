import Foundation

/// The kinds of data in a household, for the rules about who writes what.
nonisolated enum HouseholdData: CaseIterable, Sendable {
    case transactions
    case categories
    case members
    case settings
}

/// Who may do what in the household that's shown: every permission rule in one place (docs/ARKITEKTUR.md, 3.2).
///
/// A zone-wide `CKShare` gives a participant write access to every record, so the rules are upheld by the app, not
/// by CloudKit (docs/PLAN.md, 3.5). Stores, the sync decorators and `CloudLocalStore` all ask this type, so a new
/// rule, or a new kind of data only the owner writes, is one change here.
nonisolated struct HouseholdPolicy: Hashable, Sendable {
    let role: HouseholdRole

    /// Data only the owner writes. A participant uses it as it comes from iCloud.
    static let ownerManaged: Set<HouseholdData> = [.categories, .settings]

    // MARK: Writing

    /// Whether this device may change, and send, data of this kind.
    func mayWrite(_ data: HouseholdData) -> Bool {
        role == .owner || !Self.ownerManaged.contains(data)
    }

    var canManageCategories: Bool { mayWrite(.categories) }
    var canManageSettings: Bool { mayWrite(.settings) }
    /// Merging people (Inställningar → Personer). Claiming one's own placeholder is not merging in this sense.
    var canMergeMembers: Bool { role == .owner }
    /// Only a participant is asked "Är du Kim från webbappen?": the owner mapped themselves when importing.
    var asksToClaimPlaceholders: Bool { role == .participant }

    /// Only the person who logged a transaction changes or deletes it (docs/ANALYS.md, U3). The owner may also tidy
    /// up imported transactions of a person nobody has claimed, and anyone may fix one whose person is unknown.
    func canEdit(_ transaction: Transaction, me: Member?, members: [UUID: Member]) -> Bool {
        guard let memberID = transaction.memberID, let member = members[memberID] else { return true }
        if member.id == me?.id { return true }
        return member.isPlaceholder && role == .owner
    }

    /// Importing a file (Inställningar → Importera): the owner brings in everyone's transactions, for example the
    /// whole household's export; anyone else only what they could add themselves.
    func canImport(_ transaction: Transaction, me: Member?, members: [UUID: Member]) -> Bool {
        role == .owner || canEdit(transaction, me: me, members: members)
    }

    // MARK: Data from iCloud

    /// Whether a change from iCloud is taken. On the owner's devices a change to the owner's data saved by someone
    /// else is rejected, and the local version is sent again. Everything else is taken.
    ///
    /// - Parameters:
    ///   - author: who saved the record, `nil` when unknown (taken).
    ///   - ownerNames: how the owner can appear: `CKCurrentUserDefaultName` in their own database, and their real
    ///     user record name.
    func acceptsChange(to data: HouseholdData, by author: String?, ownerNames: Set<String>) -> Bool {
        guard role == .owner, Self.ownerManaged.contains(data), let author else { return true }
        return ownerNames.contains(author)
    }

    /// A participant always takes the owner's version of the owner's data, whatever the dates say.
    func serverAlwaysWins(for data: HouseholdData) -> Bool {
        role == .participant && Self.ownerManaged.contains(data)
    }

    /// The app never deletes the owner's data, so on the owner's devices a deletion from elsewhere is undone.
    func undoesDeletion(of data: HouseholdData) -> Bool {
        role == .owner && Self.ownerManaged.contains(data)
    }
}

/// Changing a transaction the policy doesn't allow (`TransactionStore`).
nonisolated struct NotAllowedError: LocalizedError {
    var errorDescription: String? {
        String(localized: "Du kan bara ändra dina egna transaktioner.")
    }
}
