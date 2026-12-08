import CloudKit
import Foundation
import Observation

/// Gets a household ready and keeps it current: starts sync, seeds what it needs, loads every store, and fetches
/// from iCloud when asked (docs/ARKITEKTUR.md, 3.1).
@Observable
final class HouseholdLoader {
    /// The first load is done; until then the app shows a spinner.
    private(set) var isLoaded = false

    @ObservationIgnored private let repositories: AppDependencies.Repositories
    @ObservationIgnored private let stores: AppDependencies.Stores
    @ObservationIgnored private let role: HouseholdRole
    @ObservationIgnored private let userRecordName: String
    /// The name the user's new member gets: "Jag" in the own household, the chosen name when joining.
    @ObservationIgnored private let displayName: String
    @ObservationIgnored private let sync: CloudSyncEngine?
    @ObservationIgnored private let cloudLocalStore: CloudLocalStore?
    @ObservationIgnored private let errors: AppErrorCenter
    /// The first load, shared by everyone who waits for it.
    @ObservationIgnored private var bootstrapTask: Task<Void, Never>?

    init(
        repositories: AppDependencies.Repositories, stores: AppDependencies.Stores, role: HouseholdRole,
        userRecordName: String, displayName: String, sync: CloudSyncEngine?, cloudLocalStore: CloudLocalStore?,
        errors: AppErrorCenter
    ) {
        self.repositories = repositories
        self.stores = stores
        self.role = role
        self.userRecordName = userRecordName
        self.displayName = displayName
        self.sync = sync
        self.cloudLocalStore = cloudLocalStore
        self.errors = errors
    }

    /// Starts sync, seeds what the household needs and loads every store. Runs once; later callers wait for the
    /// first run.
    func bootstrap(withExamples: Bool = false) async {
        if let bootstrapTask { return await bootstrapTask.value }
        let task = Task {
            // Started first, so the seeded rows are queued for iCloud like any other change.
            sync?.start()
            Task { await learnOwnerRecordName() }
            do {
                try await HouseholdSeeder(
                    repositories: repositories, role: role, userRecordName: userRecordName, displayName: displayName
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

    /// Reads every store again from the database.
    func reload() async {
        await stores.settings.load()
        await stores.categories.load()
        await stores.members.load()
        await stores.transactions.load()
    }

    /// Fetches what changed in iCloud now: when the app becomes active and on pull-to-refresh.
    func refreshFromCloud() async {
        await sync?.fetchNow()
    }

    #if DEBUG || STAGING
    /// Debug: adds the example transactions to the household.
    func addExamples() async {
        do {
            try await ExampleData.add(to: repositories, userRecordName: userRecordName)
        } catch {
            errors.report(error, while: String(localized: "Kunde inte lägga till exempeldata"))
        }
        await reload()
    }

    /// Debug and staging: empties the user's own household, here and in iCloud, to test from scratch. Every
    /// transaction, every person but the user and every category the owner added go; the built-in categories are
    /// reset to how they start. The currency stays. Never in a joined household: that data is someone else's.
    func eraseAll() async {
        guard role == .owner else { return }
        await stores.transactions.commitPendingDeletion()
        do {
            let transactions = try await repositories.transactions.fetchAll()
            try await repositories.transactions.delete(ids: transactions.map(\.id))
            for member in try await repositories.members.fetchAll() where member.userRecordName != userRecordName {
                try await repositories.members.delete(id: member.id)
            }
            let builtIn = Set(BuiltInCategories.all.map(\.id))
            let added = try await repositories.categories.fetchAll().map(\.id).filter { !builtIn.contains($0) }
            try await repositories.categories.delete(ids: added)
            try await repositories.categories.save(BuiltInCategories.all)
        } catch {
            errors.report(error, while: String(localized: "Kunde inte rensa hushållet"))
        }
        await reload()
    }
    #endif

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
