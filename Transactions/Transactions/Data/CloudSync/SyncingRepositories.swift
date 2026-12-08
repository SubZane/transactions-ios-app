import Foundation

// Decorators around the SwiftData repositories: they save locally as before and then queue what actually changed
// for iCloud (docs/PLAN.md, 3.2). "Actually changed" is read from `modifiedAt` before and after the save, so saving
// an unchanged value sends nothing. Changes from iCloud don't come through here (`CloudLocalStore` writes them), so
// they're never sent back. Same pattern as Reseppi.

private extension CloudLocalStore {
    /// Saves for the records `save` created or changed. `save` runs where it's called (the main context); the
    /// snapshots are read in the sync store's own context, which sees what the save wrote.
    nonisolated func changedRecords(of type: CloudRecordType, recordNames names: [String], during save: () async throws -> Void) async rethrows -> [CloudChange] {
        let before = await modifiedDates(of: type, recordNames: names)
        try await save()
        let after = await modifiedDates(of: type, recordNames: names)
        return names.compactMap { name in
            guard let modifiedAt = after[name], before[name] == nil || before[name] != modifiedAt else { return nil }
            return .save(name)
        }
    }
}

final class SyncingTransactionRepository: TransactionRepository {
    private let inner: TransactionRepository
    private let local: CloudLocalStore
    private let queue: CloudChangeQueue

    init(inner: TransactionRepository, local: CloudLocalStore, queue: CloudChangeQueue) {
        self.inner = inner
        self.local = local
        self.queue = queue
    }

    func fetchAll() async throws -> [Transaction] { try await inner.fetchAll() }

    func save(_ transactions: [Transaction]) async throws {
        let changes = try await local.changedRecords(of: .transaction, recordNames: transactions.map(\.id.uuidString)) {
            try await inner.save(transactions)
        }
        queue.enqueue(changes)
    }

    func delete(ids: [UUID]) async throws {
        try await inner.delete(ids: ids)
        queue.enqueue(ids.map { .delete($0.uuidString) })
    }
}

final class SyncingCategoryRepository: CategoryRepository {
    private let inner: CategoryRepository
    private let local: CloudLocalStore
    private let queue: CloudChangeQueue

    init(inner: CategoryRepository, local: CloudLocalStore, queue: CloudChangeQueue) {
        self.inner = inner
        self.local = local
        self.queue = queue
    }

    func fetchAll() async throws -> [TransactionCategory] { try await inner.fetchAll() }

    /// A participant's category changes are never sent: categories are the owner's (`CloudLocalStore.record(for:)`
    /// refuses them too).
    func save(_ categories: [TransactionCategory]) async throws {
        let changes = try await local.changedRecords(of: .category, recordNames: categories.map(\.id)) {
            try await inner.save(categories)
        }
        if local.policy.mayWrite(.categories) { queue.enqueue(changes) }
    }

    func delete(ids: [String]) async throws {
        try await inner.delete(ids: ids)
        if local.policy.mayWrite(.categories) { queue.enqueue(ids.map { .delete($0) }) }
    }
}

final class SyncingMemberRepository: MemberRepository {
    private let inner: MemberRepository
    private let local: CloudLocalStore
    private let queue: CloudChangeQueue

    init(inner: MemberRepository, local: CloudLocalStore, queue: CloudChangeQueue) {
        self.inner = inner
        self.local = local
        self.queue = queue
    }

    func fetchAll() async throws -> [Member] { try await inner.fetchAll() }

    func save(_ member: Member) async throws {
        let changes = try await local.changedRecords(of: .member, recordNames: [member.id.uuidString]) {
            try await inner.save(member)
        }
        queue.enqueue(changes)
    }

    func delete(id: UUID) async throws {
        try await inner.delete(id: id)
        queue.enqueue([.delete(id.uuidString)])
    }
}

final class SyncingHouseholdSettingsRepository: HouseholdSettingsRepository {
    private let inner: HouseholdSettingsRepository
    private let local: CloudLocalStore
    private let queue: CloudChangeQueue

    init(inner: HouseholdSettingsRepository, local: CloudLocalStore, queue: CloudChangeQueue) {
        self.inner = inner
        self.local = local
        self.queue = queue
    }

    func fetch() async throws -> HouseholdSettings? { try await inner.fetch() }

    func save(_ settings: HouseholdSettings) async throws {
        let changes = try await local.changedRecords(of: .householdSettings, recordNames: [HouseholdSettings.recordName]) {
            try await inner.save(settings)
        }
        if local.policy.mayWrite(.settings) { queue.enqueue(changes) }
    }
}
