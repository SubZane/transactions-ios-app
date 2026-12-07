import CloudKit
import Foundation
import Observation
import OSLog

/// Syncs the household's zone in one CloudKit database with `CKSyncEngine` (docs/PLAN.md, 3.2). Ported from
/// Reseppi and simplified: one zone per engine, no books, favorites or photos.
///
/// - Own household: the private database and its `Household` zone (phase 3).
/// - A joined household: the shared database and the owner's zone (phase 4).
///
/// Local changes are sent right away (`enqueue`). Otherwise the engine fetches and sends by itself: at launch, on
/// CloudKit's silent pushes and when the network comes back. Without iCloud it just waits; the app works locally,
/// and everything is sent once an account is signed in.
/// When the household last synced, and whether changes are waiting to be sent, for Inställningar → Synk.
@Observable
final class SyncStatus {
    private(set) var lastSync: Date?
    private(set) var hasPendingChanges = false
    /// `false` without a sync engine (previews and tests): the household isn't synced at all.
    @ObservationIgnored let isEnabled: Bool
    @ObservationIgnored private let defaultsKey: String?

    /// - Parameter key: the engine's name for the stored time; `nil` for a household that isn't synced.
    init(key: String?) {
        isEnabled = key != nil
        defaultsKey = key.map { "lastSync." + $0 }
        lastSync = defaultsKey.flatMap { UserDefaults.standard.object(forKey: $0) as? Date }
    }

    func didSync(pending: Bool) {
        lastSync = .now
        hasPendingChanges = pending
        if let defaultsKey { UserDefaults.standard.set(lastSync, forKey: defaultsKey) }
    }

    func update(pending: Bool) {
        if hasPendingChanges != pending { hasPendingChanges = pending }
    }
}

final class CloudSyncEngine: CloudChangeQueue {
    #if STAGING
    static let containerIdentifier = "iCloud.com.lee-norman.transactions.staging"
    #else
    static let containerIdentifier = "iCloud.com.lee-norman.transactions"
    #endif

    /// What an engine syncs.
    struct Scope {
        let database: CKDatabase
        let zoneID: CKRecordZone.ID
        let stateURL: URL

        /// Zones in the shared database belong to someone else: they can't be created, only lost.
        var isShared: Bool { database.databaseScope == .shared }

        static func own(in container: CKContainer) -> Scope {
            Scope(database: container.privateCloudDatabase, zoneID: CloudZone.ownHousehold,
                  stateURL: URL.applicationSupportDirectory.appending(path: "CloudSync/private.engine-state"))
        }

        /// Someone else's household: the owner's zone in the shared database.
        static func joined(_ membership: HouseholdMembership, in container: CKContainer) -> Scope {
            Scope(database: container.sharedCloudDatabase, zoneID: membership.zoneID, stateURL: membership.sharedEngineStateURL)
        }

        func handles(_ zoneID: CKRecordZone.ID) -> Bool {
            zoneID.zoneName == self.zoneID.zoneName && (!isShared || zoneID.ownerName == self.zoneID.ownerName)
        }
    }

    /// Called after changes from iCloud were written locally, with the kinds of data that changed.
    var onRemoteChange: ((Set<CloudRecordType>) async -> Void)?
    /// A joined household is gone: the owner stopped sharing, removed the user, or the user signed out (phase 4).
    var onHouseholdRemoved: (() async -> Void)?

    let status: SyncStatus
    private let scope: Scope
    private let local: CloudLocalStore
    private let errors: AppErrorCenter
    private var engine: CKSyncEngine?
    /// "iCloud is full" is shown once per launch, not for every failed record.
    private var hasReportedQuota = false
    private var isSending = false
    private var sendsAgain = false
    private let log = Logger(subsystem: "com.lee-norman.transactions", category: "CloudSync")

    init(scope: Scope, local: CloudLocalStore, errors: AppErrorCenter) {
        self.scope = scope
        self.local = local
        self.errors = errors
        status = SyncStatus(key: scope.stateURL.deletingPathExtension().lastPathComponent + "-" + scope.zoneID.ownerName)
    }

    func start() {
        guard engine == nil else { return }
        let state = loadState()
        var configuration = CKSyncEngine.Configuration(database: scope.database, stateSerialization: state, delegate: self)
        configuration.automaticallySync = true
        engine = CKSyncEngine(configuration)
        // First sync on this device: send what's already here. The sync engine also fetches what's in iCloud, and
        // conflicts are settled per record.
        if state == nil { Task { await reuploadEverything() } }
    }

    /// Stops syncing, before another engine for the same database starts (switching household, phase 4).
    func stop() async {
        guard let engine else { return }
        self.engine = nil
        await engine.cancelOperations()
    }

    /// Fetches what changed in iCloud now, e.g. when the app becomes active or on pull-to-refresh: silent pushes
    /// aren't guaranteed (Low Power Mode, an app swiped away, the simulator).
    func fetchNow() async {
        guard let engine else { return }
        do {
            try await engine.fetchChanges()
        } catch {
            log.notice("Fetching now failed, the sync engine tries again later: \(error, privacy: .public)")
        }
    }

    /// A local change: queued and sent right away, so the other person sees it within seconds. Without network the
    /// send fails and the engine sends it later by itself.
    func enqueue(_ changes: [CloudChange]) {
        guard addPending(changes) else { return }
        sendNow()
    }

    /// Queues without sending at once: retries and resends, which the engine paces itself.
    @discardableResult
    private func addPending(_ changes: [CloudChange]) -> Bool {
        guard let engine, !changes.isEmpty else { return false }
        engine.state.add(pendingRecordZoneChanges: changes.map { change in
            let id = CKRecord.ID(recordName: change.recordName, zoneID: scope.zoneID)
            return switch change {
            case .save: .saveRecord(id)
            case .delete: .deleteRecord(id)
            }
        })
        status.update(pending: true)
        return true
    }

    /// One send at a time. Changes made during a send get one more send afterwards.
    private func sendNow() {
        guard engine != nil else { return }
        guard !isSending else {
            sendsAgain = true
            return
        }
        isSending = true
        // Detached: a change can be enqueued while a sync event is being handled. A plain `Task` would inherit that
        // context, and awaiting `sendChanges()` from inside a delegate callback crashes ("BUG IN CLIENT OF CLOUDKIT").
        // `sendUntilDone` is the main actor's, so the detached task hops there to run it.
        Task.detached { [weak self] in
            await self?.sendUntilDone()
        }
    }

    /// The sends `sendNow` started, until nothing more was enqueued or the engine was stopped.
    private func sendUntilDone() async {
        defer { isSending = false }
        guard let engine else { return }
        repeat {
            sendsAgain = false
            // Lets saves made in the same moment join this send.
            await Task.yield()
            do {
                try await engine.sendChanges()
            } catch {
                log.notice("Sending now failed, the sync engine tries again later: \(error, privacy: .public)")
            }
        } while sendsAgain && self.engine === engine
    }

    private func reuploadEverything() async {
        if !scope.isShared {
            engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: scope.zoneID))])
        }
        addPending(await local.allChanges())
    }

    // MARK: Events

    fileprivate func handle(_ event: CKSyncEngine.Event, from syncEngine: CKSyncEngine) async {
        // A stopped engine may still deliver an event. It must not write to a database that's no longer in use.
        guard syncEngine === engine else { return }
        switch event {
        case .stateUpdate(let update):
            saveState(update.stateSerialization)

        case .accountChange(let change):
            await handleAccountChange(change)

        case .fetchedDatabaseChanges(let changes):
            for deletion in changes.deletions where scope.handles(deletion.zoneID) {
                if scope.isShared {
                    await onHouseholdRemoved?()
                } else {
                    // Deleted from another device, in Settings → iCloud, or after an encryption reset. The data on
                    // this device is the user's, so it's sent again instead of deleted.
                    await local.forgetAllSystemFields()
                    await reuploadEverything()
                }
            }

        case .fetchedRecordZoneChanges(let changes):
            let records = changes.modifications.map(\.record).filter { scope.handles($0.recordID.zoneID) }
            let deletions = changes.deletions.filter { scope.handles($0.recordID.zoneID) }
            var outcome = await local.apply(records)
            outcome.formUnion(await local.applyDeletions(deletions.map { ($0.recordID, $0.recordType) }))
            addPending(outcome.reupload)
            await notify(outcome.changed)

        case .sentRecordZoneChanges(let sent):
            await handleSent(sent)

        case .sentDatabaseChanges(let sent):
            for failure in sent.failedZoneSaves {
                log.error("Couldn't create zone \(failure.zone.zoneID.zoneName, privacy: .public): \(failure.error, privacy: .public)")
            }

        case .didFetchChanges, .didSendChanges:
            status.didSync(pending: !syncEngine.state.pendingRecordZoneChanges.isEmpty)

        case .willFetchChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges, .willSendChanges:
            break

        @unknown default:
            log.notice("Unknown sync event: \(String(describing: event), privacy: .public)")
        }
    }

    /// A new account gets everything on this device: the own household's data isn't tied to an account, so it stays
    /// and is sent to the new one. A joined household belongs to the account that joined it.
    private func handleAccountChange(_ change: CKSyncEngine.Event.AccountChange) async {
        if scope.isShared {
            if case .signIn = change.changeType { return }
            await onHouseholdRemoved?()
            return
        }
        switch change.changeType {
        case .signIn:
            await reuploadEverything()
        case .switchAccounts:
            await local.forgetAllSystemFields()
            await reuploadEverything()
        case .signOut:
            await local.forgetAllSystemFields()
        @unknown default:
            break
        }
    }

    private func handleSent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges) async {
        await local.didSave(sent.savedRecords)

        var retry: [CloudChange] = []
        var changed: Set<CloudRecordType> = []
        var householdIsGone = false
        for failure in sent.failedRecordSaves {
            let record = failure.record
            let name = record.recordID.recordName
            switch failure.error.code {
            case .serverRecordChanged:
                // Someone else changed it first: settle it per record.
                guard let serverRecord = failure.error.serverRecord else { continue }
                let outcome = await local.apply([serverRecord])
                retry += outcome.reupload
                changed.formUnion(outcome.changed)

            case .zoneNotFound where scope.isShared:
                // The owner stopped sharing. Handled once, here or when the zone deletion is fetched.
                householdIsGone = true

            case .zoneNotFound:
                engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: record.recordID.zoneID))])
                await local.forgetSystemFields(for: record.recordID)
                retry.append(.save(name))

            case .unknownItem:
                // Someone deleted it in iCloud while it was changed here. Deleting wins, so a removed transaction
                // never comes back; the owner's categories and settings are sent again (`applyDeletions`).
                let outcome = await local.applyDeletions([(record.recordID, record.recordType)])
                retry += outcome.reupload
                changed.formUnion(outcome.changed)

            case .quotaExceeded:
                retry.append(.save(name))
                if !hasReportedQuota {
                    hasReportedQuota = true
                    errors.report(failure.error, while: String(localized: "Hushållsägarens iCloud är fullt"))
                }

            case .batchRequestFailed:
                // Another record in the same batch failed; this one was fine and goes in the next batch.
                retry.append(.save(name))

            default:
                // Network problems, rate limits and the like are retried by the sync engine.
                log.error("Couldn't save \(record.recordType, privacy: .public): \(failure.error, privacy: .public)")
            }
        }

        for (recordID, error) in sent.failedRecordDeletes where error.code != .unknownItem {
            log.error("Couldn't delete \(recordID.recordName, privacy: .public): \(error, privacy: .public)")
        }

        await local.save()
        if householdIsGone {
            await onHouseholdRemoved?()
            return
        }
        addPending(retry)
        await notify(changed)
    }

    private func notify(_ changed: Set<CloudRecordType>) async {
        guard !changed.isEmpty else { return }
        await onRemoteChange?(changed)
    }

    /// Records per batch, below CloudKit's limit of 400 per request.
    nonisolated static let batchSize = 350

    fileprivate func records(for changes: [CKSyncEngine.PendingRecordZoneChange], from syncEngine: CKSyncEngine) async -> [CKRecord.ID: CKRecord] {
        guard syncEngine === engine else { return [:] }
        let ids = changes.compactMap { change -> CKRecord.ID? in
            if case .saveRecord(let id) = change { id } else { nil }
        }
        return await local.records(for: ids)
    }

    // MARK: State

    private func loadState() -> CKSyncEngine.State.Serialization? {
        guard let data = try? Data(contentsOf: scope.stateURL) else { return nil }
        do {
            return try JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
        } catch {
            log.error("Unreadable sync state, starting over: \(error, privacy: .public)")
            return nil
        }
    }

    private func saveState(_ state: CKSyncEngine.State.Serialization) {
        do {
            try FileManager.default.createDirectory(at: scope.stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: scope.stateURL, options: .atomic)
        } catch {
            log.error("Couldn't save sync state: \(error, privacy: .public)")
        }
    }
}

extension CloudSyncEngine: CKSyncEngineDelegate {
    nonisolated func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        await handle(event, from: syncEngine)
    }

    nonisolated func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard !pending.isEmpty else { return nil }
        // A batch holds a few hundred records; the rest go in the next. Their rows are read in one go per kind of
        // data instead of per record (docs/ANALYS.md, P1).
        let slice = Array(pending.prefix(Self.batchSize))
        let records = await self.records(for: slice, from: syncEngine)
        // A pending save whose row is gone (or that this device may not send) gets `nil` and is dropped.
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: slice) { recordID in
            records[recordID]
        }
    }
}
