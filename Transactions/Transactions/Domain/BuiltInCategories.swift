import Foundation

/// The categories every household starts with: the web app's production categories (docs/PLAN.md, chapter 2).
///
/// The ids are fixed and never change, so two devices that create the defaults don't make duplicates when their
/// data meets in iCloud. The name is stored in the owner's language when the household is created, but shown in the
/// phone's language until the owner renames the category (`TransactionCategory.displayName`).
nonisolated enum BuiltInCategories {
    /// Each built-in category's name key in the string catalog (its Swedish name), by id.
    static let nameKeys: [String: String] = [
        "children": "Barn", "groceries": "Livsmedel", "car": "Bil", "renovation": "Renovering", "restaurant": "Restaurang",
        "travel": "Resor", "shopping": "Shopping", "bills": "Räkningar", "other": "Övrigt",
    ]

    /// Every name a built-in category starts with, in any of the app's languages, by id. A stored name among them
    /// means the owner hasn't renamed it.
    static let defaultNames: [String: Set<String>] = {
        let bundles = Bundle.main.localizations.compactMap { language in
            Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))
        }
        return nameKeys.mapValues { key in
            Set([key, String(localized: String.LocalizationValue(key))] + bundles.map { $0.localizedString(forKey: key, value: key, table: nil) })
        }
    }()

    /// The built-in category's name in the phone's language, `nil` for any other id.
    static func localizedName(of id: String) -> String? {
        nameKeys[id].map { String(localized: String.LocalizationValue($0)) }
    }

    static var all: [TransactionCategory] { [
        TransactionCategory(id: "children", name: String(localized: "Barn"), colorName: "primary", symbolName: "figure.and.child.holdinghands", sortOrder: 0),
        TransactionCategory(id: "groceries", name: String(localized: "Livsmedel"), colorName: "primary", symbolName: "cart", sortOrder: 1),
        TransactionCategory(id: "car", name: String(localized: "Bil"), colorName: "info", symbolName: "car", sortOrder: 2),
        TransactionCategory(id: "renovation", name: String(localized: "Renovering"), colorName: "accent", symbolName: "hammer", sortOrder: 3),
        TransactionCategory(id: "restaurant", name: String(localized: "Restaurang"), colorName: "warning", symbolName: "fork.knife", sortOrder: 4),
        TransactionCategory(id: "travel", name: String(localized: "Resor"), colorName: "secondary", symbolName: "airplane", sortOrder: 5),
        TransactionCategory(id: "shopping", name: String(localized: "Shopping"), colorName: "primary", symbolName: "bag", sortOrder: 6),
        TransactionCategory(id: "bills", name: String(localized: "Räkningar"), colorName: "info", symbolName: "doc.text", sortOrder: 7),
        TransactionCategory(id: "other", name: String(localized: "Övrigt"), colorName: "neutral", symbolName: "ellipsis.circle", requiresNote: true, sortOrder: 8),
    ] }
}
