import Foundation
import SwiftData
import Testing
@testable import Transactions

@MainActor
@Suite("Household seeding and stores")
struct HouseholdTests {
    @Test func ownerGetsBuiltInCategoriesSettingsAndAMember() async throws {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap()
        #expect(dependencies.categoryStore.categories.map(\.id) == BuiltInCategories.all.map(\.id))
        #expect(try await dependencies.repositories.householdSettings.fetch() != nil)
        let me = try #require(dependencies.memberStore.me)
        #expect(me.userRecordName == HouseholdSeeder.ownerUserRecordName)
        #expect(me.colorIndex == 0)
        #expect(dependencies.loader.isLoaded)
    }

    @Test func seedingAgainChangesNothing() async throws {
        let dependencies = AppDependencies.inMemory()
        let seeder = HouseholdSeeder(repositories: dependencies.repositories, role: .owner)
        try await seeder.seed()
        // The owner renames and archives a built-in category; seeding again must not undo it.
        var groceries = try #require(try await dependencies.repositories.categories.fetchAll().first { $0.id == "groceries" })
        groceries.name = "Mat"
        groceries.isArchived = true
        try await dependencies.repositories.categories.save([groceries])
        try await seeder.seed()

        let categories = try await dependencies.repositories.categories.fetchAll()
        #expect(categories.count == BuiltInCategories.all.count)
        #expect(categories.first { $0.id == "groceries" } == groceries)
        #expect(try await dependencies.repositories.members.fetchAll().count == 1)
    }

    @Test func seededRowsLoseToICloudVersions() async throws {
        let dependencies = AppDependencies.inMemory()
        try await HouseholdSeeder(repositories: dependencies.repositories, role: .owner).seed()
        let context = dependencies.modelContainer.mainContext
        let modified = try context.fetch(FetchDescriptor<CategoryEntity>()).map(\.modifiedAt)
        #expect(modified.allSatisfy { $0 == .distantPast })
    }

    @Test func participantSeedsOnlyTheirOwnMember() async throws {
        let dependencies = AppDependencies.inMemory(role: .participant, userRecordName: "_partner")
        await dependencies.loader.bootstrap()
        #expect(dependencies.categoryStore.categories.isEmpty)
        #expect(try await dependencies.repositories.householdSettings.fetch() == nil)
        #expect(dependencies.memberStore.me?.userRecordName == "_partner")
    }

    @Test func newMemberGetsTheFreeColour() async throws {
        let dependencies = AppDependencies.inMemory(role: .participant, userRecordName: "_partner")
        try await dependencies.repositories.members.save(Member(userRecordName: "_owner", displayName: "Ägaren", colorIndex: 0))
        await dependencies.loader.bootstrap()
        #expect(dependencies.memberStore.me?.colorIndex == 1)
    }

    @Test func onlyTheOwnerCanSaveCategories() async throws {
        let owner = AppDependencies.inMemory()
        await owner.loader.bootstrap()
        #expect(await owner.categoryStore.save([TransactionCategory(name: "Husdjur")]))
        #expect(owner.categoryStore.categories.contains { $0.name == "Husdjur" })

        let participant = AppDependencies.inMemory(role: .participant, userRecordName: "_partner")
        await participant.loader.bootstrap()
        #expect(!participant.categoryStore.canManage)
        #expect(!(await participant.categoryStore.save([TransactionCategory(name: "Husdjur")])))
        #expect(try await participant.repositories.categories.fetchAll().isEmpty)
    }

    @Test func pickerIsAlphabeticalAndKeepsTheCurrentArchivedCategory() async throws {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap()
        var car = try #require(dependencies.categoryStore.byID["car"])
        car.isArchived = true
        await dependencies.categoryStore.save([car])

        let names = dependencies.categoryStore.pickerCategories().map(\.name)
        #expect(!names.contains("Bil"))
        #expect(names == names.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        #expect(dependencies.categoryStore.pickerCategories(including: "car").contains { $0.id == "car" })
    }

    @Test func transactionStoreSavesAndDeletes() async throws {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap()
        let me = try #require(dependencies.memberStore.me)
        let transaction = Transaction(kind: .expense, amount: 99, memberID: me.id, categoryID: "groceries")
        #expect(await dependencies.transactionStore.save(transaction))
        #expect(dependencies.transactionStore.transactions(of: me.id) == [transaction])
        #expect(await dependencies.transactionStore.delete(id: transaction.id))
        #expect(dependencies.transactionStore.transactions.isEmpty)
    }

    @Test func renameMe() async throws {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap()
        #expect(await dependencies.memberStore.renameMe(to: "  Andreas "))
        #expect(dependencies.memberStore.me?.displayName == "Andreas")
        #expect(!(await dependencies.memberStore.renameMe(to: "   ")))
        #expect(dependencies.memberStore.me?.displayName == "Andreas")
    }
}
