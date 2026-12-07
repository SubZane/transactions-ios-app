import CloudKit
import Foundation
import SwiftData
import SwiftUI

/// Composition root: builds the repositories, stores and services for one household, and nothing more
/// (docs/ARKITEKTUR.md, 3.1).
///
/// The real app syncs with iCloud: the SwiftData repositories are wrapped in decorators that queue each change for
/// the sync engine (docs/PLAN.md, 3.2). Previews and tests have no engine. `AppSession` builds new dependencies
/// when the user switches household. Views get the stores and services from the environment (`appEnvironment`),
/// never this object.
final class AppDependencies {
    let errors: AppErrorCenter
    let role: HouseholdRole
    /// Who may do what (`HouseholdPolicy`).
    let policy: HouseholdPolicy
    /// The joined household, or `nil` for the user's own.
    let membership: HouseholdMembership?

    let transactionStore: TransactionStore
    let categoryStore: CategoryStore
    let memberStore: MemberStore
    let settingsStore: HouseholdSettingsStore

    let loader: HouseholdLoader
    let memberService: MemberService
    let webAppImport: WebAppImportService
    /// Disabled in previews and tests.
    let syncStatus: SyncStatus

    let modelContainer: ModelContainer
    let repositories: Repositories
    /// Called when a joined household is gone (the owner stopped sharing or removed the user). Set by `AppSession`.
    var onHouseholdRemoved: (() -> Void)?

    /// `nil` in previews and tests.
    private let cloudSyncEngine: CloudSyncEngine?
    private let remoteChanges: RemoteChangeRouter

    struct Repositories {
        let transactions: TransactionRepository
        let categories: CategoryRepository
        let members: MemberRepository
        let householdSettings: HouseholdSettingsRepository
    }

    /// The household's stores, for the services that load them.
    struct Stores {
        let transactions: TransactionStore
        let categories: CategoryStore
        let members: MemberStore
        let settings: HouseholdSettingsStore
    }

    private init(
        modelContainer: ModelContainer, role: HouseholdRole, userRecordName: String = HouseholdSeeder.ownerUserRecordName,
        membership: HouseholdMembership? = nil, syncsWithICloud: Bool = false
    ) {
        let context = modelContainer.mainContext
        let errors = AppErrorCenter()
        self.modelContainer = modelContainer
        self.role = role
        let policy = HouseholdPolicy(role: role)
        self.policy = policy
        self.membership = membership
        self.errors = errors

        var transactions: TransactionRepository = SwiftDataTransactionRepository(context: context)
        var categories: CategoryRepository = SwiftDataCategoryRepository(context: context)
        var members: MemberRepository = SwiftDataMemberRepository(context: context)
        var householdSettings: HouseholdSettingsRepository = SwiftDataHouseholdSettingsRepository(context: context)
        let cloudLocalStore: CloudLocalStore?
        if syncsWithICloud {
            let container = CKContainer(identifier: CloudSyncEngine.containerIdentifier)
            let local = CloudLocalStore(modelContainer: modelContainer, role: role)
            let scope: CloudSyncEngine.Scope = membership.map { .joined($0, in: container) } ?? .own(in: container)
            let engine = CloudSyncEngine(scope: scope, local: local, errors: errors)
            transactions = SyncingTransactionRepository(inner: transactions, local: local, queue: engine)
            categories = SyncingCategoryRepository(inner: categories, local: local, queue: engine)
            members = SyncingMemberRepository(inner: members, local: local, queue: engine)
            householdSettings = SyncingHouseholdSettingsRepository(inner: householdSettings, local: local, queue: engine)
            cloudLocalStore = local
            cloudSyncEngine = engine
        } else {
            cloudLocalStore = nil
            cloudSyncEngine = nil
        }
        syncStatus = cloudSyncEngine?.status ?? SyncStatus(key: nil)

        let repositories = Repositories(
            transactions: transactions, categories: categories, members: members, householdSettings: householdSettings
        )
        self.repositories = repositories
        memberStore = MemberStore(repository: repositories.members, userRecordName: userRecordName, errors: errors)
        transactionStore = TransactionStore(repository: repositories.transactions, policy: policy, members: memberStore, errors: errors)
        categoryStore = CategoryStore(repository: repositories.categories, policy: policy, errors: errors)
        settingsStore = HouseholdSettingsStore(repository: repositories.householdSettings, policy: policy, errors: errors)
        let stores = Stores(transactions: transactionStore, categories: categoryStore, members: memberStore, settings: settingsStore)

        loader = HouseholdLoader(
            repositories: repositories, stores: stores, role: role, userRecordName: userRecordName,
            displayName: membership?.displayName ?? String(localized: "Jag"),
            sync: cloudSyncEngine, cloudLocalStore: cloudLocalStore, errors: errors
        )
        memberService = MemberService(repositories: repositories, memberStore: memberStore, policy: policy, loader: loader, errors: errors)
        webAppImport = WebAppImportService(repositories: repositories, memberStore: memberStore, policy: policy, loader: loader, errors: errors)
        remoteChanges = RemoteChangeRouter(stores: stores, members: memberService)

        // Weak: the engine is held by the repositories the stores hold, so a strong capture would be a cycle.
        cloudSyncEngine?.onRemoteChange = { [weak remoteChanges] changed in
            await remoteChanges?.route(changed)
        }
        cloudSyncEngine?.onHouseholdRemoved = { [weak self] in
            self?.onHouseholdRemoved?()
        }
    }

    /// The real app, synced with iCloud: the user's own household in SwiftData's default file (they're its owner),
    /// or a joined household in its own file (they're a participant).
    static func live(membership: HouseholdMembership?) throws -> AppDependencies {
        AppDependencies(
            modelContainer: try SwiftDataStack.makeContainer(url: membership?.databaseURL),
            role: membership == nil ? .owner : .participant,
            userRecordName: membership?.userRecordName ?? HouseholdSeeder.ownerUserRecordName,
            membership: membership,
            syncsWithICloud: true
        )
    }

    /// Stops syncing, before another household's dependencies are built.
    func shutDown() async {
        await cloudSyncEngine?.stop()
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
        Task { await dependencies.loader.bootstrap(withExamples: true) }
        return dependencies
    }()
}

extension EnvironmentValues {
    /// The user's role in the household that's shown.
    @Entry var householdRole: HouseholdRole = .owner
    /// The joined household, `nil` in the user's own.
    @Entry var householdMembership: HouseholdMembership? = nil
}

extension View {
    /// Puts the household's stores, services and facts in the environment.
    func appEnvironment(_ dependencies: AppDependencies) -> some View {
        environment(dependencies.errors)
            .environment(dependencies.transactionStore)
            .environment(dependencies.categoryStore)
            .environment(dependencies.memberStore)
            .environment(dependencies.settingsStore)
            .environment(dependencies.loader)
            .environment(dependencies.memberService)
            .environment(dependencies.webAppImport)
            .environment(dependencies.syncStatus)
            .environment(\.householdRole, dependencies.role)
            .environment(\.householdMembership, dependencies.membership)
    }
}
