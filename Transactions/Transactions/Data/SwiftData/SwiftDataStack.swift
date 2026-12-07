import Foundation
import SwiftData

// Versioned from the start, so later changes are lightweight migrations (new attributes with default values,
// new entities). A new version freezes the previous entities as nested types, as in Reseppi.

nonisolated enum TransactionsSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [TransactionEntity.self, CategoryEntity.self, MemberEntity.self, HouseholdSettingsEntity.self]
    }
}

nonisolated enum TransactionsMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [TransactionsSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

enum SwiftDataStack {
    static let schema = Schema(versionedSchema: TransactionsSchemaV1.self)

    /// - Parameter url: the database file of a joined household (phase 4). `nil` is the user's own household, in
    ///   SwiftData's default file.
    static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        // The app has the iCloud entitlement, which would make SwiftData sync to CloudKit by itself. Sync is done
        // by `CKSyncEngine` instead, since SwiftData can't share a zone (docs/PLAN.md, 3.1).
        let configuration: ModelConfiguration
        if let url, !inMemory {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, migrationPlan: TransactionsMigrationPlan.self, configurations: configuration)
    }
}

nonisolated extension ModelContext {
    /// Saves, or throws away the pending changes if saving fails. Otherwise they'd be written later by an
    /// unrelated save, after the store has already reported the failure.
    func saveOrRollback() throws {
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }
}
