import CloudKit
import Foundation
import Observation
import SwiftData
import SwiftUI

/// Composition root: builds the repositories and stores for one household.
///
/// The real app syncs with iCloud: the SwiftData repositories are wrapped in decorators that queue each change for
/// the sync engine (docs/PLAN.md, 3.2). Previews and tests have no engine. Phase 4 builds new dependencies when the
/// user switches household (`AppSession`), as in Reseppi.
@Observable
final class AppDependencies {
    let errors: AppErrorCenter
    let role: HouseholdRole
    let transactionStore: TransactionStore
    let categoryStore: CategoryStore
    let memberStore: MemberStore
    let settingsStore: HouseholdSettingsStore
    private(set) var isLoaded = false

    /// The joined household, or `nil` for the user's own.
    @ObservationIgnored let membership: HouseholdMembership?
    /// Called when a joined household is gone (the owner stopped sharing or removed the user). Set by `AppSession`.
    @ObservationIgnored var onHouseholdRemoved: (() -> Void)?
    @ObservationIgnored let modelContainer: ModelContainer
    @ObservationIgnored let repositories: Repositories
    /// `nil` in previews and tests.
    @ObservationIgnored let cloudSyncEngine: CloudSyncEngine?
    @ObservationIgnored private let cloudLocalStore: CloudLocalStore?
    @ObservationIgnored private let userRecordName: String
    /// The first load, shared by everyone who waits for it.
    @ObservationIgnored private var bootstrapTask: Task<Void, Never>?

    struct Repositories {
        let transactions: TransactionRepository
        let categories: CategoryRepository
        let members: MemberRepository
        let householdSettings: HouseholdSettingsRepository
    }

    private init(
        modelContainer: ModelContainer, role: HouseholdRole, userRecordName: String = HouseholdSeeder.ownerUserRecordName,
        membership: HouseholdMembership? = nil, syncsWithICloud: Bool = false
    ) {
        let context = modelContainer.mainContext
        let errors = AppErrorCenter()
        self.modelContainer = modelContainer
        self.role = role
        self.userRecordName = userRecordName
        self.membership = membership
        self.errors = errors

        var transactions: TransactionRepository = SwiftDataTransactionRepository(context: context)
        var categories: CategoryRepository = SwiftDataCategoryRepository(context: context)
        var members: MemberRepository = SwiftDataMemberRepository(context: context)
        var householdSettings: HouseholdSettingsRepository = SwiftDataHouseholdSettingsRepository(context: context)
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
        let repositories = Repositories(
            transactions: transactions, categories: categories, members: members, householdSettings: householdSettings
        )
        self.repositories = repositories
        transactionStore = TransactionStore(repository: repositories.transactions, errors: errors)
        categoryStore = CategoryStore(repository: repositories.categories, role: role, errors: errors)
        memberStore = MemberStore(repository: repositories.members, userRecordName: userRecordName, errors: errors)
        settingsStore = HouseholdSettingsStore(repository: repositories.householdSettings, role: role, errors: errors)

        cloudSyncEngine?.onRemoteChange = { [weak self] changed in
            await self?.didReceiveRemoteChanges(changed)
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
        Task { await dependencies.bootstrap(withExamples: true) }
        return dependencies
    }()

    /// Starts sync, seeds what the household needs and loads every store. Runs once; later callers wait for the
    /// first run.
    func bootstrap(withExamples: Bool = false) async {
        if let bootstrapTask { return await bootstrapTask.value }
        let task = Task {
            // Started first, so the seeded rows are queued for iCloud like any other change.
            cloudSyncEngine?.start()
            Task { await learnOwnerRecordName() }
            do {
                try await HouseholdSeeder(
                    repositories: repositories, role: role, userRecordName: userRecordName,
                    displayName: membership?.displayName ?? String(localized: "Jag")
                ).seed()
                #if DEBUG || STAGING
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
        await settingsStore.load()
        await categoryStore.load()
        await memberStore.load()
        await transactionStore.load()
    }

    /// Only the person who logged a transaction changes or deletes it (docs/ANALYS.md, U3). The owner may also tidy
    /// up imported transactions of a person nobody has claimed, and anyone may fix one whose person is unknown.
    /// Upheld in the app, like the owner's categories (docs/PLAN.md, 3.5).
    func canEdit(_ transaction: Transaction) -> Bool {
        guard let memberID = transaction.memberID, let member = memberStore.byID[memberID] else { return true }
        if member.id == memberStore.me?.id { return true }
        return member.isPlaceholder && role == .owner
    }

    /// Fetches what changed in iCloud now: when the app becomes active and on pull-to-refresh.
    func refreshFromCloud() async {
        await cloudSyncEngine?.fetchNow()
    }

    /// Changes from iCloud were written locally: reload what they touched.
    private func didReceiveRemoteChanges(_ changed: Set<CloudRecordType>) async {
        if changed.contains(.member) {
            await deduplicateMembers()
        }
        if changed.contains(.householdSettings) { await settingsStore.load() }
        if changed.contains(.category) { await categoryStore.load() }
        if changed.contains(.member) { await memberStore.load() }
        if changed.contains(.transaction) || changed.contains(.member) { await transactionStore.load() }
    }

    /// Two of the user's own devices each create a member for the user before they've synced. They're merged as
    /// soon as both are here: every device keeps the same one (the smallest id), moves the other's transactions to
    /// it and deletes the other, so all devices end up the same.
    func deduplicateMembers() async {
        do {
            let members = try await repositories.members.fetchAll()
            let duplicates = Dictionary(grouping: members.filter { !$0.userRecordName.isEmpty }, by: \.userRecordName)
                .values.filter { $0.count > 1 }
            guard !duplicates.isEmpty else { return }
            let transactions = try await repositories.transactions.fetchAll()
            for group in duplicates {
                let sorted = group.sorted { $0.id.uuidString < $1.id.uuidString }
                let keep = sorted[0]
                let dropped = Set(sorted.dropFirst().map(\.id))
                let moved = transactions.filter { $0.memberID.map(dropped.contains) == true }.map { transaction in
                    var transaction = transaction
                    transaction.memberID = keep.id
                    return transaction
                }
                try await repositories.transactions.save(moved)
                for id in dropped { try await repositories.members.delete(id: id) }
            }
        } catch {
            errors.report(error, while: String(localized: "Kunde inte slå ihop personer"))
        }
    }

    /// The owner's real user record name, so the owner's own category changes are recognised whichever way
    /// CloudKit names the author (docs/PLAN.md, 3.5).
    private func learnOwnerRecordName() async {
        guard role == .owner, let cloudLocalStore else { return }
        let container = CKContainer(identifier: CloudSyncEngine.containerIdentifier)
        if let id = try? await container.userRecordID() {
            await cloudLocalStore.addOwnerRecordName(id.recordName)
        }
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
            .environment(dependencies.settingsStore)
    }
}
