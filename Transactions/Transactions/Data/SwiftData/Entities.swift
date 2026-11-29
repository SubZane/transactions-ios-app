import Foundation
import SwiftData

// SwiftData entities are an implementation detail of the local store. Stores and views only see the domain models.
//
// Every synced entity has, from schema V1 (the same contract as Reseppi):
// - `cloudSystemFields`: the CloudKit record's encoded system fields from the last sync, `nil` before the first.
// - `modifiedAt`: when the row was last edited locally. Settles sync conflicts. `update(from:)` only moves it when
//   something actually changed, so saving an unchanged value doesn't count as an edit. A new row starts at
//   `distantPast`: creating isn't editing, so an existing iCloud version with the same id (a built-in category,
//   the household settings) wins over a freshly created default.
// - `overwrite(with:)`: writes a version that came from iCloud. Not a local edit, so `modifiedAt` isn't moved;
//   the sync code sets it and `cloudSystemFields` itself.
//
// Links between entities are ids, not relationships, as in CloudKit (docs/PLAN.md, chapter 4).
//
// `nonisolated`: the sync engine reads and writes them off the main thread, in its own context (`CloudLocalStore`).

@Model
nonisolated final class TransactionEntity {
    @Attribute(.unique) var id: UUID
    var kindRaw: String = TransactionKind.expense.rawValue
    var amount: Int = 0
    var note: String = ""
    /// `yyyy-MM-dd`, sorts as text.
    var day: String = ""
    var memberID: UUID?
    var categoryID: String?
    var createdAt = Date.now
    var legacyID: Int?
    var cloudSystemFields: Data?
    var modifiedAt = Date.distantPast

    init(transaction: Transaction) {
        id = transaction.id
        apply(transaction)
    }

    func update(from transaction: Transaction) {
        guard toDomain() != transaction else { return }
        apply(transaction)
        modifiedAt = .now
    }

    func overwrite(with transaction: Transaction) {
        apply(transaction)
    }

    private func apply(_ transaction: Transaction) {
        kindRaw = transaction.kind.rawValue
        amount = transaction.amount
        note = transaction.note
        day = transaction.day.string
        memberID = transaction.memberID
        categoryID = transaction.categoryID
        createdAt = transaction.createdAt
        legacyID = transaction.legacyID
    }

    func toDomain() -> Transaction {
        Transaction(
            id: id,
            kind: TransactionKind(rawValue: kindRaw) ?? .expense,
            amount: amount,
            note: note,
            // A row is only written with a valid day; the fallback keeps a damaged one visible instead of lost.
            day: Day(string: day) ?? Day(createdAt),
            memberID: memberID,
            categoryID: categoryID,
            createdAt: createdAt,
            legacyID: legacyID
        )
    }
}

@Model
nonisolated final class CategoryEntity {
    @Attribute(.unique) var id: String
    var name: String = ""
    var kindRaw: String = TransactionKind.expense.rawValue
    var colorName: String = "neutral"
    var symbolName: String = "tag"
    var requiresNote: Bool = false
    var isArchived: Bool = false
    var sortOrder: Int = 0
    var legacyID: Int?
    var cloudSystemFields: Data?
    var modifiedAt = Date.distantPast

    init(category: TransactionCategory) {
        id = category.id
        apply(category)
    }

    func update(from category: TransactionCategory) {
        guard toDomain() != category else { return }
        apply(category)
        modifiedAt = .now
    }

    func overwrite(with category: TransactionCategory) {
        apply(category)
    }

    private func apply(_ category: TransactionCategory) {
        name = category.name
        kindRaw = category.kind.rawValue
        colorName = category.colorName
        symbolName = category.symbolName
        requiresNote = category.requiresNote
        isArchived = category.isArchived
        sortOrder = category.sortOrder
        legacyID = category.legacyID
    }

    func toDomain() -> TransactionCategory {
        TransactionCategory(
            id: id, name: name, kind: TransactionKind(rawValue: kindRaw) ?? .expense, colorName: colorName,
            symbolName: symbolName, requiresNote: requiresNote, isArchived: isArchived, sortOrder: sortOrder,
            legacyID: legacyID
        )
    }
}

@Model
nonisolated final class MemberEntity {
    @Attribute(.unique) var id: UUID
    var userRecordName: String = ""
    var displayName: String = ""
    var colorIndex: Int = 0
    var legacyUserID: Int?
    var cloudSystemFields: Data?
    var modifiedAt = Date.distantPast

    init(member: Member) {
        id = member.id
        apply(member)
    }

    func update(from member: Member) {
        guard toDomain() != member else { return }
        apply(member)
        modifiedAt = .now
    }

    func overwrite(with member: Member) {
        apply(member)
    }

    private func apply(_ member: Member) {
        userRecordName = member.userRecordName
        displayName = member.displayName
        colorIndex = member.colorIndex
        legacyUserID = member.legacyUserID
    }

    func toDomain() -> Member {
        Member(id: id, userRecordName: userRecordName, displayName: displayName, colorIndex: colorIndex, legacyUserID: legacyUserID)
    }
}

/// One row per database file (each household has its own file).
@Model
nonisolated final class HouseholdSettingsEntity {
    @Attribute(.unique) var id: String = HouseholdSettings.recordName
    var name: String = ""
    var currencyCode: String = "SEK"
    var cloudSystemFields: Data?
    var modifiedAt = Date.distantPast

    init(settings: HouseholdSettings) {
        apply(settings)
    }

    func update(from settings: HouseholdSettings) {
        guard toDomain() != settings else { return }
        apply(settings)
        modifiedAt = .now
    }

    func overwrite(with settings: HouseholdSettings) {
        apply(settings)
    }

    private func apply(_ settings: HouseholdSettings) {
        name = settings.name
        currencyCode = settings.currencyCode
    }

    func toDomain() -> HouseholdSettings {
        HouseholdSettings(name: name, currencyCode: currencyCode)
    }
}
