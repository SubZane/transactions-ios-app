import Foundation
import Testing
@testable import Transactions

/// The shape `scripts/export_webapp.php` writes. Synthetic people and amounts.
private let exportJSON = #"""
{
  "format": "housebalance-webapp-export",
  "version": 1,
  "exported_at": "2026-11-26T20:00:00Z",
  "users": [
    { "id": 1, "firstname": "Alex", "surname": "Andersson" },
    { "id": 3, "firstname": "Kim", "surname": "Karlsson" }
  ],
  "categories": [
    { "id": 1, "name": "Children", "type": "expense", "color": "primary" },
    { "id": 2, "name": "Groceries", "type": "expense", "color": "primary" },
    { "id": 4, "name": "Other", "type": "expense", "color": "neutral" },
    { "id": 10, "name": "Deposit", "type": "expense", "color": "success" }
  ],
  "transactions": [
    { "id": 5, "user_id": 1, "category_id": 1, "type": "expense", "amount": 1390, "description": "Klocka ", "transaction_date": "2025-11-19", "created_at": "2025-11-19 12:38:18" },
    { "id": 6, "user_id": 1, "category_id": 2, "type": "expense", "amount": 1668, "description": null, "transaction_date": "2025-11-21", "created_at": "2025-11-26 07:11:55" },
    { "id": 7, "user_id": 1, "category_id": null, "type": "withdrawal", "amount": 852, "description": "", "transaction_date": "2025-11-28", "created_at": "2025-11-28 21:53:24" },
    { "id": 8, "user_id": 3, "category_id": 10, "type": "expense", "amount": 500, "description": "Insättning", "transaction_date": "2025-11-29", "created_at": null },
    { "id": 9, "user_id": 3, "category_id": 4, "type": "deposit", "amount": 200, "description": "Gammal typ", "transaction_date": "2025-11-30", "created_at": "2025-11-30 08:00:00" },
    { "id": 10, "user_id": 3, "category_id": 2, "type": "expense", "amount": 99, "description": "Trasigt datum", "transaction_date": "30/11/2025", "created_at": null }
  ]
}
"""#

private func export() throws -> WebAppExport {
    try WebAppExport.decode(Data(exportJSON.utf8))
}

@Suite("Web app import: plan")
struct WebAppImportPlanTests {
    let me = Member(userRecordName: "__defaultOwner__", displayName: "Alex", colorIndex: 0)

    private func plan(_ options: WebAppImportOptions? = nil, existing: [Transaction] = [], members: [Member]? = nil,
                      categories: [TransactionCategory] = BuiltInCategories.all) throws -> WebAppImportPlan {
        let export = try export()
        return WebAppImporter.plan(
            export, options: options ?? .suggested(for: export, myName: "alex"), me: me,
            existingCategories: categories, existingMembers: members ?? [me], existingTransactions: existing
        )
    }

    @Test func decodesAndRejectsOtherFiles() throws {
        let export = try export()
        #expect(export.users.count == 2)
        #expect(export.transactions.count == 6)
        #expect(throws: WebAppImportError.unreadable) { try WebAppExport.decode(Data("{}".utf8)) }
        #expect(throws: WebAppImportError.unreadable) {
            try WebAppExport.decode(Data(exportJSON.replacingOccurrences(of: "housebalance-webapp-export", with: "other").utf8))
        }
        #expect(throws: WebAppImportError.newerVersion) {
            try WebAppExport.decode(Data(exportJSON.replacingOccurrences(of: "\"version\": 1", with: "\"version\": 2").utf8))
        }
    }

    @Test func suggestsTheUserWithTheOwnersName() throws {
        let options = WebAppImportOptions.suggested(for: try export(), myName: "ALEX")
        #expect(options.targets == [1: .me, 3: .partner])
    }

    @Test func mapsBuiltInCategoriesAndCreatesTheRest() throws {
        let plan = try plan()
        #expect(plan.categories.map(\.id) == ["legacy-10"])
        #expect(plan.categories.first?.name == "Deposit")
        #expect(plan.categories.first?.legacyID == 10)
        let byLegacy = Dictionary(uniqueKeysWithValues: plan.transactions.map { ($0.legacyID!, $0) })
        #expect(byLegacy[5]?.categoryID == "children")
        #expect(byLegacy[6]?.categoryID == "groceries")
        #expect(byLegacy[8]?.categoryID == "legacy-10")
    }

    @Test func transactionsKeepTheirValues() throws {
        let byLegacy = Dictionary(uniqueKeysWithValues: try plan().transactions.map { ($0.legacyID!, $0) })
        let first = try #require(byLegacy[5])
        #expect(first.kind == .expense)
        #expect(first.amount == 1390)
        #expect(first.note == "Klocka")
        #expect(first.day == Day(year: 2025, month: 11, day: 19))
        #expect(first.memberID == me.id)
        #expect(first.createdAt == WebAppImporter.createdAt("2025-11-19 12:38:18"))
        #expect(byLegacy[7]?.kind == .withdrawal)
        #expect(byLegacy[7]?.categoryID == nil)
        // The old "deposit" type is a withdrawal, and withdrawals never have a category.
        #expect(byLegacy[9]?.kind == .withdrawal)
        #expect(byLegacy[9]?.categoryID == nil)
    }

    @Test func unreadableDatesAreSkipped() throws {
        let plan = try plan()
        #expect(plan.skipped == 1)
        #expect(!plan.transactions.contains { $0.legacyID == 10 })
    }

    @Test func partnerGetsAPlaceholderWithTheFreeColour() throws {
        let plan = try plan()
        let placeholder = try #require(plan.members.first)
        #expect(plan.members.count == 1)
        #expect(placeholder.displayName == "Kim")
        #expect(placeholder.isPlaceholder)
        #expect(placeholder.legacyUserID == 3)
        #expect(placeholder.colorIndex == 1)
        #expect(plan.transactions.filter { $0.memberID == placeholder.id }.map(\.legacyID) == [8, 9])
    }

    @Test func categoryCanBecomeWithdrawals() throws {
        var options = WebAppImportOptions.suggested(for: try export(), myName: "Alex")
        options.categoriesAsWithdrawals = [10]
        let plan = try plan(options)
        #expect(plan.categories.isEmpty)
        let deposit = try #require(plan.transactions.first { $0.legacyID == 8 })
        #expect(deposit.kind == .withdrawal)
        #expect(deposit.categoryID == nil)
    }

    @Test func skippedUserIsLeftOut() throws {
        var options = WebAppImportOptions.suggested(for: try export(), myName: "Alex")
        options.targets[3] = .skip
        let plan = try plan(options)
        #expect(plan.members.isEmpty)
        #expect(plan.transactions.allSatisfy { $0.memberID == me.id })
        #expect(plan.skipped == 3)
    }

    @Test func runningAgainReusesEverything() throws {
        let first = try plan()
        let second = try plan(
            existing: first.transactions, members: [me] + first.members, categories: BuiltInCategories.all + first.categories
        )
        #expect(second.categories.isEmpty)
        #expect(second.members.isEmpty)
        #expect(Set(second.transactions.map(\.id)) == Set(first.transactions.map(\.id)))
        #expect(second.transactions == first.transactions)
    }

    @Test func totalsPerUser() throws {
        let totals = try export().totalsByUser
        #expect(totals[1] == Totals(expenses: 1390 + 1668, withdrawals: 852))
        #expect(totals[3] == Totals(expenses: 500 + 99, withdrawals: 200))
    }
}

@MainActor
@Suite("Web app import: household")
struct WebAppImportHouseholdTests {
    @Test func importSavesEverythingAndTheTotalsMatch() async throws {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap()
        await dependencies.memberStore.renameMe(to: "Alex")
        let export = try export()
        let options = WebAppImportOptions.suggested(for: export, myName: "Alex")

        let result = try #require(await dependencies.webAppImport.importFromWebApp(export, options: options))
        #expect(result.imported == 5)
        #expect(result.skipped == 1)
        #expect(result.createdCategories == 1)
        #expect(result.createdPlaceholders == 1)
        // Kim's unreadable row isn't imported, so only Alex's totals match the export.
        #expect(result.checks.first { $0.name == "Alex" }?.matches == true)
        #expect(result.checks.first { $0.name == "Kim" }?.matches == false)

        #expect(dependencies.transactionStore.transactions.count == 5)
        #expect(dependencies.memberStore.members.count == 2)
        #expect(dependencies.memberStore.me?.legacyUserID == 1)
        #expect(dependencies.categoryStore.byID["legacy-10"]?.name == "Deposit")

        // Running it again changes nothing.
        let again = try #require(await dependencies.webAppImport.importFromWebApp(export, options: options))
        #expect(again.createdCategories == 0)
        #expect(again.createdPlaceholders == 0)
        #expect(dependencies.transactionStore.transactions.count == 5)
        #expect(dependencies.memberStore.members.count == 2)
    }

    @Test func participantCanNotImport() async throws {
        let participant = AppDependencies.inMemory(role: .participant, userRecordName: "_partner")
        await participant.loader.bootstrap()
        let options = WebAppImportOptions.suggested(for: try export(), myName: "Kim")
        #expect(await participant.webAppImport.importFromWebApp(try export(), options: options) == nil)
        #expect(try await participant.repositories.transactions.fetchAll().isEmpty)
    }

    @Test func partnerClaimsTheirPlaceholder() async throws {
        // The partner's household after joining: the owner's import has synced in, and the partner has their own member.
        let partner = AppDependencies.inMemory(role: .participant, userRecordName: "_partnerRecord")
        let placeholder = Member(displayName: "Kim", colorIndex: 1, legacyUserID: 3)
        try await partner.repositories.members.save(Member(userRecordName: "__defaultOwner__", displayName: "Alex", colorIndex: 0))
        try await partner.repositories.members.save(placeholder)
        try await partner.repositories.transactions.save(Transaction(kind: .expense, amount: 500, memberID: placeholder.id, legacyID: 8))
        await partner.loader.bootstrap()
        let me = try #require(partner.memberStore.me)
        try await partner.repositories.transactions.save(Transaction(kind: .expense, amount: 42, memberID: me.id))
        await partner.loader.reload()
        #expect(partner.memberService.claimablePlaceholders.map(\.id) == [placeholder.id])

        #expect(await partner.memberService.claim(placeholder))

        let claimed = try #require(partner.memberStore.me)
        #expect(claimed.id == placeholder.id)
        #expect(claimed.userRecordName == "_partnerRecord")
        #expect(claimed.legacyUserID == 3)
        #expect(partner.memberStore.members.count == 2)
        #expect(partner.transactionStore.transactions(of: claimed.id).map(\.amount).sorted() == [42, 500])
        #expect(partner.memberService.claimablePlaceholders.isEmpty)
    }

    @Test func ownerIsNeverAskedToClaim() async throws {
        let owner = AppDependencies.inMemory()
        await owner.loader.bootstrap()
        try await owner.repositories.members.save(Member(displayName: "Kim", colorIndex: 1, legacyUserID: 3))
        await owner.loader.reload()
        #expect(owner.memberService.claimablePlaceholders.isEmpty)
    }
}
