import CloudKit
import Foundation
import Testing
@testable import Transactions

// The fixes from docs/ANALYS.md, one suite per finding.

private let andreas = Member(userRecordName: "_a", displayName: "Andreas", colorIndex: 0)
private let kim = Member(userRecordName: "_k", displayName: "Kim", colorIndex: 1)
private let placeholder = Member(displayName: "Kim", colorIndex: 2)

private func expense(_ amount: Int, _ member: Member, day: Int) -> Transaction {
    Transaction(kind: .expense, amount: amount, day: Day(year: 2026, month: 11, day: day), memberID: member.id, categoryID: "groceries")
}

@Suite("B1: more than two people")
struct ComparedPairTests {
    @Test func theTwoMostRecentlyActiveAreCompared() throws {
        // An unclaimed placeholder with old history, and the partner's new member that logged something today.
        let balance = BalanceCalculator.balance(
            of: [expense(100, andreas, day: 20), expense(500, placeholder, day: 1), expense(50, kim, day: 25)],
            members: [andreas, kim, placeholder]
        )
        let pair = try #require(balance.pair)
        #expect(pair.first.member == andreas)
        #expect(pair.second.member == kim)
        #expect(balance.difference == 50)
        #expect(balance.members.count == 3)
    }

    @Test func membersWithoutTransactionsComeLast() throws {
        let balance = BalanceCalculator.balance(of: [expense(100, kim, day: 2)], members: [andreas, kim, placeholder])
        let pair = try #require(balance.pair)
        // Kim has a transaction; of the two without, the first in the members' order is kept.
        #expect([pair.first.member, pair.second.member] == [andreas, kim])
    }

    @Test func twoMembersAreAlwaysThePair() throws {
        let balance = BalanceCalculator.balance(of: [], members: [andreas, kim])
        #expect(balance.compared.map(\.member) == [andreas, kim])
    }
}

@MainActor
@Suite("B1: merging people")
struct MergeMembersTests {
    @Test func mergingMovesTransactionsAndRemovesTheSource() async throws {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap()
        let me = try #require(dependencies.memberStore.me)
        try await dependencies.repositories.members.save(kim)
        try await dependencies.repositories.members.save(placeholder)
        try await dependencies.repositories.transactions.save([expense(100, kim, day: 1), expense(200, placeholder, day: 2)])
        await dependencies.loader.reload()

        #expect(await dependencies.memberService.merge(kim, into: placeholder))

        let members = dependencies.memberStore.members
        #expect(members.count == 2)
        #expect(members.contains { $0.id == me.id })
        // The placeholder took over Kim's identity, so it's Kim's member now.
        let merged = try #require(members.first { $0.id == placeholder.id })
        #expect(merged.userRecordName == kim.userRecordName)
        #expect(dependencies.transactionStore.transactions.allSatisfy { $0.memberID == placeholder.id })
    }
}

@Suite("B9: the default name")
struct DefaultNameTests {
    @Test func everyTranslationOfTheDefaultCounts() {
        #expect(Member(displayName: "Jag").hasDefaultName)
        #expect(Member(displayName: "Me").hasDefaultName)
        #expect(Member(displayName: "  ").hasDefaultName)
        #expect(!Member(displayName: "Andreas").hasDefaultName)
    }
}

@Suite("B12: the largest amount")
struct MaximumAmountTests {
    private func errors(_ text: String) -> [TransactionValidationError] {
        TransactionDraft(kind: .withdrawal, amountText: text).validationErrors(categories: [:])
    }

    @Test func tooLargeAmountsGetTheirOwnMessage() {
        #expect(errors("10000000").isEmpty)
        #expect(errors("10000001") == [.amountTooLarge])
        #expect(errors("99999999999999999999999") == [.amountTooLarge])
        #expect(errors("12,5") == [.amountInvalid])
    }
}

@Suite("U9: searching amounts")
struct SearchAmountTests {
    @Test func spacedDigitsAreOneNumber() {
        let transactions = [expense(1_254, andreas, day: 1), expense(254, andreas, day: 2), expense(1_000, andreas, day: 3)]
        let query = TransactionQuery(searchText: "1 254")
        #expect(query.apply(to: transactions, categories: [:], members: [:]).map(\.amount) == [1_254])
    }
}

@Suite("U5: the day strip's length")
struct DayStripLengthTests {
    private let today = Day(year: 2026, month: 11, day: 27)

    @Test func reachesTheOldestTransactionWithinLimits() {
        #expect(DayStrip.numberOfDays(reaching: nil, today: today) == 56)
        #expect(DayStrip.numberOfDays(reaching: Day(year: 2026, month: 11, day: 20), today: today) == 56)
        #expect(DayStrip.numberOfDays(reaching: Day(year: 2026, month: 1, day: 1), today: today) == 331)
        #expect(DayStrip.numberOfDays(reaching: Day(year: 2020, month: 1, day: 1), today: today) == 730)
    }
}

@MainActor
@Suite("U1: undo a delete")
struct UndoDeleteTests {
    private func store() async throws -> (AppDependencies, Transaction) {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap()
        let transaction = Transaction(kind: .withdrawal, amount: 300, memberID: dependencies.memberStore.me?.id)
        await dependencies.transactionStore.save(transaction)
        return (dependencies, transaction)
    }

    @Test func undoPutsItBackAndNothingIsDeleted() async throws {
        let (dependencies, transaction) = try await store()
        let store = dependencies.transactionStore
        store.undoInterval = .seconds(60)

        store.scheduleDelete(transaction)
        #expect(store.transactions.isEmpty)
        #expect(store.pendingDeletion == transaction)

        store.undoDelete()
        #expect(store.transactions == [transaction])
        #expect(store.pendingDeletion == nil)
        #expect(try await dependencies.repositories.transactions.fetchAll() == [transaction])
    }

    @Test func committingDeletesFromTheDatabase() async throws {
        let (dependencies, transaction) = try await store()
        let store = dependencies.transactionStore
        store.undoInterval = .seconds(60)

        store.scheduleDelete(transaction)
        // A reload meanwhile (a change from iCloud) doesn't bring it back.
        await store.load()
        #expect(store.transactions.isEmpty)

        await store.commitPendingDeletion()
        #expect(try await dependencies.repositories.transactions.fetchAll().isEmpty)
        #expect(store.pendingDeletion == nil)
    }
}

@Suite("U6: error messages")
struct ErrorMessageTests {
    @Test func commonCloudKitErrorsGetPlainWords() {
        let offline = AppErrorCenter.explanation(for: CKErrorStub.make(.networkUnavailable))
        #expect(offline.contains("iCloud"))
        let full = AppErrorCenter.explanation(for: CKErrorStub.make(.quotaExceeded))
        #expect(full.contains("fullt"))
    }
}

private enum CKErrorStub {
    static func make(_ code: CKError.Code) -> CKError { CKError(code) }
}

@Suite("U8: one currency per household")
struct CurrencyFormattingTests {
    @Test func amountsUseTheGivenCurrencyWithoutDecimals() {
        let euros = Formatters.amount(1_254, currencyCode: "EUR")
        #expect(euros.contains("€"))
        #expect(euros.filter(\.isNumber) == "1254")
        #expect(Formatters.currencySymbol(for: "SEK") == "kr")
        #expect(Formatters.currencySymbol(for: "EUR") == "€")
    }

    @Test func anUncommonCurrencyStaysAmongTheChoices() {
        #expect(Currency.choices(including: "SEK") == Currency.common)
        #expect(Currency.choices(including: "JPY").first == "JPY")
    }
}

@MainActor
@Suite("U8: the household's currency")
struct HouseholdCurrencyTests {
    @Test func theOwnerChangesTheCurrencyAndAParticipantCannot() async throws {
        let owner = AppDependencies.inMemory()
        await owner.loader.bootstrap()
        #expect(await owner.settingsStore.setCurrency("NOK"))
        #expect(owner.settingsStore.currencyCode == "NOK")
        #expect(try await owner.repositories.householdSettings.fetch()?.currencyCode == "NOK")

        let participant = AppDependencies.inMemory(role: .participant, userRecordName: "_p")
        await participant.loader.bootstrap()
        #expect(!(await participant.settingsStore.setCurrency("EUR")))
        #expect(participant.settingsStore.currencyCode != "EUR")
        Formatters.currencyCode = "SEK"
    }
}

@MainActor
@Suite("U3: only your own transactions")
struct EditPermissionTests {
    @Test func othersTransactionsAreReadOnly() async throws {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap()
        let me = try #require(dependencies.memberStore.me)
        try await dependencies.repositories.members.save(kim)
        try await dependencies.repositories.members.save(placeholder)
        await dependencies.loader.reload()

        #expect(dependencies.transactionStore.canEdit(Transaction(kind: .expense, amount: 1, memberID: me.id)))
        #expect(!dependencies.transactionStore.canEdit(Transaction(kind: .expense, amount: 1, memberID: kim.id)))
        // The owner tidies up imported, unclaimed history; an unknown person's transaction is anyone's to fix.
        #expect(dependencies.transactionStore.canEdit(Transaction(kind: .expense, amount: 1, memberID: placeholder.id)))
        #expect(dependencies.transactionStore.canEdit(Transaction(kind: .expense, amount: 1, memberID: UUID())))
    }

    @Test func aParticipantCannotEditThePlaceholdersTransactions() async throws {
        let dependencies = AppDependencies.inMemory(role: .participant, userRecordName: "_p")
        await dependencies.loader.bootstrap()
        try await dependencies.repositories.members.save(placeholder)
        await dependencies.loader.reload()
        #expect(!dependencies.transactionStore.canEdit(Transaction(kind: .expense, amount: 1, memberID: placeholder.id)))
    }

    /// The store upholds the rule itself, not just the views (docs/ARKITEKTUR.md, 3.2).
    @Test func theStoreRefusesToChangeSomeoneElsesTransaction() async throws {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap()
        let me = try #require(dependencies.memberStore.me)
        try await dependencies.repositories.members.save(kim)
        let kims = Transaction(kind: .expense, amount: 100, memberID: kim.id)
        try await dependencies.repositories.transactions.save(kims)
        await dependencies.loader.reload()
        let store = dependencies.transactionStore

        var changed = kims
        changed.amount = 999
        #expect(!(await store.save(changed)))
        // Nor by making it the user's own.
        changed.memberID = me.id
        #expect(!(await store.save(changed)))
        #expect(!(await store.delete(id: kims.id)))
        store.scheduleDelete(kims)
        #expect(store.pendingDeletion == nil)
        #expect(try await dependencies.repositories.transactions.fetchAll() == [kims])
        #expect(dependencies.errors.messages.count == 4)

        // The user's own still works.
        let mine = Transaction(kind: .expense, amount: 50, memberID: me.id)
        #expect(await store.save(mine))
        #expect(await store.delete(id: mine.id))
    }

    @Test func onlyTheOwnerMergesButAParticipantCanClaim() async throws {
        let participant = AppDependencies.inMemory(role: .participant, userRecordName: "_p")
        await participant.loader.bootstrap()
        let me = try #require(participant.memberStore.me)
        try await participant.repositories.members.save(placeholder)
        await participant.loader.reload()

        #expect(!participant.memberService.canMergeMembers)
        #expect(!(await participant.memberService.merge(me, into: placeholder)))
        #expect(participant.memberStore.members.count == 2)
        #expect(await participant.memberService.claim(placeholder))
        #expect(participant.memberStore.members.count == 1)
    }
}

@MainActor
@Suite("P3: derived values are cached and follow changes")
struct DerivedCacheTests {
    @Test func feedBalanceAndSummaryFollowEveryChange() async throws {
        let dependencies = AppDependencies.inMemory()
        await dependencies.loader.bootstrap()
        let store = dependencies.transactionStore
        let me = try #require(dependencies.memberStore.me)
        let members = dependencies.memberStore.members
        func feed() -> Feed {
            store.feed(TransactionQuery(), memberID: nil, categories: [:], members: [:])
        }

        #expect(feed().visible.isEmpty)
        let first = Transaction(kind: .withdrawal, amount: 100, day: Day(year: 2026, month: 11, day: 2), memberID: me.id)
        await store.save(first)
        #expect(feed().visible == [first])
        #expect(feed().sections.first?.expenses == 0)
        #expect(store.summary(of: me.id).totals.withdrawals == 100)
        #expect(store.balance(members: members).members.first?.withdrawals == 100)

        let second = Transaction(kind: .expense, amount: 50, day: Day(year: 2026, month: 11, day: 3), memberID: me.id, categoryID: "groceries")
        await store.save(second)
        #expect(feed().visible == [second, first])
        #expect(feed().sections.first?.expenses == 50)
        #expect(store.summary(of: me.id).dayCounts[second.day] == 1)

        await store.delete(id: first.id)
        #expect(feed().visible == [second])
        #expect(store.balance(members: members).members.first?.withdrawals == 0)
        // Another query is its own result, from the same revision.
        let withdrawals = store.feed(TransactionQuery(filter: .withdrawals), memberID: nil, categories: [:], members: [:])
        #expect(withdrawals.visible.isEmpty)
    }
}
