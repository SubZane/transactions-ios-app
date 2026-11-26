import Foundation

/// An expense category. Only the household owner manages them (docs/PLAN.md, 3.5).
///
/// Built-in categories have fixed, readable ids ("groceries"), so two devices that create the defaults don't make
/// duplicates when their data meets in iCloud. Categories the owner adds get a UUID string.
nonisolated struct TransactionCategory: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var name: String
    /// Today always `.expense`: withdrawals have no category.
    var kind: TransactionKind
    /// A name from the web app's palette ("primary", "info" …), mapped to a colour in the design system.
    var colorName: String
    /// SF Symbol shown next to the category.
    var symbolName: String
    /// The web app's rule for "Other": a transaction in this category needs a note.
    var requiresNote: Bool
    /// Used categories are archived instead of deleted, so old transactions keep their category.
    var isArchived: Bool
    var sortOrder: Int
    /// The category's id in the web app, for the import.
    var legacyID: Int?

    init(
        id: String = UUID().uuidString, name: String, kind: TransactionKind = .expense, colorName: String = "neutral",
        symbolName: String = "tag", requiresNote: Bool = false, isArchived: Bool = false, sortOrder: Int = 0,
        legacyID: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.colorName = colorName
        self.symbolName = symbolName
        self.requiresNote = requiresNote
        self.isArchived = isArchived
        self.sortOrder = sortOrder
        self.legacyID = legacyID
    }
}
