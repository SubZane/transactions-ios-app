import Foundation

/// Changes from iCloud were written locally: reloads the stores they touched (docs/ARKITEKTUR.md, 3.1).
final class RemoteChangeRouter {
    private let stores: AppDependencies.Stores
    private let members: MemberService

    init(stores: AppDependencies.Stores, members: MemberService) {
        self.stores = stores
        self.members = members
    }

    func route(_ changed: Set<CloudRecordType>) async {
        if changed.contains(.member) {
            await members.deduplicateMembers()
        }
        if changed.contains(.householdSettings) { await stores.settings.load() }
        if changed.contains(.category) { await stores.categories.load() }
        if changed.contains(.member) { await stores.members.load() }
        // A member merged away moves transactions, so they're read again too.
        if changed.contains(.transaction) || changed.contains(.member) { await stores.transactions.load() }
    }
}
