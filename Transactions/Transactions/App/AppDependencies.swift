import Foundation
import Observation
import SwiftData

/// Composition root: builds the repositories (and, from phase 1, the stores) for one household.
///
/// Phase 0 has only the user's own household and no sync. Phase 3 wraps the repositories in sync decorators, and
/// phase 4 builds new dependencies when the user switches household (`AppSession`), as in Reseppi.
@Observable
final class AppDependencies {
    let errors: AppErrorCenter
    let role: HouseholdRole

    @ObservationIgnored let modelContainer: ModelContainer
    @ObservationIgnored let repositories: Repositories

    struct Repositories {
        let transactions: TransactionRepository
        let categories: CategoryRepository
        let members: MemberRepository
        let householdSettings: HouseholdSettingsRepository
    }

    private init(modelContainer: ModelContainer, role: HouseholdRole) {
        let context = modelContainer.mainContext
        self.modelContainer = modelContainer
        self.role = role
        errors = AppErrorCenter()
        repositories = Repositories(
            transactions: SwiftDataTransactionRepository(context: context),
            categories: SwiftDataCategoryRepository(context: context),
            members: SwiftDataMemberRepository(context: context),
            householdSettings: SwiftDataHouseholdSettingsRepository(context: context)
        )
    }

    /// The real app: the user's own household in SwiftData's default file.
    static func live() throws -> AppDependencies {
        AppDependencies(modelContainer: try SwiftDataStack.makeContainer(), role: .owner)
    }

    /// Previews and tests: an empty database in memory, never the user's data or iCloud.
    static func inMemory(role: HouseholdRole = .owner) -> AppDependencies {
        do {
            return AppDependencies(modelContainer: try SwiftDataStack.makeContainer(inMemory: true), role: role)
        } catch {
            fatalError("Kunde inte skapa databasen i minnet: \(error)")
        }
    }

    static let preview = inMemory()
}
