import CloudKit
import Foundation
import SwiftData
import Testing
@testable import Transactions

/// The user writes through the main context, sync through `CloudLocalStore`'s own context, both against the same
/// database file (docs/ARKITEKTUR.md, 3.4). On disk, not in memory, since that's where the app runs.
@MainActor
@Suite("Two contexts")
struct TwoContextTests {
    private let directory: URL
    private let container: ModelContainer
    private let repository: SwiftDataTransactionRepository
    private let local: CloudLocalStore

    private let zone = CloudZone.ownHousehold

    init() throws {
        directory = URL.temporaryDirectory.appending(path: "TwoContextTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        container = try SwiftDataStack.makeContainer(url: directory.appending(path: "Household.store"))
        repository = SwiftDataTransactionRepository(context: container.mainContext)
        local = CloudLocalStore(modelContainer: container, role: .owner)
    }

    private func serverRecord(_ transaction: Transaction, modifiedAt: Date) -> CKRecord {
        RecordMapping.record(for: transaction, modifiedAt: modifiedAt, zoneID: zone, systemFields: nil)
    }

    private func stored(_ id: UUID) async throws -> Transaction {
        try #require(try await repository.fetchAll().first { $0.id == id })
    }

    /// The main context already holds the row when sync writes a newer version: the next read shows it.
    @Test func mainContextSeesWhatSyncWrote() async throws {
        var transaction = Transaction(kind: .expense, amount: 100)
        try await repository.save(transaction)
        #expect(try await stored(transaction.id).amount == 100)  // the row is now registered in the main context

        transaction.amount = 250
        let outcome = await local.apply([serverRecord(transaction, modifiedAt: .now.addingTimeInterval(60))])

        #expect(outcome.changed == [.transaction])
        #expect(try await stored(transaction.id).amount == 250)
    }

    /// A deletion from iCloud is gone from the main context's next read too.
    @Test func mainContextSeesWhatSyncDeleted() async throws {
        let transaction = Transaction(kind: .withdrawal, amount: 500)
        try await repository.save(transaction)
        _ = try await stored(transaction.id)

        _ = await local.applyDeletions([(CKRecord.ID(recordName: transaction.id.uuidString, zoneID: zone), "Transaction")])

        #expect(try await repository.fetchAll().isEmpty)
    }

    /// Sync writes a row the main context holds, then the user saves their edit of it: the save works (no merge
    /// conflict), the user's edit is what's stored, and it's newer than the server's, so it's sent.
    @Test func userEditAfterSyncWriteWins() async throws {
        var transaction = Transaction(kind: .expense, amount: 100)
        try await repository.save(transaction)
        _ = try await stored(transaction.id)

        var server = transaction
        server.amount = 300
        let serverModifiedAt = Date.now
        _ = await local.apply([serverRecord(server, modifiedAt: serverModifiedAt)])
        #expect(try await stored(transaction.id).amount == 300)

        transaction.amount = 175
        try await repository.save(transaction)

        #expect(try await stored(transaction.id).amount == 175)
        let dates = await local.modifiedDates(of: .transaction, recordNames: [transaction.id.uuidString])
        let modifiedAt = try #require(dates[transaction.id.uuidString])
        #expect(modifiedAt > serverModifiedAt)
    }

    /// The user and sync write the same row at the same time, many times over. Nothing throws, and each time the
    /// stored row is one whole version, never a mix: the amount matches the one `modifiedAt` belongs to.
    @Test func simultaneousWritesLeaveOneWholeVersion() async throws {
        let serverModifiedAt = Date.now.addingTimeInterval(3600)  // newer than any local edit in this test
        for round in 0..<50 {
            let original = Transaction(kind: .expense, amount: 100, note: "start")
            try await repository.save(original)
            _ = try await stored(original.id)

            var mine = original
            mine.amount = 200
            mine.note = "mine \(round)"
            var theirs = original
            theirs.amount = 300
            theirs.note = "theirs \(round)"
            let record = serverRecord(theirs, modifiedAt: serverModifiedAt)

            async let synced = local.apply([record])
            try await repository.save(mine)
            _ = await synced

            let result = try await stored(original.id)
            let modifiedAt = try #require(await local.modifiedDates(of: .transaction, recordNames: [original.id.uuidString])[original.id.uuidString])
            #expect(result == mine || result == theirs, "Round \(round): a mix of both versions: \(result)")
            if result == theirs { #expect(modifiedAt == serverModifiedAt, "Round \(round)") }
            if result == mine { #expect(modifiedAt != serverModifiedAt, "Round \(round)") }
        }
    }
}
