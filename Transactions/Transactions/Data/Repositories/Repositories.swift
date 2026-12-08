import Foundation

// Storage-agnostic contracts. The app only talks to these protocols. iCloud sync (phase 3) wraps the SwiftData
// implementations in decorators that also queue each change for CloudKit, so stores and views don't change
// (docs/PLAN.md, 3.2). Same structure as Reseppi.
//
// All methods are `async throws` on purpose: local storage doesn't need it, but the sync decorators might.

protocol TransactionRepository: AnyObject {
    /// Newest day first; on the same day, the most recently created first.
    func fetchAll() async throws -> [Transaction]
    /// Saves several in one go (one save locally, one request to iCloud). Inserts new ones, updates existing ones.
    func save(_ transactions: [Transaction]) async throws
    func delete(ids: [UUID]) async throws
}

extension TransactionRepository {
    func save(_ transaction: Transaction) async throws { try await save([transaction]) }
    func delete(id: UUID) async throws { try await delete(ids: [id]) }
}

/// The app archives categories instead of deleting them, so old transactions keep theirs (docs/PLAN.md,
/// chapter 4). Only "Rensa all data" in debug and staging builds deletes.
protocol CategoryRepository: AnyObject {
    /// By `sortOrder`, archived ones included.
    func fetchAll() async throws -> [TransactionCategory]
    func save(_ categories: [TransactionCategory]) async throws
    func delete(ids: [String]) async throws
}

protocol MemberRepository: AnyObject {
    func fetchAll() async throws -> [Member]
    func save(_ member: Member) async throws
    func delete(id: UUID) async throws
}

protocol HouseholdSettingsRepository: AnyObject {
    /// `nil` when nothing has been saved yet.
    func fetch() async throws -> HouseholdSettings?
    func save(_ settings: HouseholdSettings) async throws
}
