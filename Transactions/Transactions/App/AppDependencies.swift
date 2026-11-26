import Foundation
import Observation
import SwiftData
import SwiftUI

/// Composition root: builds the repositories and stores for one household.
///
/// Phase 1 has only the user's own household and no sync. Phase 3 wraps the repositories in sync decorators, and
/// phase 4 builds new dependencies when the user switches household (`AppSession`), as in Reseppi.
@Observable
final class AppDependencies {
    let errors: AppErrorCenter
    let role: HouseholdRole
    let transactionStore: TransactionStore
    let categoryStore: CategoryStore
    let memberStore: MemberStore
    private(set) var isLoaded = false

    @ObservationIgnored let modelContainer: ModelContainer
    @ObservationIgnored let repositories: Repositories
    @ObservationIgnored private let userRecordName: String
    /// The first load, shared by everyone who waits for it.
    @ObservationIgnored private var bootstrapTask: Task<Void, Never>?

    struct Repositories {
        let transactions: TransactionRepository
        let categories: CategoryRepository
        let members: MemberRepository
        let householdSettings: HouseholdSettingsRepository
    }

    private init(modelContainer: ModelContainer, role: HouseholdRole, userRecordName: String = HouseholdSeeder.ownerUserRecordName) {
        let context = modelContainer.mainContext
        let errors = AppErrorCenter()
        self.modelContainer = modelContainer
        self.role = role
        self.userRecordName = userRecordName
        self.errors = errors
        let repositories = Repositories(
            transactions: SwiftDataTransactionRepository(context: context),
            categories: SwiftDataCategoryRepository(context: context),
            members: SwiftDataMemberRepository(context: context),
            householdSettings: SwiftDataHouseholdSettingsRepository(context: context)
        )
        self.repositories = repositories
        transactionStore = TransactionStore(repository: repositories.transactions, errors: errors)
        categoryStore = CategoryStore(repository: repositories.categories, role: role, errors: errors)
        memberStore = MemberStore(repository: repositories.members, userRecordName: userRecordName, errors: errors)
    }

    /// The real app: the user's own household in SwiftData's default file.
    static func live() throws -> AppDependencies {
        AppDependencies(modelContainer: try SwiftDataStack.makeContainer(), role: .owner)
    }

    /// Tests: an empty database in memory, never the user's data or iCloud.
    static func inMemory(role: HouseholdRole = .owner, userRecordName: String = HouseholdSeeder.ownerUserRecordName) -> AppDependencies {
        do {
            return AppDependencies(modelContainer: try SwiftDataStack.makeContainer(inMemory: true), role: role, userRecordName: userRecordName)
        } catch {
            fatalError("Kunde inte skapa databasen i minnet: \(error)")
        }
    }

    /// Previews: in memory, with example data once loaded.
    static let preview: AppDependencies = {
        let dependencies = inMemory()
        Task { await dependencies.bootstrap(withExamples: true) }
        return dependencies
    }()

    /// Seeds what the household needs and loads every store. Runs once; later callers wait for the first run.
    func bootstrap(withExamples: Bool = false) async {
        if let bootstrapTask { return await bootstrapTask.value }
        let task = Task {
            do {
                try await HouseholdSeeder(repositories: repositories, role: role, userRecordName: userRecordName).seed()
                #if DEBUG
                if withExamples { try await ExampleData.add(to: repositories, userRecordName: userRecordName) }
                #endif
            } catch {
                errors.report(error, while: String(localized: "Kunde inte förbereda hushållet"))
            }
            await reload()
            isLoaded = true
        }
        bootstrapTask = task
        await task.value
    }

    func reload() async {
        await categoryStore.load()
        await memberStore.load()
        await transactionStore.load()
    }
}

extension View {
    /// Puts the dependencies and every store in the environment.
    func appEnvironment(_ dependencies: AppDependencies) -> some View {
        environment(dependencies)
            .environment(dependencies.errors)
            .environment(dependencies.transactionStore)
            .environment(dependencies.categoryStore)
            .environment(dependencies.memberStore)
    }
}
