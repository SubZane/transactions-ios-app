import CloudKit
import Foundation

/// Sharing the household with CloudKit: the owner shares their `Household` zone with a zone-wide `CKShare`, and the
/// partner finds it in their shared database (docs/PLAN.md, 3.3). Ported from Reseppi.
final class HouseholdSharing {
    let container = CKContainer(identifier: CloudSyncEngine.containerIdentifier)

    /// Invitations only reach the people the owner chose, and everyone in the household can add transactions.
    /// Categories are still the owner's: the app upholds that (docs/PLAN.md, 3.5).
    nonisolated static let sharingOptions = CKAllowedSharingOptions(
        allowedParticipantPermissionOptions: .readWrite,
        allowedParticipantAccessOptions: .specifiedRecipientsOnly
    )

    func accountStatus() async -> CKAccountStatus {
        (try? await container.accountStatus()) ?? .couldNotDetermine
    }

    /// The user's own CloudKit user record name.
    func userRecordName() async throws -> String {
        try await container.userRecordID().recordName
    }

    // MARK: Own household

    /// The share of the user's own household, `nil` when it isn't shared.
    func ownShare() async throws -> CKShare? {
        try await share(in: container.privateCloudDatabase, zoneID: CloudZone.ownHousehold)
    }

    /// The existing share, or a new one. The zone is created first if the sync engine hasn't yet.
    func makeOwnShare() async throws -> CKShare {
        // Sharing again on purpose: a pending "stop sharing" from an earlier join no longer applies.
        UserDefaults.standard.removeObject(forKey: AppSession.pendingStopSharingKey)
        if let existing = try await ownShare() { return existing }
        let database = container.privateCloudDatabase
        _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: CloudZone.ownHousehold)], deleting: [])
        let share = CKShare(recordZoneID: CloudZone.ownHousehold)
        share[CKShare.SystemFieldKey.title] = String(localized: "Hushållets ekonomi")
        share.publicPermission = .none
        let result = try await database.modifyRecords(saving: [share], deleting: [])
        return try result.saveResults[share.recordID]?.get() as? CKShare ?? share
    }

    func stopSharingOwn() async throws {
        let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: CloudZone.ownHousehold)
        do { _ = try await container.privateCloudDatabase.deleteRecord(withID: id) }
        catch let error as CKError where [.unknownItem, .zoneNotFound].contains(error.code) { return }
    }

    // MARK: Joined household

    func joinedShare(of membership: HouseholdMembership) async throws -> CKShare? {
        try await share(in: container.sharedCloudDatabase, zoneID: membership.zoneID)
    }

    func accept(_ metadata: CKShare.Metadata) async throws {
        _ = try await container.accept(metadata)
    }

    /// A participant deleting the share removes only themselves. Already gone counts as left.
    func leave(_ membership: HouseholdMembership) async throws {
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: membership.zoneID)
        do {
            _ = try await container.sharedCloudDatabase.deleteRecord(withID: shareID)
        } catch let error as CKError where [.unknownItem, .zoneNotFound].contains(error.code) {
            return
        }
    }

    // MARK: Helpers

    private func share(in database: CKDatabase, zoneID: CKRecordZone.ID) async throws -> CKShare? {
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        do {
            return try await database.record(for: shareID) as? CKShare
        } catch let error as CKError where [.unknownItem, .zoneNotFound].contains(error.code) {
            return nil
        }
    }
}

extension CKShare.Participant {
    /// The name to show: the person's name, else the email or phone number they were invited with.
    var displayName: String {
        if let components = userIdentity.nameComponents {
            let name = components.formatted()
            if !name.isEmpty { return name }
        }
        if let email = userIdentity.lookupInfo?.emailAddress { return email }
        if let phone = userIdentity.lookupInfo?.phoneNumber { return phone }
        return String(localized: "Okänd")
    }
}
