import Foundation
import Testing
@testable import Transactions

private let alex = Member(userRecordName: "_a", displayName: "Alex", colorIndex: 0)
private let kim = Member(userRecordName: "_k", displayName: "Kim", colorIndex: 1)
private let placeholder = Member(displayName: "Sam", colorIndex: 1)
private let categories = BuiltInCategories.all
private let categoriesByID = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
private let owner = HouseholdPolicy(role: .owner)

private func parse(_ text: String) throws -> CSVImport.Parsed {
    try CSVImport.parse(Data(text.utf8))
}

private func plan(_ text: String, decisions: CSVImportDecisions = CSVImportDecisions(), me: Member = alex,
                  members: [Member] = [alex, kim], existing: [Transaction] = [], policy: HouseholdPolicy = owner) throws -> CSVImportPlan {
    CSVImporter.plan(try parse(text), decisions: decisions, me: me, members: members, categories: categories, existing: existing, policy: policy)
}

private func analyze(_ text: String, members: [Member] = [alex, kim]) throws -> CSVImportAnalysis {
    CSVImporter.analyze(try parse(text), me: alex, members: members, categories: categories)
}

/// What the duplicate check compares, for comparing transactions regardless of id and creation time.
private func keys(_ transactions: [Transaction]) -> [CSVImporter.Key] {
    transactions.map(CSVImporter.Key.init).sorted { "\($0)" < "\($1)" }
}

@Suite("CSV import")
struct CSVImportTests {
    let mine = [
        Transaction(kind: .expense, amount: 254, note: "ICA; mat", day: Day(year: 2026, month: 3, day: 2), memberID: alex.id, categoryID: "groceries"),
        Transaction(kind: .withdrawal, amount: 500, note: "=Bankomat", day: Day(year: 2026, month: 3, day: 1), memberID: alex.id),
        Transaction(kind: .expense, amount: 99, note: "Rad\nett \"citat\"", day: Day(year: 2026, month: 3, day: 3), memberID: alex.id, categoryID: "other"),
    ]

    @Test func whatTheExportWritesImportsIntoAnEmptyHousehold() throws {
        let data = CSVExport.data(mine, categories: categoriesByID, members: [alex.id: alex, kim.id: kim])
        let parsed = try CSVImport.parse(data)
        let plan = CSVImporter.plan(parsed, me: alex, members: [alex, kim], categories: categories, existing: [], policy: owner)
        #expect(parsed.invalidLines.isEmpty)
        #expect(keys(plan.transactions) == keys(mine))
        #expect(plan.duplicates == 0)
    }

    @Test func importingTheSameFileAgainAddsNothing() throws {
        let text = String(decoding: CSVExport.data(mine, categories: categoriesByID, members: [alex.id: alex]).dropFirst(3), as: UTF8.self)
        let again = try plan(text, existing: mine)
        #expect(again.transactions.isEmpty)
        #expect(again.duplicates == 3)
    }

    @Test func eachExistingTransactionCancelsOneEqualRow() throws {
        // Two equal coffees in the file, one already in the household: one comes in.
        let text = "Datum;Typ;Belopp;Kategori;Beskrivning;Person\n2026-03-01;Utgift;40;Restaurang;Kaffe;Alex\n2026-03-01;Utgift;40;Restaurang;kaffe ;Alex\n"
        let existing = [Transaction(kind: .expense, amount: 40, note: "Kaffe", day: Day(year: 2026, month: 3, day: 1), memberID: alex.id, categoryID: "restaurant")]
        let result = try plan(text, existing: existing)
        #expect(result.duplicates == 1)
        #expect(result.transactions.count == 1)
    }

    @Test func columnsByHeaderInAnyOrderWithCommasAndEnglish() throws {
        let text = "Person,Amount,Date,Type,Description,Category\r\nAlex,\"1 254,00\",2026-03-02,Expense,\"ICA, Maxi\",Djur\r\n"
        let result = try plan(text)
        let transaction = try #require(result.transactions.first)
        #expect(transaction.amount == 1_254)
        #expect(transaction.note == "ICA, Maxi")
        #expect(transaction.memberID == alex.id)
        // No category is called Djur. Without an answer: no category.
        #expect(transaction.categoryID == nil)
        #expect(try analyze(text).unknownCategories.map(\.name) == ["Djur"])
    }

    @Test func aFileWithoutTheColumnsIsRejected() {
        #expect(throws: CSVImportError.notAnExport) { try parse("Namn;Summa\nKim;5\n") }
        #expect(throws: CSVImportError.unreadable) { try parse("") }
    }

    @Test func unreadableRowsAreReportedByLine() throws {
        let text = "Datum;Typ;Belopp\n2026-02-30;Utgift;5\n2026-03-01;Lån;5\n2026-03-01;Utgift;12,50\n2026-03-01;Utgift;0\n\n2026-03-01;Uttag;5\n"
        let result = try plan(text)
        #expect(result.invalidLines == [2, 3, 4, 5])
        #expect(result.transactions.count == 1)
    }

    @Test func peopleMatchByNameAndAnEmptyPersonIsMe() throws {
        let text = "Datum;Typ;Belopp;Person\n2026-03-01;Uttag;5;\n2026-03-01;Uttag;6;ALEX\n2026-03-01;Uttag;7;Robin\n2026-03-01;Uttag;8;robin\n"
        let skipped = try plan(text)
        #expect(skipped.transactions.map(\.memberID) == [alex.id, alex.id])
        #expect(skipped.skippedPeople == 2)
        // Names that differ only in case are one question.
        #expect(try analyze(text).unknownPeople == [CSVImportAnalysis.Name(name: "Robin", rows: 2)])

        // The user says Robin is a misspelling of Kim.
        var decisions = CSVImportDecisions()
        decisions.people["robin"] = .member(kim.id)
        let mapped = try plan(text, decisions: decisions)
        #expect(mapped.transactions.map(\.memberID) == [alex.id, alex.id, kim.id, kim.id])
        #expect(mapped.skippedPeople == 0)
    }

    @Test func theOwnerImportsEveryonesRowsOthersOnlyTheirOwn() throws {
        let text = "Datum;Typ;Belopp;Person\n2026-03-01;Uttag;5;Kim\n2026-03-01;Uttag;6;Sam\n2026-03-01;Uttag;7;Alex\n"
        let asOwner = try plan(text, members: [alex, kim, placeholder])
        #expect(asOwner.notAllowed == 0)
        #expect(asOwner.transactions.map(\.memberID) == [kim.id, placeholder.id, alex.id])

        let asParticipant = try plan(text, members: [alex, kim, placeholder], policy: HouseholdPolicy(role: .participant))
        #expect(asParticipant.notAllowed == 2)
        #expect(asParticipant.transactions.map(\.memberID) == [alex.id])
    }

    @Test func suggestionsTakeNearMissesAndOtherwiseSkipOrCreate() throws {
        let text = "Datum;Typ;Belopp;Kategori;Person\n2026-03-01;Utgift;5;Livsmedl;Kimm\n2026-03-01;Utgift;6;Hobby;Robin\n"
        let analysis = try analyze(text)
        let asOwner = CSVImporter.suggestedDecisions(for: analysis, me: alex, members: [alex, kim], categories: categories, policy: owner)
        #expect(asOwner.people == ["kimm": .member(kim.id), "robin": .skip])
        #expect(asOwner.categories == ["livsmedl": .existing("groceries"), "hobby": .create])

        // A participant can't give rows to Kim or add categories.
        let participant = HouseholdPolicy(role: .participant)
        let asParticipant = CSVImporter.suggestedDecisions(for: analysis, me: alex, members: [alex, kim], categories: categories, policy: participant)
        #expect(asParticipant.people == ["kimm": .skip, "robin": .skip])
        #expect(asParticipant.categories["hobby"] == .uncategorized)
    }

    @Test func aCreatedCategoryIsAddedOnceAndOnlyWhenUsed() throws {
        let text = "Datum;Typ;Belopp;Kategori;Person\n2026-03-01;Utgift;5;Hobby;\n2026-03-02;Utgift;6;hobby;\n2026-03-03;Utgift;7;Djur;Robin\n"
        var decisions = CSVImportDecisions()
        decisions.categories = ["hobby": .create, "djur": .create]
        // Robin's row is skipped, so Djur isn't needed.
        let result = try plan(text, decisions: decisions)
        let hobby = try #require(result.categories.first)
        #expect(result.categories.map(\.name) == ["Hobby"])
        #expect(hobby.sortOrder > categories.map(\.sortOrder).max()!)
        #expect(result.transactions.map(\.categoryID) == [hobby.id, hobby.id])
        #expect(result.skippedPeople == 1)

        // Only the owner creates categories.
        let asParticipant = try plan(text, decisions: decisions, policy: HouseholdPolicy(role: .participant))
        #expect(asParticipant.categories.isEmpty)
        #expect(asParticipant.transactions.allSatisfy { $0.categoryID == nil })
    }

    @Test func distanceCountsEdits() {
        #expect(CSVImport.distance("Kim", "kim") == 0)
        #expect(CSVImport.distance("Kimm", "Kim") == 1)
        #expect(CSVImport.distance("Livsmedl", "Livsmedel") == 1)
        #expect(CSVImport.distance("Robin", "Kim") > 2)
    }

    @Test func withdrawalsGetNoCategoryAndArchivedCategoriesStillMatch() throws {
        var archived = TransactionCategory(id: "old", name: "Hobby", isArchived: true)
        archived.sortOrder = 99
        let text = "Datum;Typ;Belopp;Kategori\n2026-03-01;Uttag;5;Livsmedel\n2026-03-01;Utgift;6;hobby\n"
        let result = CSVImporter.plan(try parse(text), me: alex, members: [alex], categories: categories + [archived], existing: [], policy: owner)
        #expect(CSVImporter.analyze(try parse(text), me: alex, members: [alex], categories: categories + [archived]).isEmpty)
        #expect(result.transactions.map(\.categoryID) == [nil, "old"])
    }

    @Test func windows1252FromExcelReads() throws {
        let data = try #require("Datum;Typ;Belopp;Beskrivning\n2026-03-01;Utgift;5;Smörgås\n".data(using: .windowsCP1252))
        let parsed = try CSVImport.parse(data)
        #expect(parsed.rows.first?.note == "Smörgås")
    }
}

@Suite("Import and erase in a household")
@MainActor
struct ImportHouseholdTests {
    @Test func theOwnerImportsThePartnersTransactionsAndNewCategories() async throws {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap()
        let partner = Member(userRecordName: "_k", displayName: "Kim", colorIndex: 1)
        try await dependencies.repositories.members.save(partner)
        await dependencies.loader.reload()

        let parsed = try CSVImport.parse(Data("Datum;Typ;Belopp;Kategori;Person\n2026-03-01;Utgift;5;Hobby;Kim\n".utf8))
        var decisions = CSVImportDecisions()
        decisions.categories["hobby"] = .create
        let plan = CSVImporter.plan(
            parsed, decisions: decisions, me: dependencies.memberStore.me, members: dependencies.memberStore.members,
            categories: dependencies.categoryStore.categories, existing: [], policy: dependencies.policy
        )
        #expect(await dependencies.categoryStore.save(plan.categories))
        #expect(await dependencies.transactionStore.importTransactions(plan.transactions))
        // Saving it as an edit isn't allowed: only Kim edits Kim's transactions.
        #expect(!dependencies.transactionStore.canEdit(try #require(dependencies.transactionStore.transactions.first)))
        #expect(dependencies.categoryStore.categories.contains { $0.name == "Hobby" })
    }

    @Test func aParticipantCantImportSomeoneElses() async throws {
        let dependencies = AppDependencies.inMemory(role: .participant, userRecordName: "_partner")
        await dependencies.loader.bootstrap()
        let owner = Member(userRecordName: "_owner", displayName: "Alex")
        try await dependencies.repositories.members.save(owner)
        await dependencies.loader.reload()
        let theirs = Transaction(kind: .withdrawal, amount: 5, memberID: owner.id)
        #expect(!(await dependencies.transactionStore.importTransactions([theirs])))
        #expect(dependencies.transactionStore.transactions.isEmpty)
    }

    #if DEBUG || STAGING
    @Test func eraseAllLeavesOnlyTheUserAndTheBuiltInCategories() async throws {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap(withExamples: true)
        var groceries = try #require(dependencies.categoryStore.categories.first { $0.id == "groceries" })
        groceries.name = "Mat"
        groceries.isArchived = true
        try await dependencies.repositories.categories.save([groceries, TransactionCategory(name: "Hobby")])
        await dependencies.loader.reload()
        #expect(!dependencies.transactionStore.transactions.isEmpty)

        await dependencies.loader.eraseAll()

        #expect(dependencies.transactionStore.transactions.isEmpty)
        #expect(dependencies.memberStore.members.map(\.id) == [try #require(dependencies.memberStore.me).id])
        #expect(dependencies.categoryStore.categories == BuiltInCategories.all)
    }

    @Test func eraseAllDoesNothingInAJoinedHousehold() async throws {
        let dependencies = AppDependencies.inMemory(role: .participant, userRecordName: "_partner")
        await dependencies.loader.bootstrap()
        try await dependencies.repositories.transactions.save([Transaction(kind: .withdrawal, amount: 5)])
        await dependencies.loader.eraseAll()
        #expect(try await dependencies.repositories.transactions.fetchAll().count == 1)
    }
    #endif
}

@Suite("Category names follow the language")
struct CategoryNameTests {
    @Test func aBuiltInCategoryWithItsStartingNameIsShownInThePhonesLanguage() throws {
        let travel = TransactionCategory(id: "travel", name: "Resor")
        #expect(travel.hasDefaultName)
        #expect(travel.displayName == String(localized: "Resor"))
        // Every language's name, so search and import find it whatever language the file or phone uses.
        #expect(travel.allNames.isSuperset(of: ["Resor", "Travel"]))
        // Stored in English (an English owner) counts as unrenamed too.
        #expect(TransactionCategory(id: "travel", name: "Travel").displayName == String(localized: "Resor"))
    }

    @Test func aRenamedOrOwnCategoryKeepsItsName() {
        let renamed = TransactionCategory(id: "groceries", name: "Mat")
        #expect(!renamed.hasDefaultName)
        #expect(renamed.displayName == "Mat")
        #expect(renamed.allNames == ["Mat"])
        // An own category named like a built-in one isn't translated: only the built-in ids are.
        #expect(TransactionCategory(name: "Resor").displayName == "Resor")
    }

    @Test func anEnglishFileImportsIntoASwedishHousehold() throws {
        let categories = [TransactionCategory(id: "travel", name: "Resor"), TransactionCategory(id: "groceries", name: "Livsmedel")]
        let parsed = try CSVImport.parse(Data("Date;Type;Amount;Category\n2026-03-01;Expense;5;Travel\n2026-03-01;Expense;6;Groceries\n".utf8))
        let me = Member(userRecordName: "_a", displayName: "Alex")
        #expect(CSVImporter.analyze(parsed, me: me, members: [me], categories: categories).isEmpty)
        let plan = CSVImporter.plan(parsed, me: me, members: [me], categories: categories, existing: [], policy: HouseholdPolicy(role: .owner))
        #expect(plan.transactions.map(\.categoryID) == ["travel", "groceries"])
    }
}
