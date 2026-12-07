import Foundation
import Testing
@testable import Transactions

private let andreas = Member(userRecordName: "_a", displayName: "Andreas", colorIndex: 0)
private let kim = Member(userRecordName: "_k", displayName: "Kim", colorIndex: 1)

private func expense(_ amount: Int, _ member: Member, category: String = "groceries", note: String = "", day: Day = Day(year: 2025, month: 11, day: 19)) -> Transaction {
    Transaction(kind: .expense, amount: amount, note: note, day: day, memberID: member.id, categoryID: category)
}

private func withdrawal(_ amount: Int, _ member: Member, day: Day = Day(year: 2025, month: 11, day: 19)) -> Transaction {
    Transaction(kind: .withdrawal, amount: amount, day: day, memberID: member.id)
}

/// Ported from the web app's `TransactionsPage.getUserStats` and `BalanceBar`.
@Suite("BalanceCalculator")
struct BalanceCalculatorTests {
    @Test func netIsExpensesMinusWithdrawals() {
        let totals = BalanceCalculator.totals(of: [expense(1_000, andreas), expense(250, andreas), withdrawal(400, andreas)])
        #expect(totals == Totals(expenses: 1_250, withdrawals: 400))
        #expect(totals.net == 850)
    }

    @Test func differenceAndLeader() throws {
        let balance = BalanceCalculator.balance(
            of: [expense(1_000, andreas), withdrawal(200, andreas), expense(300, kim)],
            members: [andreas, kim]
        )
        let pair = try #require(balance.pair)
        #expect(pair.first.net == 800)
        #expect(pair.second.net == 300)
        #expect(balance.difference == 500)
        #expect(balance.leader?.member == andreas)
    }

    @Test func evenHasNoLeader() {
        let balance = BalanceCalculator.balance(of: [expense(500, andreas), expense(500, kim)], members: [andreas, kim])
        #expect(balance.difference == 0)
        #expect(balance.leader == nil)
    }

    @Test func tiltLeansTowardsTheLeader() {
        // Both positive: Andreas 3 000, Kim 1 000 → halfway towards Andreas.
        let positive = BalanceCalculator.balance(of: [expense(3_000, andreas), expense(1_000, kim)], members: [andreas, kim])
        #expect(positive.tilt == -0.5)
        // A negative net no longer looks even (the old bar said 50/50): Kim is fully ahead.
        let negative = BalanceCalculator.balance(of: [withdrawal(1_000, andreas), expense(1_000, kim)], members: [andreas, kim])
        #expect(negative.tilt == 1)
        // Nor points the wrong way (the old bar gave Kim 90 %): Andreas is ahead.
        let wrongWay = BalanceCalculator.balance(of: [expense(100, andreas), withdrawal(900, kim)], members: [andreas, kim])
        #expect(wrongWay.tilt == -1)
        #expect(wrongWay.leader?.member == andreas)
    }

    @Test func percentagesAreEachOnesShareAndAddUpTo100() {
        let positive = BalanceCalculator.balance(of: [expense(3_000, andreas), expense(1_000, kim)], members: [andreas, kim])
        #expect(positive.percentages == (75, 25))
        let rounded = BalanceCalculator.balance(of: [expense(2, andreas), expense(1, kim)], members: [andreas, kim])
        #expect(rounded.percentages == (67, 33))
        let negative = BalanceCalculator.balance(of: [withdrawal(1_000, andreas), expense(1_000, kim)], members: [andreas, kim])
        #expect(negative.percentages == (0, 100))
        let even = BalanceCalculator.balance(of: [], members: [andreas, kim])
        #expect(even.percentages == (50, 50))
    }

    @Test func noTransactionsIsEven() {
        let balance = BalanceCalculator.balance(of: [], members: [andreas, kim])
        #expect(balance.tilt == 0)
        #expect(balance.members.map(\.net) == [0, 0])
    }

    @Test func noPairWithOneMember() {
        let balance = BalanceCalculator.balance(of: [expense(100, andreas)], members: [andreas])
        #expect(balance.pair == nil)
        #expect(balance.difference == 0)
        #expect(balance.members.first?.net == 100)
    }

    @Test func transactionsOfUnknownMembersAreNotCounted() {
        let stranger = Member(displayName: "Okänd")
        let balance = BalanceCalculator.balance(of: [expense(100, stranger), expense(50, andreas)], members: [andreas, kim])
        #expect(balance.members.map(\.net) == [50, 0])
    }
}

@Suite("TransactionDraft")
struct TransactionDraftTests {
    let categories: [String: TransactionCategory] = Dictionary(uniqueKeysWithValues: BuiltInCategories.all.map { ($0.id, $0) })

    @Test func validExpense() throws {
        let draft = TransactionDraft(kind: .expense, amountText: "254", categoryID: "groceries")
        #expect(draft.validationErrors(categories: categories).isEmpty)
        let transaction = try #require(draft.transaction(editing: nil, memberID: andreas.id))
        #expect(transaction.amount == 254)
        #expect(transaction.memberID == andreas.id)
        #expect(transaction.categoryID == "groceries")
    }

    @Test func amountRules() {
        func errors(_ text: String) -> [TransactionValidationError] {
            TransactionDraft(kind: .withdrawal, amountText: text).validationErrors(categories: categories)
        }
        #expect(errors("") == [.amountMissing])
        #expect(errors("  ") == [.amountMissing])
        #expect(errors("0") == [.amountTooSmall])
        #expect(errors("12,50") == [.amountInvalid])
        #expect(errors("abc") == [.amountInvalid])
        #expect(errors("1") == [])
        #expect(errors("12 345") == [])
    }

    @Test func expenseNeedsACategory() {
        let draft = TransactionDraft(kind: .expense, amountText: "100")
        #expect(draft.validationErrors(categories: categories) == [.categoryMissing])
        #expect(TransactionDraft(kind: .expense, amountText: "100", categoryID: "deleted").validationErrors(categories: categories) == [.categoryMissing])
    }

    @Test func otherNeedsANote() {
        var draft = TransactionDraft(kind: .expense, amountText: "100", categoryID: "other", note: "   ")
        #expect(draft.validationErrors(categories: categories) == [.noteRequired(categoryName: "Övrigt")])
        draft.note = "Present"
        #expect(draft.validationErrors(categories: categories).isEmpty)
    }

    @Test func withdrawalDropsItsCategory() throws {
        let draft = TransactionDraft(kind: .withdrawal, amountText: "500", categoryID: "groceries", note: " Bankomat ")
        #expect(draft.validationErrors(categories: categories).isEmpty)
        let transaction = try #require(draft.transaction(editing: nil, memberID: kim.id))
        #expect(transaction.categoryID == nil)
        #expect(transaction.note == "Bankomat")
    }

    @Test func editingKeepsIdentityAndMember() throws {
        let original = expense(100, kim, note: "ICA")
        var draft = TransactionDraft(original)
        draft.amountText = "150"
        let edited = try #require(draft.transaction(editing: original, memberID: andreas.id))
        #expect(edited.id == original.id)
        #expect(edited.memberID == kim.id)
        #expect(edited.createdAt == original.createdAt)
        #expect(edited.amount == 150)
    }
}

@Suite("TransactionQuery")
struct TransactionQueryTests {
    let categories: [String: TransactionCategory] = Dictionary(uniqueKeysWithValues: BuiltInCategories.all.map { ($0.id, $0) })
    let members = [andreas.id: andreas, kim.id: kim]
    let transactions = [
        expense(254, andreas, note: "ICA Maxi"),
        expense(310, kim, category: "other", note: "Present"),
        withdrawal(2_000, kim),
    ]

    private func amounts(_ query: TransactionQuery) -> [Int] {
        query.apply(to: transactions, categories: categories, members: members).map(\.amount)
    }

    @Test func filterByKind() {
        #expect(amounts(TransactionQuery(filter: .all)) == [254, 310, 2_000])
        #expect(amounts(TransactionQuery(filter: .expenses)) == [254, 310])
        #expect(amounts(TransactionQuery(filter: .withdrawals)) == [2_000])
    }

    @Test func searchMatchesNoteCategoryAndMember() {
        #expect(amounts(TransactionQuery(searchText: "ica")) == [254])
        #expect(amounts(TransactionQuery(searchText: "ovrigt")) == [310])
        #expect(amounts(TransactionQuery(searchText: "kim")) == [310, 2_000])
        #expect(amounts(TransactionQuery(searchText: "kim present")) == [310])
        #expect(amounts(TransactionQuery(filter: .withdrawals, searchText: "kim")) == [2_000])
        #expect(amounts(TransactionQuery(searchText: "  ")) == [254, 310, 2_000])
    }

    @Test func monthsNewestFirst() {
        let list = [
            expense(1, andreas, day: Day(year: 2025, month: 11, day: 19)),
            expense(2, andreas, day: Day(year: 2025, month: 11, day: 2)),
            expense(3, andreas, day: Day(year: 2025, month: 10, day: 31)),
            expense(4, andreas, day: Day(year: 2024, month: 12, day: 24)),
        ]
        let sections = Month.sections(of: list)
        #expect(sections.map(\.month.id) == ["2025-11", "2025-10", "2024-12"])
        #expect(sections.first?.transactions.map(\.amount) == [1, 2])
    }
}

@Suite("Formatters")
struct FormattersTests {
    @Test func kronorWithoutDecimals() {
        let text = Formatters.amount(12_345, currencyCode: "SEK")
        #expect(text.filter(\.isNumber) == "12345")
        #expect(text.hasSuffix("kr"))
        #expect(!text.contains(","))
    }

    @Test func dayShowsYearOnlyWhenNotThisYear() {
        let swedish = Locale(identifier: "sv_SE")
        let today = Day(year: 2025, month: 11, day: 26)
        #expect(!Formatters.day(Day(year: 2025, month: 11, day: 12), today: today, locale: swedish).contains("2025"))
        #expect(Formatters.day(Day(year: 2024, month: 11, day: 12), today: today, locale: swedish).contains("2024"))
    }

    @Test func monthIsCapitalized() {
        #expect(Formatters.month(Month(year: 2025, month: 11), locale: Locale(identifier: "sv_SE")) == "November 2025")
    }
}

@Suite("TransactionQuery: day")
struct TransactionQueryDayTests {
    @Test func dayFilterKeepsOnlyThatDay() {
        let nineteenth = Day(year: 2025, month: 11, day: 19)
        let twentieth = Day(year: 2025, month: 11, day: 20)
        let transactions = [
            Transaction(kind: .expense, amount: 1, day: nineteenth),
            Transaction(kind: .withdrawal, amount: 2, day: twentieth),
            Transaction(kind: .expense, amount: 3, day: twentieth),
        ]
        var query = TransactionQuery(day: twentieth)
        #expect(query.isActive)
        #expect(query.apply(to: transactions, categories: [:], members: [:]).map(\.amount) == [2, 3])
        query.filter = .expenses
        #expect(query.apply(to: transactions, categories: [:], members: [:]).map(\.amount) == [3])
        query = TransactionQuery()
        #expect(!query.isActive)
        #expect(query.apply(to: transactions, categories: [:], members: [:]).count == 3)
    }
}

@Suite("Swipe to delete")
struct SwipeSettleTests {
    let width = SwipeSettle.actionWidth

    @Test func dragsLeftOnlyWithResistancePastTheButton() {
        #expect(SwipeSettle.offset(translation: 30, wasOpen: false) == 0)
        #expect(SwipeSettle.offset(translation: -40, wasOpen: false) == -40)
        #expect(SwipeSettle.offset(translation: -width, wasOpen: false) == -width)
        // Past the button the row follows at 30 %.
        #expect(SwipeSettle.offset(translation: -width - 100, wasOpen: false) == -width - 30)
        // An open row starts from the button's width and can be dragged back closed.
        #expect(SwipeSettle.offset(translation: 50, wasOpen: true) == -width + 50)
        #expect(SwipeSettle.offset(translation: 200, wasOpen: true) == 0)
    }

    @Test func settlesOpenPastHalfTheButtonOrWhenFlung() {
        #expect(!SwipeSettle.isOpen(offset: -20, predictedEnd: -30))
        #expect(SwipeSettle.isOpen(offset: -width / 2 - 1, predictedEnd: -width / 2 - 1))
        #expect(SwipeSettle.isOpen(offset: -20, predictedEnd: -width))
        #expect(!SwipeSettle.isOpen(offset: -width + 60, predictedEnd: 0))
    }
}

