import CloudKit
import Foundation
import OSLog
import SwiftData

/// A local change to send: the record is named by the domain id (a UUID, a category id or "settings"), in the
/// household zone of the engine that sends it. Names don't collide across types.
nonisolated enum CloudChange: Hashable, Sendable {
    case save(String)
    case delete(String)

    var recordName: String {
        switch self {
        case .save(let name), .delete(let name): name
        }
    }
}

/// Where the repositories report local changes to send to iCloud.
protocol CloudChangeQueue: AnyObject {
    func enqueue(_ changes: [CloudChange])
}

/// A SwiftData row that's synced with CloudKit.
nonisolated protocol CloudSyncedEntity: PersistentModel {
    var cloudRecordName: String { get }
    var cloudSystemFields: Data? { get set }
    var modifiedAt: Date { get set }
}

nonisolated extension TransactionEntity: CloudSyncedEntity { var cloudRecordName: String { id.uuidString } }
nonisolated extension CategoryEntity: CloudSyncedEntity { var cloudRecordName: String { id } }
nonisolated extension MemberEntity: CloudSyncedEntity { var cloudRecordName: String { id.uuidString } }
nonisolated extension HouseholdSettingsEntity: CloudSyncedEntity { var cloudRecordName: String { HouseholdSettings.recordName } }

/// Reads and writes the local rows for the sync engine (docs/PLAN.md, 3.2). Changes from iCloud are written here,
/// not through the repositories, so they aren't sent back. The caller reloads the stores afterwards.
///
/// Categories and household settings are the owner's (docs/PLAN.md, 3.5): a participant never sends them and
/// always takes the server's version; the owner rejects other people's changes to them and sends their own again.
///
/// An actor with its own `ModelContext`, so applying a big batch from iCloud (the web app's whole history) or
/// building records to send never blocks the interface (docs/ANALYS.md, P1). The main context sees its saves.
actor CloudLocalStore: ModelActor {
    nonisolated let modelExecutor: any ModelExecutor
    nonisolated let modelContainer: ModelContainer

    /// What applying records from iCloud led to.
    nonisolated struct Outcome: Equatable, Sendable {
        /// Kinds of data that changed locally, so the matching stores reload.
        var changed: Set<CloudRecordType> = []
        /// Records where the local version won (or the owner's rule applies) and must be sent again.
        var reupload: [CloudChange] = []

        mutating func formUnion(_ other: Outcome) {
            changed.formUnion(other.changed)
            reupload += other.reupload
        }
    }

    /// Record types only the owner writes.
    nonisolated static let ownerManagedTypes: Set<CloudRecordType> = [.category, .householdSettings]

    nonisolated let role: HouseholdRole
    /// How the owner can appear as a record's author: `CKCurrentUserDefaultName` in their own database, and their
    /// real user record name once it's known.
    private(set) var ownerRecordNames: Set<String>
    /// Who last saved a record. A parameter so tests can play another person; CloudKit sets it on the server.
    private let authorOf: @Sendable (CKRecord) -> String?
    private let log = Logger(subsystem: "com.lee-norman.transactions", category: "CloudSync")

    private var context: ModelContext { modelContext }

    init(
        modelContainer: ModelContainer, role: HouseholdRole, ownerRecordNames: Set<String> = [CKCurrentUserDefaultName],
        authorOf: @escaping @Sendable (CKRecord) -> String? = { RecordMapping.lastModifiedBy($0) }
    ) {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        modelExecutor = DefaultSerialModelExecutor(modelContext: context)
        self.modelContainer = modelContainer
        self.role = role
        self.ownerRecordNames = ownerRecordNames
        self.authorOf = authorOf
    }

    /// The owner's real user record name, once CloudKit has told it.
    func addOwnerRecordName(_ name: String) {
        ownerRecordNames.insert(name)
    }

    private nonisolated func sends(_ type: CloudRecordType) -> Bool {
        role == .owner || !Self.ownerManagedTypes.contains(type)
    }

    // MARK: Snapshots, for the repositories to see what a save changed

    /// `modifiedAt` per record name, for the rows that exist.
    func modifiedDates(of type: CloudRecordType, recordNames names: [String]) -> [String: Date] {
        let uuids = names.compactMap(UUID.init(uuidString:))
        let rows: [any CloudSyncedEntity] = switch type {
        case .transaction: fetch(FetchDescriptor<TransactionEntity>(predicate: #Predicate { uuids.contains($0.id) }))
        case .category: fetch(FetchDescriptor<CategoryEntity>(predicate: #Predicate { names.contains($0.id) }))
        case .member: fetch(FetchDescriptor<MemberEntity>(predicate: #Predicate { uuids.contains($0.id) }))
        case .householdSettings: fetch(FetchDescriptor<HouseholdSettingsEntity>())
        }
        return Dictionary(rows.map { ($0.cloudRecordName, $0.modifiedAt) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: Outgoing

    /// Every record this device may send, after a reset (first sync, new account, zone deleted in iCloud).
    func allChanges() -> [CloudChange] {
        allRows().filter { sends($0.type) }.map { .save($0.entity.cloudRecordName) }
    }

    /// The record to send for a pending save. `nil` when the row is gone, or it's the owner's and this is a
    /// participant: then there's nothing to send.
    func record(for recordID: CKRecord.ID) -> CKRecord? {
        guard let row = row(named: recordID.recordName, type: nil), sends(row.type) else { return nil }
        return makeRecord(for: row, zoneID: recordID.zoneID)
    }

    private func makeRecord(for row: Row, zoneID zone: CKRecordZone.ID) -> CKRecord {
        switch row {
        case .transaction(let entity):
            RecordMapping.record(for: entity.toDomain(), modifiedAt: entity.modifiedAt, zoneID: zone, systemFields: entity.cloudSystemFields)
        case .category(let entity):
            RecordMapping.record(for: entity.toDomain(), modifiedAt: entity.modifiedAt, zoneID: zone, systemFields: entity.cloudSystemFields)
        case .member(let entity):
            RecordMapping.record(for: entity.toDomain(), modifiedAt: entity.modifiedAt, zoneID: zone, systemFields: entity.cloudSystemFields)
        case .householdSettings(let entity):
            RecordMapping.record(for: entity.toDomain(), modifiedAt: entity.modifiedAt, zoneID: zone, systemFields: entity.cloudSystemFields)
        }
    }

    /// The records for many pending saves at once, with one fetch per kind of data instead of several per record
    /// (docs/ANALYS.md, P1). Missing rows and rows this device may not send are left out.
    func records(for recordIDs: [CKRecord.ID]) -> [CKRecord.ID: CKRecord] {
        let rows = RowCache(context: context, names: recordIDs.map(\.recordName))
        var result: [CKRecord.ID: CKRecord] = [:]
        for recordID in recordIDs {
            guard let row = rows.row(named: recordID.recordName), sends(row.type) else { continue }
            result[recordID] = makeRecord(for: row, zoneID: recordID.zoneID)
        }
        return result
    }

    /// Remembers the saved versions' system fields, so the next change is made on top of them.
    func didSave(_ records: [CKRecord]) {
        let rows = RowCache(context: context, names: records.map(\.recordID.recordName))
        for record in records {
            guard let type = CloudRecordType(rawValue: record.recordType),
                  let row = rows.row(named: record.recordID.recordName, type: type) else { continue }
            row.entity.cloudSystemFields = RecordMapping.encodeSystemFields(of: record)
        }
    }

    /// The record is gone from iCloud: the next save creates it again.
    func forgetSystemFields(for recordID: CKRecord.ID) {
        row(named: recordID.recordName, type: nil)?.entity.cloudSystemFields = nil
    }

    func forgetAllSystemFields() {
        for row in allRows() where row.entity.cloudSystemFields != nil {
            row.entity.cloudSystemFields = nil
        }
        save()
    }

    func save() {
        guard context.hasChanges else { return }
        do {
            try context.saveOrRollback()
        } catch {
            log.error("Saving synced changes failed: \(error, privacy: .public)")
        }
    }

    // MARK: Incoming

    /// Writes records from iCloud. For each record the latest change wins (`ConflictResolution`): when the local
    /// row is newer it's kept and sent again, on top of the server's version.
    func apply(_ records: [CKRecord]) -> Outcome {
        var outcome = Outcome()
        // One fetch per kind of data for the whole batch, not one per record (docs/ANALYS.md, P1).
        let rows = RowCache(context: context, names: records.map(\.recordID.recordName))
        for record in records {
            apply(record, rows: rows, into: &outcome)
        }
        save()
        return outcome
    }

    /// Removes rows deleted in iCloud. The owner's categories and settings are never deleted by the app, so on
    /// the owner's devices a deletion from elsewhere is undone: the row stays and is sent again.
    func applyDeletions(_ deletions: [(recordID: CKRecord.ID, recordType: String)]) -> Outcome {
        var outcome = Outcome()
        for (recordID, recordType) in deletions {
            guard let type = CloudRecordType(rawValue: recordType),
                  let row = row(named: recordID.recordName, type: type) else { continue }
            if role == .owner, Self.ownerManagedTypes.contains(type) {
                row.entity.cloudSystemFields = nil
                outcome.reupload.append(.save(recordID.recordName))
                continue
            }
            context.delete(row.entity)
            outcome.changed.insert(type)
        }
        save()
        return outcome
    }

    private func apply(_ record: CKRecord, rows: RowCache, into outcome: inout Outcome) {
        guard let type = CloudRecordType(rawValue: record.recordType) else { return }
        let name = record.recordID.recordName
        let existing = rows.row(named: name, type: type)

        if Self.ownerManagedTypes.contains(type), role == .owner,
           !ConflictResolution.acceptsCategoryChange(lastModifiedBy: authorOf(record), role: role, ownerRecordNames: ownerRecordNames) {
            // Someone else changed the owner's data: keep the local version and send it again on top of theirs,
            // or remove what they created.
            if let row = existing {
                row.entity.cloudSystemFields = RecordMapping.encodeSystemFields(of: record)
                outcome.reupload.append(.save(name))
            } else {
                outcome.reupload.append(.delete(name))
            }
            log.notice("Rejected a change to \(record.recordType, privacy: .public) \(name, privacy: .public) by someone other than the owner")
            return
        }
        // A participant always takes the owner's version of the owner's data.
        let serverAlwaysWins = role == .participant && Self.ownerManagedTypes.contains(type)

        switch type {
        case .transaction:
            guard let value = RecordMapping.transaction(from: record) else { return }
            let entity = rows.inserted(existing, as: TransactionEntity.self)
            merge(entity, record: record, type: type, serverAlwaysWins: false, outcome: &outcome,
                  make: { rows.insert(.transaction(TransactionEntity(transaction: value)), named: name) as! TransactionEntity },
                  overwrite: { $0.overwrite(with: value) })
        case .category:
            guard let value = RecordMapping.category(from: record) else { return }
            let entity = rows.inserted(existing, as: CategoryEntity.self)
            merge(entity, record: record, type: type, serverAlwaysWins: serverAlwaysWins, outcome: &outcome,
                  make: { rows.insert(.category(CategoryEntity(category: value)), named: name) as! CategoryEntity },
                  overwrite: { $0.overwrite(with: value) })
        case .member:
            guard let value = RecordMapping.member(from: record) else { return }
            let entity = rows.inserted(existing, as: MemberEntity.self)
            merge(entity, record: record, type: type, serverAlwaysWins: false, outcome: &outcome,
                  make: { rows.insert(.member(MemberEntity(member: value)), named: name) as! MemberEntity },
                  overwrite: { $0.overwrite(with: value) })
        case .householdSettings:
            guard let value = RecordMapping.householdSettings(from: record) else { return }
            let entity = rows.inserted(existing, as: HouseholdSettingsEntity.self)
            merge(entity, record: record, type: type, serverAlwaysWins: serverAlwaysWins, outcome: &outcome,
                  make: { rows.insert(.householdSettings(HouseholdSettingsEntity(settings: value)), named: name) as! HouseholdSettingsEntity },
                  overwrite: { $0.overwrite(with: value) })
        }
    }

    /// Inserts the server's version, or settles a conflict with the local row. When the local row is the newer
    /// one it stays, but takes the server's system fields so sending it again changes the server's version
    /// instead of conflicting once more.
    private func merge<Entity: CloudSyncedEntity>(
        _ existing: Entity?, record: CKRecord, type: CloudRecordType, serverAlwaysWins: Bool, outcome: inout Outcome,
        make: () -> Entity, overwrite: (Entity) -> Void
    ) {
        let serverModifiedAt = RecordMapping.modifiedAt(of: record)
        let fields = RecordMapping.encodeSystemFields(of: record)
        if let existing {
            if !serverAlwaysWins,
               ConflictResolution.winner(localModifiedAt: existing.modifiedAt, serverModifiedAt: serverModifiedAt) == .local {
                existing.cloudSystemFields = fields
                outcome.reupload.append(.save(record.recordID.recordName))
                return
            }
            overwrite(existing)
            existing.modifiedAt = serverModifiedAt
            existing.cloudSystemFields = fields
        } else {
            let entity = make()
            entity.modifiedAt = serverModifiedAt
            entity.cloudSystemFields = fields
        }
        outcome.changed.insert(type)
    }

    // MARK: Rows

    private nonisolated enum Row {
        case transaction(TransactionEntity)
        case category(CategoryEntity)
        case member(MemberEntity)
        case householdSettings(HouseholdSettingsEntity)

        var entity: any CloudSyncedEntity {
            switch self {
            case .transaction(let entity): entity
            case .category(let entity): entity
            case .member(let entity): entity
            case .householdSettings(let entity): entity
            }
        }

        var type: CloudRecordType {
            switch self {
            case .transaction: .transaction
            case .category: .category
            case .member: .member
            case .householdSettings: .householdSettings
            }
        }
    }

    /// The rows for a batch of record names, fetched once per kind of data. Rows inserted while applying the batch
    /// are added, so a record that appears twice in a batch updates the row instead of inserting a duplicate.
    private nonisolated final class RowCache {
        private var transactions: [String: TransactionEntity]
        private var members: [String: MemberEntity]
        private var categories: [String: CategoryEntity]
        private var settings: HouseholdSettingsEntity?
        private let context: ModelContext

        init(context: ModelContext, names: [String]) {
            self.context = context
            func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) -> [T] { (try? context.fetch(descriptor)) ?? [] }
            let uuids = names.compactMap(UUID.init(uuidString:))
            transactions = Dictionary(
                fetch(FetchDescriptor<TransactionEntity>(predicate: #Predicate { uuids.contains($0.id) })).map { ($0.id.uuidString, $0) },
                uniquingKeysWith: { first, _ in first })
            members = Dictionary(
                fetch(FetchDescriptor<MemberEntity>(predicate: #Predicate { uuids.contains($0.id) })).map { ($0.id.uuidString, $0) },
                uniquingKeysWith: { first, _ in first })
            categories = Dictionary(
                fetch(FetchDescriptor<CategoryEntity>(predicate: #Predicate { names.contains($0.id) })).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first })
            settings = names.contains(HouseholdSettings.recordName) ? fetch(FetchDescriptor<HouseholdSettingsEntity>()).first : nil
        }

        func row(named name: String, type: CloudRecordType? = nil) -> Row? {
            func wants(_ candidate: CloudRecordType) -> Bool { type == nil || type == candidate }
            if wants(.householdSettings), name == HouseholdSettings.recordName, let settings { return .householdSettings(settings) }
            if wants(.transaction), let entity = transactions[name] { return .transaction(entity) }
            if wants(.member), let entity = members[name] { return .member(entity) }
            if wants(.category), let entity = categories[name] { return .category(entity) }
            return nil
        }

        func inserted<Entity: CloudSyncedEntity>(_ row: Row?, as type: Entity.Type) -> Entity? {
            row?.entity as? Entity
        }

        /// Inserts a new row into the database and the cache.
        func insert(_ row: Row, named name: String) -> any CloudSyncedEntity {
            switch row {
            case .transaction(let entity): context.insert(entity); transactions[name] = entity
            case .member(let entity): context.insert(entity); members[name] = entity
            case .category(let entity): context.insert(entity); categories[name] = entity
            case .householdSettings(let entity): context.insert(entity); settings = entity
            }
            return row.entity
        }
    }

    /// The row a record name belongs to. Without a type every kind is tried.
    private func row(named name: String, type: CloudRecordType?) -> Row? {
        func wants(_ candidate: CloudRecordType) -> Bool { type == nil || type == candidate }

        if wants(.householdSettings), name == HouseholdSettings.recordName,
           let entity = first(FetchDescriptor<HouseholdSettingsEntity>()) {
            return .householdSettings(entity)
        }
        if let uuid = UUID(uuidString: name) {
            if wants(.transaction), let entity = first(FetchDescriptor<TransactionEntity>(predicate: #Predicate { $0.id == uuid })) {
                return .transaction(entity)
            }
            if wants(.member), let entity = first(FetchDescriptor<MemberEntity>(predicate: #Predicate { $0.id == uuid })) {
                return .member(entity)
            }
        }
        if wants(.category), let entity = first(FetchDescriptor<CategoryEntity>(predicate: #Predicate { $0.id == name })) {
            return .category(entity)
        }
        return nil
    }

    private func allRows() -> [Row] {
        fetch(FetchDescriptor<TransactionEntity>()).map(Row.transaction)
            + fetch(FetchDescriptor<CategoryEntity>()).map(Row.category)
            + fetch(FetchDescriptor<MemberEntity>()).map(Row.member)
            + fetch(FetchDescriptor<HouseholdSettingsEntity>()).map(Row.householdSettings)
    }

    private func first<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) -> T? {
        var descriptor = descriptor
        descriptor.fetchLimit = 1
        return fetch(descriptor).first
    }

    private func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) -> [T] {
        do {
            return try context.fetch(descriptor)
        } catch {
            log.error("Fetching \(String(describing: T.self), privacy: .public) failed: \(error, privacy: .public)")
            return []
        }
    }
}
