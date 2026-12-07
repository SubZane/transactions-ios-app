import CloudKit
import Foundation
import Testing
@testable import Transactions

private let zone = CKRecordZone.ID(zoneName: CloudZone.householdName, ownerName: "_owner")
private let modified = Date(timeIntervalSince1970: 1_800_000_000)
private let created = Date(timeIntervalSince1970: 1_790_000_000)

@Suite("RecordMapping")
struct RecordMappingTests {
    // MARK: Round trips

    @Test func transactionRoundTrip() throws {
        let transaction = Transaction(
            kind: .expense, amount: 1_254, note: "ICA Maxi", day: Day(year: 2025, month: 11, day: 19),
            memberID: UUID(), categoryID: "groceries", createdAt: created, legacyID: 42
        )
        let record = RecordMapping.record(for: transaction, modifiedAt: modified, zoneID: zone, systemFields: nil)
        #expect(record.recordType == "Transaction")
        #expect(record.recordID.recordName == transaction.id.uuidString)
        #expect(record.recordID.zoneID == zone)
        #expect(record[CloudField.day] as? String == "2025-11-19")
        #expect(RecordMapping.modifiedAt(of: record) == modified)
        #expect(RecordMapping.transaction(from: record) == transaction)
    }

    @Test func withdrawalWithoutCategoryOrMember() throws {
        let transaction = Transaction(kind: .withdrawal, amount: 2_000, createdAt: created)
        let record = RecordMapping.record(for: transaction, modifiedAt: modified, zoneID: zone, systemFields: nil)
        #expect(record[CloudField.categoryID] == nil)
        #expect(record[CloudField.memberID] == nil)
        #expect(RecordMapping.transaction(from: record) == transaction)
    }

    @Test func categoryRoundTrip() throws {
        let category = TransactionCategory(
            id: "other", name: "Övrigt", colorName: "neutral", symbolName: "ellipsis.circle",
            requiresNote: true, isArchived: true, sortOrder: 8, legacyID: 4
        )
        let record = RecordMapping.record(for: category, modifiedAt: modified, zoneID: zone, systemFields: nil)
        #expect(record.recordType == "Category")
        #expect(record.recordID.recordName == "other")
        #expect(RecordMapping.category(from: record) == category)
    }

    @Test func memberRoundTrip() throws {
        let member = Member(userRecordName: "_abc123", displayName: "Andreas", colorIndex: 1, legacyUserID: 1)
        let record = RecordMapping.record(for: member, modifiedAt: modified, zoneID: zone, systemFields: nil)
        #expect(record.recordType == "Member")
        #expect(RecordMapping.member(from: record) == member)
    }

    @Test func householdSettingsRoundTrip() throws {
        let settings = HouseholdSettings(name: "Hemma", currencyCode: "SEK")
        let record = RecordMapping.record(for: settings, modifiedAt: modified, zoneID: zone, systemFields: nil)
        #expect(record.recordType == "HouseholdSettings")
        #expect(record.recordID.recordName == "settings")
        #expect(RecordMapping.householdSettings(from: record) == settings)
    }

    // MARK: Tolerant decoding

    @Test func transactionWithMissingFieldsGetsDefaults() throws {
        let id = UUID()
        let record = CKRecord(recordType: "Transaction", recordID: CKRecord.ID(recordName: id.uuidString, zoneID: zone))
        record[CloudField.kind] = "withdrawal"
        record[CloudField.createdAt] = created
        record[CloudField.day] = "not a day"
        record[CloudField.amount] = "lots"
        record[CloudField.categoryID] = ""
        record["fieldFromTheFuture"] = "ignored"

        let transaction = try #require(RecordMapping.transaction(from: record))
        #expect(transaction.id == id)
        #expect(transaction.kind == .withdrawal)
        #expect(transaction.amount == 0)
        #expect(transaction.note == "")
        #expect(transaction.day == Day(created))
        #expect(transaction.categoryID == nil)
        #expect(transaction.memberID == nil)
        #expect(RecordMapping.modifiedAt(of: record) == .distantPast)
    }

    @Test func negativeAmountsAreClampedToZero() throws {
        let record = CKRecord(recordType: "Transaction", recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: zone))
        record[CloudField.kind] = "expense"
        record[CloudField.amount] = -500
        #expect(RecordMapping.transaction(from: record)?.amount == 0)
    }

    @Test func unknownTransactionKindIsSkipped() {
        let record = CKRecord(recordType: "Transaction", recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: zone))
        record[CloudField.kind] = "transfer"
        record[CloudField.amount] = 100
        #expect(RecordMapping.transaction(from: record) == nil)
        record[CloudField.kind] = nil
        #expect(RecordMapping.transaction(from: record) == nil)
    }

    @Test func categoryWithMissingFieldsGetsDefaults() throws {
        let record = CKRecord(recordType: "Category", recordID: CKRecord.ID(recordName: "custom", zoneID: zone))
        record[CloudField.name] = "Husdjur"
        let category = try #require(RecordMapping.category(from: record))
        #expect(category == TransactionCategory(id: "custom", name: "Husdjur"))
    }

    @Test func memberAndSettingsWithMissingFields() throws {
        let memberID = UUID()
        let memberRecord = CKRecord(recordType: "Member", recordID: CKRecord.ID(recordName: memberID.uuidString, zoneID: zone))
        memberRecord[CloudField.colorIndex] = -3
        #expect(RecordMapping.member(from: memberRecord) == Member(id: memberID, displayName: "", colorIndex: 0))

        let settingsRecord = CKRecord(recordType: "HouseholdSettings", recordID: CKRecord.ID(recordName: "settings", zoneID: zone))
        #expect(RecordMapping.householdSettings(from: settingsRecord) == HouseholdSettings())
    }

    @Test func wrongTypeOrRecordNameIsSkipped() {
        let category = CKRecord(recordType: "Category", recordID: CKRecord.ID(recordName: "groceries", zoneID: zone))
        #expect(RecordMapping.transaction(from: category) == nil)
        #expect(RecordMapping.member(from: category) == nil)

        let badName = CKRecord(recordType: "Transaction", recordID: CKRecord.ID(recordName: "not-a-uuid", zoneID: zone))
        badName[CloudField.kind] = "expense"
        #expect(RecordMapping.transaction(from: badName) == nil)

        let otherSettings = CKRecord(recordType: "HouseholdSettings", recordID: CKRecord.ID(recordName: "other", zoneID: zone))
        #expect(RecordMapping.householdSettings(from: otherSettings) == nil)
    }

    // MARK: System fields

    @Test func systemFieldsAreReused() throws {
        let transaction = Transaction(kind: .expense, amount: 100, categoryID: "car", createdAt: created)
        let first = RecordMapping.record(for: transaction, modifiedAt: modified, zoneID: zone, systemFields: nil)
        let systemFields = RecordMapping.encodeSystemFields(of: first)

        let base = RecordMapping.baseRecord(type: .transaction, recordName: transaction.id.uuidString, zoneID: zone, systemFields: systemFields)
        #expect(base.recordID == first.recordID)
        #expect(base.recordType == first.recordType)
        // Only system fields are kept: the values are written again from the domain model.
        #expect(base[CloudField.amount] == nil)
    }

    @Test func systemFieldsOfAnotherRecordAreIgnored() throws {
        let other = CKRecord(recordType: "Transaction", recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: zone))
        let systemFields = RecordMapping.encodeSystemFields(of: other)
        let name = UUID().uuidString

        let base = RecordMapping.baseRecord(type: .transaction, recordName: name, zoneID: zone, systemFields: systemFields)
        #expect(base.recordID.recordName == name)

        let sameIDOtherType = RecordMapping.baseRecord(type: .member, recordName: other.recordID.recordName, zoneID: zone, systemFields: systemFields)
        #expect(sameIDOtherType.recordType == "Member")

        let garbage = RecordMapping.baseRecord(type: .transaction, recordName: name, zoneID: zone, systemFields: Data("garbage".utf8))
        #expect(garbage.recordID.recordName == name)
    }

    @Test func savedRecordsKnowNoAuthorYet() {
        let record = CKRecord(recordType: "Category", recordID: CKRecord.ID(recordName: "car", zoneID: zone))
        #expect(RecordMapping.lastModifiedBy(record) == nil)
    }
}

@Suite("ConflictResolution")
struct ConflictResolutionTests {
    let earlier = Date(timeIntervalSince1970: 1_800_000_000)
    let later = Date(timeIntervalSince1970: 1_800_000_060)

    @Test func latestChangeWinsAndTiesGoToTheServer() {
        #expect(ConflictResolution.winner(localModifiedAt: later, serverModifiedAt: earlier) == .local)
        #expect(ConflictResolution.winner(localModifiedAt: earlier, serverModifiedAt: later) == .server)
        #expect(ConflictResolution.winner(localModifiedAt: later, serverModifiedAt: later) == .server)
        // A freshly seeded row (distantPast) never beats what's already in iCloud.
        #expect(ConflictResolution.winner(localModifiedAt: .distantPast, serverModifiedAt: .distantPast) == .server)
    }

    @Test func ownerWinsForCategories() {
        let owner: Set<String> = [CKCurrentUserDefaultName, "_ownerRecord"]
        let ownersDevice = HouseholdPolicy(role: .owner)
        // On the owner's device: their own changes are accepted, a participant's are not.
        #expect(ownersDevice.acceptsChange(to: .categories, by: CKCurrentUserDefaultName, ownerNames: owner))
        #expect(ownersDevice.acceptsChange(to: .categories, by: "_ownerRecord", ownerNames: owner))
        #expect(!ownersDevice.acceptsChange(to: .categories, by: "_partnerRecord", ownerNames: owner))
        #expect(ownersDevice.acceptsChange(to: .categories, by: nil, ownerNames: owner))
        // Transactions and people are everyone's.
        #expect(ownersDevice.acceptsChange(to: .transactions, by: "_partnerRecord", ownerNames: owner))
        // On a participant's device everything is accepted: it's the owner's data.
        #expect(HouseholdPolicy(role: .participant).acceptsChange(to: .categories, by: "_partnerRecord", ownerNames: owner))
    }

    @Test func everyRecordTypeHasItsKindOfData() {
        #expect(Set(CloudRecordType.allCases.map(\.data)) == Set(HouseholdData.allCases))
    }
}
