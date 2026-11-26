import CloudKit
import Foundation
import OSLog

// Domain models ↔ CloudKit records (docs/PLAN.md, chapter 4). Same contract as Reseppi's RecordMapping.
//
// Decoding is tolerant: a missing or unreadable field gets its default, and unknown fields are ignored. An older
// app version in the household must be able to read records written by a newer one. Only a record that can't be
// identified (wrong type, bad record name) or whose meaning is unknown (a transaction kind this version doesn't
// know) is skipped: guessing would put wrong numbers in the balance.
//
// Links are ids stored as strings (`memberID`, `categoryID`), not `CKRecord.Reference`.

/// CloudKit record types. The raw values are the schema in CloudKit and must never change.
nonisolated enum CloudRecordType: String, CaseIterable, Sendable {
    case transaction = "Transaction"
    case category = "Category"
    case member = "Member"
    case householdSettings = "HouseholdSettings"
}

/// Record zones.
nonisolated enum CloudZone {
    /// The household's data, in the owner's private database. Shared with `CKShare(recordZoneID:)`.
    static let householdName = "Household"

    /// The user's own household. In a joined household the zone has the owner's name (from the share).
    static var ownHousehold: CKRecordZone.ID { CKRecordZone.ID(zoneName: householdName) }
}

/// Field names. Changing one means old records lose the field, so add new ones instead.
nonisolated enum CloudField {
    static let modifiedAt = "modifiedAt"
    static let createdAt = "createdAt"
    static let legacyID = "legacyID"

    static let kind = "kind"
    static let amount = "amount"
    static let note = "note"
    static let day = "day"
    static let memberID = "memberID"
    static let categoryID = "categoryID"

    static let name = "name"
    static let color = "color"
    static let symbol = "symbol"
    static let requiresNote = "requiresNote"
    static let isArchived = "isArchived"
    static let sortOrder = "sortOrder"

    static let userRecordName = "userRecordName"
    static let displayName = "displayName"
    static let colorIndex = "colorIndex"

    static let currencyCode = "currencyCode"
}

nonisolated enum RecordMapping {
    private static let log = Logger(subsystem: "com.lee-norman.transactions", category: "RecordMapping")

    // MARK: System fields

    /// The record's system fields (id, change tag …), to store with the local row after a sync.
    static func encodeSystemFields(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    /// A record to write changes into: the last synced version's system fields when there are any, so CloudKit
    /// knows which version is being changed, otherwise a new record. System fields for another record (different
    /// id, zone or type) are ignored.
    static func baseRecord(type: CloudRecordType, recordName: String, zoneID: CKRecordZone.ID, systemFields: Data?) -> CKRecord {
        let recordID = CKRecord.ID(recordName: recordName, zoneID: zoneID)
        if let systemFields, let record = decodeSystemFields(systemFields),
           record.recordID == recordID, record.recordType == type.rawValue {
            return record
        }
        return CKRecord(recordType: type.rawValue, recordID: recordID)
    }

    private static func decodeSystemFields(_ data: Data) -> CKRecord? {
        do {
            let coder = try NSKeyedUnarchiver(forReadingFrom: data)
            coder.requiresSecureCoding = true
            defer { coder.finishDecoding() }
            return CKRecord(coder: coder)
        } catch {
            log.error("Unreadable system fields: \(error, privacy: .public)")
            return nil
        }
    }

    /// When the record was last changed by whoever wrote it. `distantPast` when missing.
    static func modifiedAt(of record: CKRecord) -> Date {
        record[CloudField.modifiedAt] as? Date ?? .distantPast
    }

    /// Who last saved the record, as CloudKit reports it. `nil` for a record that hasn't been saved to the server.
    static func lastModifiedBy(_ record: CKRecord) -> String? {
        record.lastModifiedUserRecordID?.recordName
    }

    // MARK: Transaction

    static func record(for transaction: Transaction, modifiedAt: Date, zoneID: CKRecordZone.ID, systemFields: Data?) -> CKRecord {
        let record = baseRecord(type: .transaction, recordName: transaction.id.uuidString, zoneID: zoneID, systemFields: systemFields)
        record[CloudField.kind] = transaction.kind.rawValue
        record[CloudField.amount] = transaction.amount
        record[CloudField.note] = transaction.note
        record[CloudField.day] = transaction.day.string
        record[CloudField.memberID] = transaction.memberID?.uuidString
        record[CloudField.categoryID] = transaction.categoryID
        record[CloudField.createdAt] = transaction.createdAt
        record[CloudField.legacyID] = transaction.legacyID
        record[CloudField.modifiedAt] = modifiedAt
        return record
    }

    static func transaction(from record: CKRecord) -> Transaction? {
        guard record.recordType == CloudRecordType.transaction.rawValue,
              let id = UUID(uuidString: record.recordID.recordName) else { return skip(record) }
        guard let kind = (record[CloudField.kind] as? String).flatMap(TransactionKind.init(rawValue:)) else {
            log.error("Skipped transaction \(id, privacy: .public): unknown kind")
            return nil
        }
        let createdAt = record[CloudField.createdAt] as? Date ?? .distantPast
        return Transaction(
            id: id,
            kind: kind,
            amount: max(0, record[CloudField.amount] as? Int ?? 0),
            note: record[CloudField.note] as? String ?? "",
            day: (record[CloudField.day] as? String).flatMap(Day.init(string:)) ?? Day(createdAt),
            memberID: (record[CloudField.memberID] as? String).flatMap(UUID.init(uuidString:)),
            categoryID: nonEmpty(record[CloudField.categoryID] as? String),
            createdAt: createdAt,
            legacyID: record[CloudField.legacyID] as? Int
        )
    }

    // MARK: Category

    static func record(for category: TransactionCategory, modifiedAt: Date, zoneID: CKRecordZone.ID, systemFields: Data?) -> CKRecord {
        let record = baseRecord(type: .category, recordName: category.id, zoneID: zoneID, systemFields: systemFields)
        record[CloudField.name] = category.name
        record[CloudField.kind] = category.kind.rawValue
        record[CloudField.color] = category.colorName
        record[CloudField.symbol] = category.symbolName
        record[CloudField.requiresNote] = category.requiresNote
        record[CloudField.isArchived] = category.isArchived
        record[CloudField.sortOrder] = category.sortOrder
        record[CloudField.legacyID] = category.legacyID
        record[CloudField.modifiedAt] = modifiedAt
        return record
    }

    static func category(from record: CKRecord) -> TransactionCategory? {
        let id = record.recordID.recordName
        guard record.recordType == CloudRecordType.category.rawValue, !id.isEmpty else { return skip(record) }
        return TransactionCategory(
            id: id,
            name: record[CloudField.name] as? String ?? "",
            kind: (record[CloudField.kind] as? String).flatMap(TransactionKind.init(rawValue:)) ?? .expense,
            colorName: nonEmpty(record[CloudField.color] as? String) ?? "neutral",
            symbolName: nonEmpty(record[CloudField.symbol] as? String) ?? "tag",
            requiresNote: record[CloudField.requiresNote] as? Bool ?? false,
            isArchived: record[CloudField.isArchived] as? Bool ?? false,
            sortOrder: record[CloudField.sortOrder] as? Int ?? 0,
            legacyID: record[CloudField.legacyID] as? Int
        )
    }

    // MARK: Member

    static func record(for member: Member, modifiedAt: Date, zoneID: CKRecordZone.ID, systemFields: Data?) -> CKRecord {
        let record = baseRecord(type: .member, recordName: member.id.uuidString, zoneID: zoneID, systemFields: systemFields)
        record[CloudField.userRecordName] = member.userRecordName
        record[CloudField.displayName] = member.displayName
        record[CloudField.colorIndex] = member.colorIndex
        record[CloudField.legacyID] = member.legacyUserID
        record[CloudField.modifiedAt] = modifiedAt
        return record
    }

    static func member(from record: CKRecord) -> Member? {
        guard record.recordType == CloudRecordType.member.rawValue,
              let id = UUID(uuidString: record.recordID.recordName) else { return skip(record) }
        return Member(
            id: id,
            userRecordName: record[CloudField.userRecordName] as? String ?? "",
            displayName: record[CloudField.displayName] as? String ?? "",
            colorIndex: max(0, record[CloudField.colorIndex] as? Int ?? 0),
            legacyUserID: record[CloudField.legacyID] as? Int
        )
    }

    // MARK: Household settings

    static func record(for settings: HouseholdSettings, modifiedAt: Date, zoneID: CKRecordZone.ID, systemFields: Data?) -> CKRecord {
        let record = baseRecord(type: .householdSettings, recordName: HouseholdSettings.recordName, zoneID: zoneID, systemFields: systemFields)
        record[CloudField.name] = settings.name
        record[CloudField.currencyCode] = settings.currencyCode
        record[CloudField.modifiedAt] = modifiedAt
        return record
    }

    static func householdSettings(from record: CKRecord) -> HouseholdSettings? {
        guard record.recordType == CloudRecordType.householdSettings.rawValue,
              record.recordID.recordName == HouseholdSettings.recordName else { return skip(record) }
        let defaults = HouseholdSettings()
        return HouseholdSettings(
            name: nonEmpty(record[CloudField.name] as? String) ?? defaults.name,
            currencyCode: nonEmpty(record[CloudField.currencyCode] as? String) ?? defaults.currencyCode
        )
    }

    // MARK: Helpers

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }

    private static func skip<T>(_ record: CKRecord) -> T? {
        log.error("Skipped record \(record.recordID.recordName, privacy: .public) of type \(record.recordType, privacy: .public)")
        return nil
    }
}

/// How sync conflicts are settled (docs/PLAN.md, chapter 4 and 3.5).
nonisolated enum ConflictResolution {
    enum Winner: Equatable, Sendable {
        /// Write the server's version locally.
        case server
        /// Send the local version again, on top of the server record's system fields.
        case local
    }

    /// The latest change wins. A tie goes to the server, so two devices can't keep overwriting each other.
    static func winner(localModifiedAt: Date, serverModifiedAt: Date) -> Winner {
        localModifiedAt > serverModifiedAt ? .local : .server
    }

    /// The owner wins for categories: only the owner manages them, but a zone-wide share lets participants write
    /// any record, so the rule is upheld here as well as in the app (an older version, a bug).
    ///
    /// On the owner's devices a category change saved by someone else is rejected, and the local version is sent
    /// again. Participants always take what comes, since it's the owner's.
    ///
    /// - Parameters:
    ///   - lastModifiedBy: `RecordMapping.lastModifiedBy(_:)` of the incoming record. `nil` (unknown) is accepted.
    ///   - ownerRecordNames: how the owner can appear: `CKCurrentUserDefaultName` in their own database, and their
    ///     real user record name.
    static func acceptsCategoryChange(lastModifiedBy: String?, role: HouseholdRole, ownerRecordNames: Set<String>) -> Bool {
        guard role == .owner, let lastModifiedBy else { return true }
        return ownerRecordNames.contains(lastModifiedBy)
    }
}
