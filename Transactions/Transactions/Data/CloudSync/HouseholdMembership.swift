import CloudKit
import Foundation

/// A household the user has joined: someone else's `Household` zone, shared with them. `nil` means the app shows
/// the user's own household (the zone in their private database). Design: docs/PLAN.md, 3.3. Ported from Reseppi.
///
/// A joined household has its own database file and sync state, so the user's own household stays untouched on the
/// device and comes back as it was when they leave.
nonisolated struct HouseholdMembership: Codable, Hashable, Sendable {
    var zoneName: String
    var ownerName: String
    /// The user's own CloudKit user record name: their member in the joined household is named by it
    /// (docs/PLAN.md, 3.4).
    var userRecordName: String
    /// The name the user chose when joining, for their member.
    var displayName: String?

    init(zoneID: CKRecordZone.ID, userRecordName: String, displayName: String? = nil) {
        zoneName = zoneID.zoneName
        ownerName = zoneID.ownerName
        self.userRecordName = userRecordName
        self.displayName = displayName
    }

    var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: zoneName, ownerName: ownerName) }

    // MARK: Files

    static let householdsDirectory = URL.applicationSupportDirectory.appending(path: "Households", directoryHint: .isDirectory)

    /// Owner names are CloudKit user record names (letters, digits and underscores), but anything else is replaced
    /// anyway so the name is always a plain folder name.
    var directory: URL {
        let name = "\(ownerName)-\(zoneName)".map { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" ? $0 : "_" }
        return Self.householdsDirectory.appending(path: String(name), directoryHint: .isDirectory)
    }

    var databaseURL: URL { directory.appending(path: "Household.store") }
    var sharedEngineStateURL: URL { directory.appending(path: "shared.engine-state") }

    /// Deletes the folders of households the user is no longer in. Called at launch, when nothing has them open.
    static func removeOtherDirectories(keeping current: HouseholdMembership?) {
        let fileManager = FileManager.default
        guard let folders = try? fileManager.contentsOfDirectory(at: householdsDirectory, includingPropertiesForKeys: nil) else { return }
        for folder in folders where folder.lastPathComponent != current?.directory.lastPathComponent {
            try? fileManager.removeItem(at: folder)
        }
    }

    // MARK: Stored choice

    static let storageKey = "householdMembership"

    static func load(from defaults: UserDefaults) -> HouseholdMembership? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(HouseholdMembership.self, from: data)
    }

    static func store(_ membership: HouseholdMembership?, in defaults: UserDefaults) {
        if let membership, let data = try? JSONEncoder().encode(membership) {
            defaults.set(data, forKey: storageKey)
        } else {
            defaults.removeObject(forKey: storageKey)
        }
    }
}
