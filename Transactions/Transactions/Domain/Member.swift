import Foundation

/// A person in the household. Transactions point to the member who logged them, and balances are per member
/// (docs/PLAN.md, 3.4).
nonisolated struct Member: Identifiable, Hashable, Codable, Sendable {
    var id: UUID
    /// The person's CloudKit user record name. Empty for a placeholder made by the import, until the person joins
    /// and takes it over.
    var userRecordName: String
    var displayName: String
    /// 0 = amber, 1 = teal (as in the web app).
    var colorIndex: Int
    /// The person's `users.id` in the web app, for the import.
    var legacyUserID: Int?

    init(id: UUID = UUID(), userRecordName: String = "", displayName: String, colorIndex: Int = 0, legacyUserID: Int? = nil) {
        self.id = id
        self.userRecordName = userRecordName
        self.displayName = displayName
        self.colorIndex = colorIndex
        self.legacyUserID = legacyUserID
    }

    /// A placeholder from the import that nobody has claimed yet.
    var isPlaceholder: Bool { userRecordName.isEmpty }

    /// The name a new member gets in the own household before the user has chosen one: "Jag" in Swedish. Stored in
    /// the language the app had then, so every translation counts, not just today's.
    static var defaultNames: Set<String> { ["Jag", "Me", String(localized: "Jag")] }

    /// Still the default name (or empty): the user hasn't told the app what they're called.
    var hasDefaultName: Bool {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || Self.defaultNames.contains(name)
    }
}
