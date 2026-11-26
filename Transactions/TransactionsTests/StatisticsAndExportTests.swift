import Foundation
import Testing
@testable import Transactions

private let alex = Member(userRecordName: "_a", displayName: "Alex", colorIndex: 0)
private let kim = Member(userRecordName: "_k", displayName: "Kim", colorIndex: 1)
private let today = Day(year: 2026, month: 3, day: 15)

private func expense(_ amount: Int, _ member: Member, _ category: String?, _ day: Day) -> Transaction {
    Transaction(kind: .expense, amount: amount, day: day, memberID: member.id, categoryID: category)
}

@Suite("Statistics")
struct StatisticsTests {
    let transactions = [
        expense(100, alex, "groceries", Day(year: 2026, month: 3, day: 1)),
        expense(50, kim, "groceries", Day(year: 2026, month: 3, day: 2)),
        expense(300, kim, "car", Day(year: 2026, month: 1, day: 9)),
        Transaction(kind: .withdrawal, amount: 1_000, day: Day(year: 2026, month: 2, day: 1), memberID: alex.id),
        expense(999, alex, "travel", Day(year: 2025, month: 6, day: 1)),
    ]

    @Test func monthsEndWithThisMonthAcrossTheYear() {
        let months = Statistics.months(in: .sixMonths, transactions: transactions, today: today)
        #expect(months.map(\.id) == ["2025-10", "2025-11", "2025-12", "2026-01", "2026-02", "2026-03"])
        #expect(Statistics.months(in: .twelveMonths, transactions: [], today: today).count == 12)
        #expect(Statistics.months(in: .all, transactions: transactions, today: today).first?.id == "2025-06")
        #expect(Statistics.months(in: .all, transactions: [], today: today).map(\.id) == ["2026-03"])
    }

    @Test func monthlyExpensesHaveEveryMemberInEveryMonth() {
        let months = Statistics.months(in: .sixMonths, transactions: transactions, today: today)
        let amounts = Statistics.monthlyExpenses(transactions, members: [alex, kim], months: months)
        #expect(amounts.count == 12)
        func amount(_ month: String, _ member: Member) -> Int? {
            amounts.first { $0.month.id == month && $0.memberID == member.id }?.amount
        }
        #expect(amount("2026-03", alex) == 100)
        #expect(amount("2026-03", kim) == 50)
        #expect(amount("2026-01", kim) == 300)
        // Withdrawals aren't expenses, and months outside the period are left out.
        #expect(amount("2026-02", alex) == 0)
        #expect(!amounts.contains { $0.month.id == "2025-06" })
    }

    @Test func categoriesLargestFirst() {
        let months = Statistics.months(in: .sixMonths, transactions: transactions, today: today)
        let amounts = Statistics.expensesByCategory(transactions, months: months)
        #expect(amounts.map(\.categoryID) == ["car", "groceries"])
        #expect(amounts.map(\.amount) == [300, 150])
    }

    @Test func totalsInPeriod() {
        let months = Statistics.months(in: .sixMonths, transactions: transactions, today: today)
        #expect(Statistics.totals(transactions, months: months) == Totals(expenses: 450, withdrawals: 1_000))
    }
}

@Suite("CSV export")
struct CSVExportTests {
    let categories = Dictionary(uniqueKeysWithValues: BuiltInCategories.all.map { ($0.id, $0) })
    let members = [alex.id: alex, kim.id: kim]

    @Test func headerRowsAndOrder() {
        let csv = CSVExport.csv([
            expense(254, kim, "groceries", Day(year: 2026, month: 3, day: 2)),
            Transaction(kind: .withdrawal, amount: 500, note: "Bankomat", day: Day(year: 2026, month: 3, day: 1), memberID: alex.id),
        ], categories: categories, members: members)
        let lines = csv.components(separatedBy: "\r\n")
        #expect(lines[0] == "Datum;Typ;Belopp;Kategori;Beskrivning;Person")
        #expect(lines[1] == "2026-03-01;Uttag;500;;Bankomat;Alex")
        #expect(lines[2] == "2026-03-02;Utgift;254;Livsmedel;;Kim")
        #expect(lines.last == "")
    }

    @Test func fieldsAreQuotedAndFormulasDefused() {
        #expect(CSVExport.field("ICA") == "ICA")
        #expect(CSVExport.field("Mat; dryck") == "\"Mat; dryck\"")
        #expect(CSVExport.field("Sa \"hej\"") == "\"Sa \"\"hej\"\"\"")
        #expect(CSVExport.field("rad\nny") == "\"rad\nny\"")
        #expect(CSVExport.field("=SUM(A1)") == "'=SUM(A1)")
        #expect(CSVExport.field("-5") == "'-5")
    }

    @Test func dataStartsWithAByteOrderMark() {
        let data = CSVExport.data([], categories: categories, members: members)
        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        #expect(String(decoding: data.dropFirst(3), as: UTF8.self).hasPrefix("Datum;"))
    }
}
