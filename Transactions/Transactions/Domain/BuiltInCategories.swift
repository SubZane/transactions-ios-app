import Foundation

/// The categories every household starts with: the web app's production categories (docs/PLAN.md, chapter 2).
///
/// The ids are fixed and never change, so two devices that create the defaults don't make duplicates when their
/// data meets in iCloud. Names are stored data, not localized: both people in the household see the same names,
/// and the owner can rename them.
nonisolated enum BuiltInCategories {
    static let all: [TransactionCategory] = [
        TransactionCategory(id: "children", name: "Barn", colorName: "primary", symbolName: "figure.and.child.holdinghands", sortOrder: 0),
        TransactionCategory(id: "groceries", name: "Livsmedel", colorName: "primary", symbolName: "cart", sortOrder: 1),
        TransactionCategory(id: "car", name: "Bil", colorName: "info", symbolName: "car", sortOrder: 2),
        TransactionCategory(id: "renovation", name: "Renovering", colorName: "accent", symbolName: "hammer", sortOrder: 3),
        TransactionCategory(id: "restaurant", name: "Restaurang", colorName: "warning", symbolName: "fork.knife", sortOrder: 4),
        TransactionCategory(id: "travel", name: "Resor", colorName: "secondary", symbolName: "airplane", sortOrder: 5),
        TransactionCategory(id: "shopping", name: "Shopping", colorName: "primary", symbolName: "bag", sortOrder: 6),
        TransactionCategory(id: "bills", name: "Räkningar", colorName: "info", symbolName: "doc.text", sortOrder: 7),
        TransactionCategory(id: "other", name: "Övrigt", colorName: "neutral", symbolName: "ellipsis.circle", requiresNote: true, sortOrder: 8),
    ]

    /// The web app's category names → built-in ids, for the import (phase 5). "Deposit" is left out on purpose:
    /// whether it becomes a category or withdrawals is decided at import (docs/PLAN.md, chapter 9).
    static let legacyNames: [String: String] = [
        "Children": "children",
        "Groceries": "groceries",
        "Car": "car",
        "House Renovation": "renovation",
        "Restaurant": "restaurant",
        "Travel": "travel",
        "Shopping": "shopping",
        "Bills": "bills",
        "Other": "other",
    ]
}
