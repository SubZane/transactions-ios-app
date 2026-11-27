import Foundation

/// Whether money was spent or withdrawn. The raw values are what's stored and synced, so they never change.
///
/// The web app called withdrawals `deposit` in some places; only these two values exist here
/// (docs/PLAN.md, chapter 2).
nonisolated enum TransactionKind: String, Codable, CaseIterable, Sendable {
    case expense
    case withdrawal

    /// One transaction's type ("Utgift", "Uttag"). Swedish uses "Uttag" for one and many; English doesn't, so the
    /// singular has its own key.
    var displayName: String {
        switch self {
        case .expense: String(localized: "Utgift")
        case .withdrawal: String(localized: "kind.withdrawal", defaultValue: "Uttag")
        }
    }
}

/// One logged expense or withdrawal. Amounts are whole Swedish kronor.
///
/// Named like the web app's model. It shadows SwiftUI's animation `Transaction` inside this module.
nonisolated struct Transaction: Identifiable, Hashable, Codable, Sendable {
    static let minimumAmount = 1
    /// Ten million kronor: far above any household purchase, and a typo guard.
    static let maximumAmount = 10_000_000

    var id: UUID
    var kind: TransactionKind
    /// Whole kronor, at least `minimumAmount`.
    var amount: Int
    /// The web app's "description". Empty when there is none.
    var note: String
    var day: Day
    /// Who logged it.
    var memberID: UUID?
    /// Set for expenses only.
    var categoryID: String?
    var createdAt: Date
    /// The transaction's id in the web app, for an import that can be run again without duplicates.
    var legacyID: Int?

    init(
        id: UUID = UUID(), kind: TransactionKind, amount: Int, note: String = "", day: Day = .today,
        memberID: UUID? = nil, categoryID: String? = nil, createdAt: Date = .now, legacyID: Int? = nil
    ) {
        self.id = id
        self.kind = kind
        self.amount = amount
        self.note = note
        self.day = day
        self.memberID = memberID
        self.categoryID = categoryID
        self.createdAt = createdAt
        self.legacyID = legacyID
    }
}
