import CloudKit
import Foundation
import SwiftData
import Testing
@testable import Transactions

private let zone = CloudZone.ownHousehold
private let earlier = Date(timeIntervalSince1970: 1_800_000_000)
private let later = Date(timeIntervalSince1970: 1_800_000_600)
/// Before any local edit made while the tests run.
private let longAgo = Date(timeIntervalSince1970: 1_600_000_000)

/// Records what the decorators queue.
private final class RecordingQueue: CloudChangeQueue {
    var changes: [CloudChange] = []
    func enqueue(_ changes: [CloudChange]) { self.changes += changes }
}

/// The local side of sync, without network (docs/PLAN.md, 3.2 and 3.5).
@MainActor
@Suite("CloudLocalStore")
struct CloudLocalStoreTests {
    let dependencies = AppDependencies.inMemory()
    var context: ModelContext { dependencies.modelContainer.mainContext }
    var repositories: AppDependencies.Repositories { dependencies.repositories }

    private func store(role: HouseholdRole = .owner, author: String? = nil) -> CloudLocalStore {
        CloudLocalStore(modelContainer: dependencies.modelContainer, role: role, ownerRecordNames: [CKCurrentUserDefaultName], authorOf: { _ in author })
    }

    private func entity(_ id: UUID) throws -> TransactionEntity {
        try #require(try context.fetch(FetchDescriptor<TransactionEntity>(predicate: #Predicate { $0.id == id })).first)
    }

    // MARK: Incoming

    @Test func newRecordIsInserted() async throws {
        let local = store()
        let transaction = Transaction(kind: .expense, amount: 254, categoryID: "groceries", createdAt: earlier)
        let record = RecordMapping.record(for: transaction, modifiedAt: later, zoneID: zone, systemFields: nil)

        let outcome = await local.apply([record])
        #expect(outcome.changed == [.transaction])
        #expect(outcome.reupload.isEmpty)
        let row = try entity(transaction.id)
        #expect(row.toDomain() == transaction)
        #expect(row.modifiedAt == later)
        #expect(row.cloudSystemFields != nil)
    }

    @Test func newerServerVersionOverwrites() async throws {
        var transaction = Transaction(kind: .expense, amount: 100, createdAt: earlier)
        try await repositories.transactions.save(transaction)
        transaction.amount = 150
        let record = RecordMapping.record(for: transaction, modifiedAt: later, zoneID: zone, systemFields: nil)

        let outcome = await store().apply([record])
        #expect(outcome.changed == [.transaction])
        #expect(try entity(transaction.id).amount == 150)
    }

    @Test func newerLocalVersionIsKeptAndSentAgain() async throws {
        var transaction = Transaction(kind: .expense, amount: 100, createdAt: earlier)
        try await repositories.transactions.save(transaction)
        transaction.amount = 175
        try await repositories.transactions.save(transaction)  // a local edit: modifiedAt = now

        var server = transaction
        server.amount = 999
        let record = RecordMapping.record(for: server, modifiedAt: longAgo, zoneID: zone, systemFields: nil)
        let outcome = await store().apply([record])

        #expect(outcome.changed.isEmpty)
        #expect(outcome.reupload == [.save(transaction.id.uuidString)])
        let row = try entity(transaction.id)
        #expect(row.amount == 175)
        #expect(row.cloudSystemFields != nil)
    }

    @Test func deletionRemovesTheRow() async throws {
        let transaction = Transaction(kind: .withdrawal, amount: 500)
        try await repositories.transactions.save(transaction)
        let outcome = await store().applyDeletions([(CKRecord.ID(recordName: transaction.id.uuidString, zoneID: zone), "Transaction")])
        #expect(outcome.changed == [.transaction])
        #expect(try await repositories.transactions.fetchAll().isEmpty)
    }

    // MARK: Owner's data (3.5)

    @Test func ownerRejectsSomeoneElsesCategoryChange() async throws {
        try await repositories.categories.save([TransactionCategory(id: "car", name: "Bil")])
        let renamed = TransactionCategory(id: "car", name: "Bilen")
        let record = RecordMapping.record(for: renamed, modifiedAt: later, zoneID: zone, systemFields: nil)

        let outcome = await store(role: .owner, author: "_partner").apply([record])
        #expect(outcome.changed.isEmpty)
        #expect(outcome.reupload == [.save("car")])
        #expect(try await repositories.categories.fetchAll().first?.name == "Bil")
    }

    @Test func ownerRemovesACategoryCreatedBySomeoneElse() async throws {
        let created = TransactionCategory(id: "pets", name: "Husdjur")
        let record = RecordMapping.record(for: created, modifiedAt: later, zoneID: zone, systemFields: nil)
        let outcome = await store(role: .owner, author: "_partner").apply([record])
        #expect(outcome.reupload == [.delete("pets")])
        #expect(try await repositories.categories.fetchAll().isEmpty)
    }

    @Test func ownerAcceptsTheirOwnCategoryChange() async throws {
        try await repositories.categories.save([TransactionCategory(id: "car", name: "Bil")])
        let record = RecordMapping.record(for: TransactionCategory(id: "car", name: "Bilen"), modifiedAt: later, zoneID: zone, systemFields: nil)
        let outcome = await store(role: .owner, author: CKCurrentUserDefaultName).apply([record])
        #expect(outcome.changed == [.category])
        #expect(try await repositories.categories.fetchAll().first?.name == "Bilen")
    }

    @Test func ownerUndoesACategoryDeletion() async throws {
        try await repositories.categories.save([TransactionCategory(id: "car", name: "Bil")])
        let outcome = await store(role: .owner).applyDeletions([(CKRecord.ID(recordName: "car", zoneID: zone), "Category")])
        #expect(outcome.reupload == [.save("car")])
        #expect(try await repositories.categories.fetchAll().count == 1)
    }

    @Test func participantAlwaysTakesTheOwnersCategories() async throws {
        let participant = AppDependencies.inMemory(role: .participant, userRecordName: "_partner")
        try await participant.repositories.categories.save([TransactionCategory(id: "car", name: "Lokal ändring")])
        // Even though the local row is newer, the owner's version wins.
        let record = RecordMapping.record(for: TransactionCategory(id: "car", name: "Bil"), modifiedAt: .distantPast, zoneID: zone, systemFields: nil)
        let local = CloudLocalStore(modelContainer: participant.modelContainer, role: .participant, authorOf: { _ in "_owner" })
        try await participant.repositories.categories.save([TransactionCategory(id: "car", name: "Ändrad igen")])

        let outcome = await local.apply([record])
        #expect(outcome.reupload.isEmpty)
        #expect(try await participant.repositories.categories.fetchAll().first?.name == "Bil")
    }

    @Test func participantNeverSendsTheOwnersData() async throws {
        let participant = AppDependencies.inMemory(role: .participant, userRecordName: "_partner")
        try await participant.repositories.categories.save([TransactionCategory(id: "car", name: "Bil")])
        try await participant.repositories.householdSettings.save(HouseholdSettings())
        let transaction = Transaction(kind: .expense, amount: 1)
        try await participant.repositories.transactions.save(transaction)

        let local = CloudLocalStore(modelContainer: participant.modelContainer, role: .participant)
        #expect(await local.record(for: CKRecord.ID(recordName: "car", zoneID: zone)) == nil)
        #expect(await local.record(for: CKRecord.ID(recordName: HouseholdSettings.recordName, zoneID: zone)) == nil)
        #expect(await local.record(for: CKRecord.ID(recordName: transaction.id.uuidString, zoneID: zone)) != nil)
        #expect(await local.allChanges() == [.save(transaction.id.uuidString)])
    }

    // MARK: Outgoing

    @Test func outgoingRecordUsesTheSavedSystemFields() async throws {
        let transaction = Transaction(kind: .expense, amount: 100, categoryID: "car")
        try await repositories.transactions.save(transaction)
        let local = store()
        let id = CKRecord.ID(recordName: transaction.id.uuidString, zoneID: zone)

        let first = try #require(await local.record(for: id))
        #expect(first.recordType == "Transaction")
        #expect(first[CloudField.amount] as? Int == 100)
        await local.didSave([first])
        // The sync store has its own context; its changes reach the main context once saved.
        await local.save()
        #expect(try entity(transaction.id).cloudSystemFields != nil)

        await local.forgetSystemFields(for: id)
        await local.save()
        #expect(try entity(transaction.id).cloudSystemFields == nil)
        #expect(await local.record(for: CKRecord.ID(recordName: UUID().uuidString, zoneID: zone)) == nil)
    }

    @Test func allChangesListsEveryRow() async throws {
        await dependencies.loader.bootstrap()
        let names = Set(await store().allChanges().map(\.recordName))
        #expect(names.isSuperset(of: BuiltInCategories.all.map(\.id)))
        #expect(names.contains(HouseholdSettings.recordName))
        #expect(names.contains(try #require(dependencies.memberStore.me).id.uuidString))
    }

    // MARK: Decorators

    @Test func decoratorsQueueOnlyRealChanges() async throws {
        let local = store()
        let queue = RecordingQueue()
        let transactions = SyncingTransactionRepository(inner: repositories.transactions, local: local, queue: queue)

        var transaction = Transaction(kind: .expense, amount: 100, categoryID: "car")
        try await transactions.save(transaction)
        #expect(queue.changes == [.save(transaction.id.uuidString)])

        try await transactions.save(transaction)
        #expect(queue.changes.count == 1)

        // Within the same instant `modifiedAt` may not move far, so step past the first edit.
        try await Task.sleep(for: .milliseconds(5))
        transaction.amount = 120
        try await transactions.save(transaction)
        #expect(queue.changes.count == 2)

        try await transactions.delete(id: transaction.id)
        #expect(queue.changes.last == .delete(transaction.id.uuidString))
    }

    @Test func participantsCategoryChangesAreNotQueued() async throws {
        let participant = AppDependencies.inMemory(role: .participant, userRecordName: "_partner")
        let local = CloudLocalStore(modelContainer: participant.modelContainer, role: .participant)
        let queue = RecordingQueue()
        let categories = SyncingCategoryRepository(inner: participant.repositories.categories, local: local, queue: queue)
        let settings = SyncingHouseholdSettingsRepository(inner: participant.repositories.householdSettings, local: local, queue: queue)
        try await categories.save([TransactionCategory(name: "Husdjur")])
        try await settings.save(HouseholdSettings(name: "Hemma"))
        #expect(queue.changes.isEmpty)
    }

    // MARK: Two devices of the same user

    @Test func duplicateMembersAreMerged() async throws {
        await dependencies.loader.bootstrap()
        let me = try #require(dependencies.memberStore.me)
        // The user's other device made its own member before the two had synced.
        let other = Member(userRecordName: me.userRecordName, displayName: "Jag", colorIndex: 0)
        try await repositories.members.save(other)
        let mine = Transaction(kind: .expense, amount: 1, memberID: me.id, categoryID: "car")
        let fromOther = Transaction(kind: .expense, amount: 2, memberID: other.id, categoryID: "car")
        try await repositories.transactions.save([mine, fromOther])

        await dependencies.memberService.deduplicateMembers()

        let members = try await repositories.members.fetchAll()
        let kept = [me, other].min { $0.id.uuidString < $1.id.uuidString }!
        #expect(members.map(\.id) == [kept.id])
        #expect(try await repositories.transactions.fetchAll().allSatisfy { $0.memberID == kept.id })
    }
}
