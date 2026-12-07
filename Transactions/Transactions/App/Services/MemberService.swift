import Foundation
import Observation

/// The household's people beyond reading and renaming them (`MemberStore`): who may change which transaction,
/// placeholders from the import, and merging people (docs/ARKITEKTUR.md, 3.1).
@Observable
final class MemberService {
    /// Placeholders the user said "no" to, by id. Kept between launches.
    private var dismissedClaims: Set<String>

    @ObservationIgnored private let repositories: AppDependencies.Repositories
    @ObservationIgnored private let memberStore: MemberStore
    @ObservationIgnored private let role: HouseholdRole
    @ObservationIgnored private let loader: HouseholdLoader
    @ObservationIgnored private let errors: AppErrorCenter
    @ObservationIgnored private let defaults: UserDefaults

    private static let dismissedClaimsKey = "dismissedPlaceholderClaims"

    init(
        repositories: AppDependencies.Repositories, memberStore: MemberStore, role: HouseholdRole, loader: HouseholdLoader,
        errors: AppErrorCenter, defaults: UserDefaults = .standard
    ) {
        self.repositories = repositories
        self.memberStore = memberStore
        self.role = role
        self.loader = loader
        self.errors = errors
        self.defaults = defaults
        dismissedClaims = Set(defaults.stringArray(forKey: Self.dismissedClaimsKey) ?? [])
    }

    // MARK: Editing

    /// Only the person who logged a transaction changes or deletes it (docs/ANALYS.md, U3). The owner may also tidy
    /// up imported transactions of a person nobody has claimed, and anyone may fix one whose person is unknown.
    /// Upheld in the app, like the owner's categories (docs/PLAN.md, 3.5).
    func canEdit(_ transaction: Transaction) -> Bool {
        guard let memberID = transaction.memberID, let member = memberStore.byID[memberID] else { return true }
        if member.id == memberStore.me?.id { return true }
        return member.isPlaceholder && role == .owner
    }

    // MARK: Placeholders

    /// Imported people nobody has claimed yet, that the user hasn't said "no" to. Only for participants: the owner
    /// mapped themselves when importing.
    var claimablePlaceholders: [Member] {
        guard role == .participant, memberStore.me != nil else { return [] }
        return memberStore.members.filter { $0.isPlaceholder && !dismissedClaims.contains($0.id.uuidString) }
    }

    func dismissClaim(_ placeholder: Member) {
        dismissedClaims.insert(placeholder.id.uuidString)
        defaults.set(Array(dismissedClaims), forKey: Self.dismissedClaimsKey)
    }

    /// "Det är jag": the placeholder becomes the user's member, with the history from the web app. The user's own
    /// new member is merged into it and removed.
    @discardableResult
    func claim(_ placeholder: Member) async -> Bool {
        guard let me = memberStore.me, placeholder.isPlaceholder, placeholder.id != me.id else { return false }
        return await merge(me, into: placeholder)
    }

    // MARK: Merging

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
            await loader.reload()
            return true
        } catch {
            errors.report(error, while: String(localized: "Kunde inte slå ihop"))
            await loader.reload()
            return false
        }
    }

    /// Two of the user's own devices each create a member for the user before they've synced. They're merged as
    /// soon as both are here: every device keeps the same one (the smallest id), moves the other's transactions to
    /// it and deletes the other, so all devices end up the same. The caller reloads the stores.
    func deduplicateMembers() async {
        do {
            let members = try await repositories.members.fetchAll()
            let duplicates = Dictionary(grouping: members.filter { !$0.userRecordName.isEmpty }, by: \.userRecordName)
                .values.filter { $0.count > 1 }
            guard !duplicates.isEmpty else { return }
            let transactions = try await repositories.transactions.fetchAll()
            for group in duplicates {
                let sorted = group.sorted { $0.id.uuidString < $1.id.uuidString }
                let keep = sorted[0]
                let dropped = Set(sorted.dropFirst().map(\.id))
                let moved = transactions.filter { $0.memberID.map(dropped.contains) == true }.map { transaction in
                    var transaction = transaction
                    transaction.memberID = keep.id
                    return transaction
                }
                try await repositories.transactions.save(moved)
                for id in dropped { try await repositories.members.delete(id: id) }
            }
        } catch {
            errors.report(error, while: String(localized: "Kunde inte slå ihop personer"))
        }
    }
}
