import Foundation
import SwiftData
import Testing
@testable import Transactions

/// The repository contract the sync in phase 3 relies on, in particular `modifiedAt`.
@MainActor
@Suite("SwiftData repositories")
struct SwiftDataRepositoryTests {
    let dependencies = AppDependencies.inMemory()
    var repositories: AppDependencies.Repositories { dependencies.repositories }
    var context: ModelContext { dependencies.modelContainer.mainContext }

    private func transactionEntity(_ id: UUID) throws -> TransactionEntity {
        try #require(try context.fetch(FetchDescriptor<TransactionEntity>(predicate: #Predicate { $0.id == id })).first)
    }

    @Test func transactionRoundTrip() async throws {
        let member = UUID()
        let transaction = Transaction(
            kind: .expense, amount: 254, note: "ICA Maxi", day: Day(year: 2025, month: 11, day: 19),
            memberID: member, categoryID: "groceries", legacyID: 42
        )
        try await repositories.transactions.save(transaction)
        #expect(try await repositories.transactions.fetchAll() == [transaction])
    }

    @Test func transactionsAreNewestDayFirstThenNewestCreated() async throws {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let older = Transaction(kind: .expense, amount: 1, day: Day(year: 2025, month: 11, day: 1), createdAt: base)
        let sameDayFirst = Transaction(kind: .withdrawal, amount: 2, day: Day(year: 2025, month: 11, day: 19), createdAt: base)
        let sameDayLater = Transaction(kind: .expense, amount: 3, day: Day(year: 2025, month: 11, day: 19), createdAt: base + 60)
        try await repositories.transactions.save([older, sameDayFirst, sameDayLater])
        #expect(try await repositories.transactions.fetchAll().map(\.amount) == [3, 2, 1])
    }

    @Test func newRowsStartAtDistantPast() async throws {
        let transaction = Transaction(kind: .expense, amount: 100)
        try await repositories.transactions.save(transaction)
        #expect(try transactionEntity(transaction.id).modifiedAt == .distantPast)
    }

    @Test func onlyRealChangesMoveModifiedAt() async throws {
        var transaction = Transaction(kind: .expense, amount: 100)
        try await repositories.transactions.save(transaction)

        try await repositories.transactions.save(transaction)
        #expect(try transactionEntity(transaction.id).modifiedAt == .distantPast)

        transaction.amount = 150
        try await repositories.transactions.save(transaction)
        let edited = try transactionEntity(transaction.id).modifiedAt
        #expect(edited > .distantPast)
        #expect(try await repositories.transactions.fetchAll().first?.amount == 150)
    }

    @Test func overwriteFromICloudDoesNotCountAsAnEdit() async throws {
        var transaction = Transaction(kind: .expense, amount: 100)
        try await repositories.transactions.save(transaction)
        transaction.note = "Från partnern"
        let entity = try transactionEntity(transaction.id)
        entity.overwrite(with: transaction)
        try context.save()
        #expect(entity.modifiedAt == .distantPast)
        #expect(try await repositories.transactions.fetchAll().first?.note == "Från partnern")
    }

    @Test func deleteTransactions() async throws {
        let keep = Transaction(kind: .expense, amount: 1)
        let remove = Transaction(kind: .expense, amount: 2)
        try await repositories.transactions.save([keep, remove])
        try await repositories.transactions.delete(id: remove.id)
        #expect(try await repositories.transactions.fetchAll() == [keep])
    }

    @Test func categoriesBySortOrderIncludingArchived() async throws {
        let other = TransactionCategory(id: "other", name: "Other", requiresNote: true, sortOrder: 2)
        let groceries = TransactionCategory(id: "groceries", name: "Groceries", colorName: "primary", symbolName: "cart", sortOrder: 1)
        let archived = TransactionCategory(name: "Old", isArchived: true, sortOrder: 3)
        try await repositories.categories.save([other, groceries, archived])
        #expect(try await repositories.categories.fetchAll() == [groceries, other, archived])
    }

    @Test func savingACategoryAgainUpdatesIt() async throws {
        var category = TransactionCategory(id: "car", name: "Car")
        try await repositories.categories.save([category])
        category.isArchived = true
        try await repositories.categories.save([category])
        #expect(try await repositories.categories.fetchAll() == [category])
    }

    @Test func membersSaveUpdateDelete() async throws {
        var me = Member(userRecordName: "_abc", displayName: "Andreas", colorIndex: 0)
        let partner = Member(displayName: "Partner", colorIndex: 1, legacyUserID: 2)
        try await repositories.members.save(me)
        try await repositories.members.save(partner)
        #expect(partner.isPlaceholder)

        me.displayName = "Andreas L"
        try await repositories.members.save(me)
        #expect(try await repositories.members.fetchAll() == [me, partner])

        try await repositories.members.delete(id: partner.id)
        #expect(try await repositories.members.fetchAll() == [me])
    }

    @Test func householdSettingsIsASingleRow() async throws {
        #expect(try await repositories.householdSettings.fetch() == nil)
        try await repositories.householdSettings.save(HouseholdSettings(name: "Hemma"))
        try await repositories.householdSettings.save(HouseholdSettings(name: "Hushållet", currencyCode: "SEK"))
        #expect(try await repositories.householdSettings.fetch() == HouseholdSettings(name: "Hushållet", currencyCode: "SEK"))
        #expect(try context.fetchCount(FetchDescriptor<HouseholdSettingsEntity>()) == 1)
    }

    @Test func roleControlsCategoryManagement() {
        #expect(HouseholdPolicy(role: .owner).canManageCategories)
        #expect(!HouseholdPolicy(role: .participant).canManageCategories)
    }
}
