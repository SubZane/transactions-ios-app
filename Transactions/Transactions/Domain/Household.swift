import Foundation

/// Settings that apply to the whole household. One per household, synced as the record "settings".
nonisolated struct HouseholdSettings: Hashable, Codable, Sendable {
    static let recordName = "settings"

    var name: String
    var currencyCode: String

    init(name: String = String(localized: "Hushållet"), currencyCode: String = "SEK") {
        self.name = name
        self.currencyCode = currencyCode
    }
}

/// The user's role in the household that's shown. What each role may do is `HouseholdPolicy`.
nonisolated enum HouseholdRole: Hashable, Sendable {
    /// The user's own household.
    case owner
    /// Someone else's household that the user joined.
    case participant
}
