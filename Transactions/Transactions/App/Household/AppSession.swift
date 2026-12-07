import CloudKit
import Foundation
import Observation

/// Which household the app shows (the user's own or one they joined) and switching between them: joining from an
/// invitation, leaving, and a household that's no longer shared. Every switch builds new `AppDependencies`, and the
/// root view is rebuilt for them (docs/PLAN.md, 3.3). Ported from Reseppi and simplified: nothing is moved or
/// copied, since the user's own household stays untouched in its own file.
@Observable
final class AppSession {
    /// One per app: invitations arrive in the scene delegate.
    static let shared = AppSession()

    enum Launch {
        case ready(AppDependencies)
        case failed(String)
    }

    /// An invitation that's been opened, waiting for the user's answer.
    struct Invitation: Identifiable {
        let id = UUID()
        let metadata: CKShare.Metadata

        var ownerName: String {
            metadata.ownerIdentity.nameComponents?.formatted() ?? metadata.share.owner.displayName
        }

        /// The user's own first name as CloudKit knows it, to suggest for their member.
        var suggestedName: String {
            metadata.share.currentUserParticipant?.userIdentity.nameComponents?.givenName ?? ""
        }
    }

    private(set) var launch: Launch
    var invitation: Invitation?
    /// The joined household is no longer shared with the user.
    var isHouseholdLost = false
    /// Shown once, e.g. when the owner opens their own invitation.
    var notice: String?
    private(set) var isSwitching = false

    @ObservationIgnored let sharing = HouseholdSharing()
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        // Unit tests run inside the app: keep them away from the real database and iCloud.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            launch = .ready(.inMemory())
            return
        }
        let membership = HouseholdMembership.load(from: defaults)
        HouseholdMembership.removeOtherDirectories(keeping: membership)
        launch = .failed("")
        open(membership)
        if membership != nil {
            Task { await checkMembership() }
        }
        if defaults.bool(forKey: Self.pendingStopSharingKey) {
            Task { await stopSharingOwn() }
        }
    }

    /// Set while the own household still has to stop being shared: joining another household promised it, and the
    /// first try failed (no network). Tried again at every launch until it works, or until the user shares the own
    /// household again (`HouseholdSharing.makeOwnShare`).
    nonisolated static let pendingStopSharingKey = "pendingStopSharingOwn"

    private func stopSharingOwn() async {
        do {
            try await sharing.stopSharingOwn()
            defaults.removeObject(forKey: Self.pendingStopSharingKey)
        } catch {
            defaults.set(true, forKey: Self.pendingStopSharingKey)
        }
    }

    var dependencies: AppDependencies? {
        if case .ready(let dependencies) = launch { dependencies } else { nil }
    }

    /// The joined household, `nil` in the own.
    var membership: HouseholdMembership? { dependencies?.membership }

    /// After the database error screen's "Försök igen".
    func retry() {
        open(HouseholdMembership.load(from: defaults))
    }

    // MARK: Joining

    func receive(_ metadata: CKShare.Metadata) {
        guard metadata.containerIdentifier == CloudSyncEngine.containerIdentifier,
              metadata.share.recordID.zoneID.zoneName == CloudZone.householdName else { return }
        guard metadata.participantRole != .owner else {
            notice = String(localized: "Det här är ditt eget hushåll. Skicka inbjudan till den du vill dela med.")
            return
        }
        guard membership?.zoneID != metadata.share.recordID.zoneID else { return }
        invitation = Invitation(metadata: metadata)
    }

    func join(_ invitation: Invitation, displayName: String) async {
        self.invitation = nil
        guard !isSwitching else { return }
        isSwitching = true
        defer { isSwitching = false }

        let current = dependencies
        let userRecordName: String
        do {
            // The user's id first: if it can't be read, nothing has been accepted yet and the invitation can be
            // opened again. The other way round, a failure would leave the share accepted but the app unswitched.
            userRecordName = try await sharing.userRecordName()
            try await sharing.accept(invitation.metadata)
        } catch {
            current?.errors.report(error, while: String(localized: "Kunde inte gå med i hushållet"))
            return
        }

        let previous = membership
        // Only one household at a time: the own household stops being shared (the join screen said so).
        if previous == nil, current?.syncStatus.isEnabled == true {
            await stopSharingOwn()
        }
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let joined = HouseholdMembership(
            zoneID: invitation.metadata.share.recordID.zoneID, userRecordName: userRecordName,
            displayName: name.isEmpty ? nil : name
        )
        await current?.shutDown()
        // Left over from an earlier time in the same household.
        try? FileManager.default.removeItem(at: joined.directory)
        do {
            let household = try AppDependencies.live(membership: joined)
            HouseholdMembership.store(joined, in: defaults)
            install(household)
        } catch {
            open(previous)
            dependencies?.errors.report(error, while: String(localized: "Kunde inte gå med i hushållet"))
            return
        }
        if let previous { try? await sharing.leave(previous) }
    }

    // MARK: Leaving

    /// Returns `false` when iCloud couldn't be reached; then the user is still in the household.
    func leave() async -> Bool {
        guard let household = dependencies, let membership = household.membership, !isSwitching else { return false }
        isSwitching = true
        defer { isSwitching = false }
        do {
            try await sharing.leave(membership)
        } catch {
            household.errors.report(error, while: String(localized: "Kunde inte lämna hushållet"))
            return false
        }
        await switchToOwn(from: household)
        return true
    }

    /// The answer to "Hushållet delas inte längre med dig".
    func finishLostHousehold() async {
        isHouseholdLost = false
        guard let household = dependencies, household.membership != nil, !isSwitching else { return }
        isSwitching = true
        defer { isSwitching = false }
        await switchToOwn(from: household)
    }

    private func switchToOwn(from household: AppDependencies) async {
        await household.shutDown()
        HouseholdMembership.store(nil, in: defaults)
        open(nil)
        // The household's folder is deleted at the next launch, when nothing has its database open.
    }

    /// At launch: a household that stopped being shared while the app was closed. Network errors say nothing, so
    /// only a share that's certainly gone counts.
    private func checkMembership() async {
        guard let membership, await sharing.accountStatus() == .available else { return }
        if (try? await sharing.joinedShare(of: membership)) == .some(nil) {
            householdWasRemoved()
        }
    }

    private func householdWasRemoved() {
        guard membership != nil, !isSwitching else { return }
        isHouseholdLost = true
    }

    // MARK: Building

    private func open(_ membership: HouseholdMembership?) {
        do {
            install(try AppDependencies.live(membership: membership))
        } catch {
            launch = .failed(error.localizedDescription)
        }
    }

    private func install(_ dependencies: AppDependencies) {
        dependencies.onHouseholdRemoved = { [weak self] in
            self?.householdWasRemoved()
        }
        launch = .ready(dependencies)
    }
}
