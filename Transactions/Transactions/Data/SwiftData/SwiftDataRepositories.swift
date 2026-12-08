import Foundation
import SwiftData

final class SwiftDataTransactionRepository: TransactionRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchAll() async throws -> [Transaction] {
        let descriptor = FetchDescriptor<TransactionEntity>(
            sortBy: [SortDescriptor(\.day, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)]
        )
        return try context.fetch(descriptor).map { $0.toDomain() }
    }

    func save(_ transactions: [Transaction]) async throws {
        guard !transactions.isEmpty else { return }
        let ids = transactions.map(\.id)
        let existing = try context.fetch(FetchDescriptor<TransactionEntity>(predicate: #Predicate { ids.contains($0.id) }))
        let byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        for transaction in transactions {
            if let entity = byID[transaction.id] {
                entity.update(from: transaction)
            } else {
                context.insert(TransactionEntity(transaction: transaction))
            }
        }
        try context.saveOrRollback()
    }

    func delete(ids: [UUID]) async throws {
        guard !ids.isEmpty else { return }
        try context.delete(model: TransactionEntity.self, where: #Predicate { ids.contains($0.id) })
        try context.saveOrRollback()
    }
}

final class SwiftDataCategoryRepository: CategoryRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchAll() async throws -> [TransactionCategory] {
        let descriptor = FetchDescriptor<CategoryEntity>(sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.name)])
        return try context.fetch(descriptor).map { $0.toDomain() }
    }

    func save(_ categories: [TransactionCategory]) async throws {
        guard !categories.isEmpty else { return }
        let ids = categories.map(\.id)
        let existing = try context.fetch(FetchDescriptor<CategoryEntity>(predicate: #Predicate { ids.contains($0.id) }))
        let byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        for category in categories {
            if let entity = byID[category.id] {
                entity.update(from: category)
            } else {
                context.insert(CategoryEntity(category: category))
            }
        }
        try context.saveOrRollback()
    }

    func delete(ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        try context.delete(model: CategoryEntity.self, where: #Predicate { ids.contains($0.id) })
        try context.saveOrRollback()
    }
}

final class SwiftDataMemberRepository: MemberRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchAll() async throws -> [Member] {
        let descriptor = FetchDescriptor<MemberEntity>(sortBy: [SortDescriptor(\.colorIndex), SortDescriptor(\.displayName)])
        return try context.fetch(descriptor).map { $0.toDomain() }
    }

    func save(_ member: Member) async throws {
        let id = member.id
        if let entity = try context.fetch(FetchDescriptor<MemberEntity>(predicate: #Predicate { $0.id == id })).first {
            entity.update(from: member)
        } else {
            context.insert(MemberEntity(member: member))
        }
        try context.saveOrRollback()
    }

    func delete(id: UUID) async throws {
        try context.delete(model: MemberEntity.self, where: #Predicate { $0.id == id })
        try context.saveOrRollback()
    }
}

final class SwiftDataHouseholdSettingsRepository: HouseholdSettingsRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetch() async throws -> HouseholdSettings? {
        try context.fetch(FetchDescriptor<HouseholdSettingsEntity>()).first?.toDomain()
    }

    func save(_ settings: HouseholdSettings) async throws {
        if let entity = try context.fetch(FetchDescriptor<HouseholdSettingsEntity>()).first {
            entity.update(from: settings)
        } else {
            context.insert(HouseholdSettingsEntity(settings: settings))
        }
        try context.saveOrRollback()
    }
}
