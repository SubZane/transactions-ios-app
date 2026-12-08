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

private func plan(_ text: String, me: Member = alex, members: [Member] = [alex, kim], existing: [Transaction] = [],
                  policy: HouseholdPolicy = owner) throws -> CSVImportPlan {
    CSVImporter.plan(try parse(text), me: me, members: members, categories: categories, existing: existing, policy: policy)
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
        let text = "Person,Amount,Date,Type,Description,Category\r\nAlex,\"1 254,00\",2026-03-02,Expense,\"ICA, Maxi\",groceries\r\n"
        let result = try plan(text)
        let transaction = try #require(result.transactions.first)
        #expect(transaction.amount == 1_254)
        #expect(transaction.note == "ICA, Maxi")
        #expect(transaction.memberID == alex.id)
        // "groceries" is no category name: the built-in one is "Livsmedel".
        #expect(transaction.categoryID == nil)
        #expect(result.unknownCategories == ["groceries"])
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
        let text = "Datum;Typ;Belopp;Person\n2026-03-01;Uttag;5;\n2026-03-01;Uttag;6;ALEX\n2026-03-01;Uttag;7;Robin\n2026-03-01;Uttag;8;Robin\n"
        let result = try plan(text)
        #expect(result.transactions.map(\.memberID) == [alex.id, alex.id])
        #expect(result.unknownPeople == ["Robin": 2])
    }

    @Test func someoneElsesRowsAreLeftOutButTheOwnerFillsInPlaceholders() throws {
        let text = "Datum;Typ;Belopp;Person\n2026-03-01;Uttag;5;Kim\n2026-03-01;Uttag;6;Sam\n"
        let asOwner = try plan(text, members: [alex, kim, placeholder])
        #expect(asOwner.notAllowed == 1)
        #expect(asOwner.transactions.map(\.memberID) == [placeholder.id])

        let asParticipant = try plan(text, members: [alex, kim, placeholder], policy: HouseholdPolicy(role: .participant))
        #expect(asParticipant.notAllowed == 2)
        #expect(asParticipant.transactions.isEmpty)
    }

    @Test func withdrawalsGetNoCategoryAndArchivedCategoriesStillMatch() throws {
        var archived = TransactionCategory(id: "old", name: "Hobby", isArchived: true)
        archived.sortOrder = 99
        let text = "Datum;Typ;Belopp;Kategori\n2026-03-01;Uttag;5;Livsmedel\n2026-03-01;Utgift;6;hobby\n"
        let result = CSVImporter.plan(try parse(text), me: alex, members: [alex], categories: categories + [archived], existing: [], policy: owner)
        #expect(result.transactions.map(\.categoryID) == [nil, "old"])
    }

    @Test func windows1252FromExcelReads() throws {
        let data = try #require("Datum;Typ;Belopp;Beskrivning\n2026-03-01;Utgift;5;Smörgås\n".data(using: .windowsCP1252))
        let parsed = try CSVImport.parse(data)
        #expect(parsed.rows.first?.note == "Smörgås")
    }
}
