import Foundation

/// The JSON `scripts/export_webapp.php` writes from the web app's database (docs/PLAN.md, chapter 6).
nonisolated struct WebAppExport: Decodable, Sendable {
    static let format = "housebalance-webapp-export"
    static let supportedVersion = 1

    struct User: Decodable, Hashable, Sendable, Identifiable {
        let id: Int
        let firstname: String
        let surname: String
    }

    struct Category: Decodable, Hashable, Sendable, Identifiable {
        let id: Int
        let name: String
        let type: String
        let color: String?
    }

    struct Transaction: Decodable, Hashable, Sendable {
        let id: Int
        let userID: Int
        let categoryID: Int?
        let type: String
        let amount: Int
        let description: String?
        let transactionDate: String
        let createdAt: String?

        enum CodingKeys: String, CodingKey {
            case id, type, amount, description
            case userID = "user_id"
            case categoryID = "category_id"
            case transactionDate = "transaction_date"
            case createdAt = "created_at"
        }
    }

    let format: String
    let version: Int
    let users: [User]
    let categories: [Category]
    let transactions: [Transaction]

    static func decode(_ data: Data) throws -> WebAppExport {
        let export: WebAppExport
        do {
            export = try JSONDecoder().decode(WebAppExport.self, from: data)
        } catch {
            throw WebAppImportError.unreadable
        }
        guard export.format == format else { throw WebAppImportError.unreadable }
        guard export.version <= supportedVersion else { throw WebAppImportError.newerVersion }
        return export
    }

    /// Per web user: the totals in the export, to compare with the app after the import.
    var totalsByUser: [Int: Totals] {
        transactions.reduce(into: [:]) { totals, transaction in
            var user = totals[transaction.userID] ?? Totals()
            if Self.isWithdrawal(transaction.type) {
                user.withdrawals += transaction.amount
            } else {
                user.expenses += transaction.amount
            }
            totals[transaction.userID] = user
        }
    }

    /// "deposit" is the web app's old name for a withdrawal; the export normalises it, older files may not.
    static func isWithdrawal(_ type: String) -> Bool { type == "withdrawal" || type == "deposit" }
}

nonisolated enum WebAppImportError: LocalizedError, Equatable {
    case unreadable
    case newerVersion

    var errorDescription: String? {
        switch self {
        case .unreadable: String(localized: "Filen är inte en export från webbappen.")
        case .newerVersion: String(localized: "Filen kommer från en nyare version av exportskriptet. Uppdatera appen.")
        }
    }
}

/// What the owner chose on the import screen.
nonisolated struct WebAppImportOptions: Hashable, Sendable {
    enum Target: Hashable, Sendable {
        /// The user's own member.
        case me
        /// A placeholder for the partner, which they claim when they join (docs/PLAN.md, chapter 6).
        case partner
        /// Not imported.
        case skip
    }

    var targets: [Int: Target] = [:]
    /// Web categories whose transactions become withdrawals instead (e.g. "Deposit", docs/PLAN.md chapter 9).
    var categoriesAsWithdrawals: Set<Int> = []

    /// The user whose first name matches the owner's becomes "me"; everyone else becomes the partner.
    static func suggested(for export: WebAppExport, myName: String) -> WebAppImportOptions {
        let mine = export.users.first { $0.firstname.compare(myName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            ?? export.users.first
        var options = WebAppImportOptions()
        for user in export.users {
            options.targets[user.id] = user.id == mine?.id ? .me : .partner
        }
        return options
    }
}

/// The rows to save: new categories and placeholders, and every transaction (new or updated).
nonisolated struct WebAppImportPlan: Hashable, Sendable {
    var categories: [TransactionCategory] = []
    var members: [Member] = []
    var transactions: [Transaction] = []
    /// Transactions left out: a skipped user, or a date that can't be read.
    var skipped = 0
}

/// Turns an export into rows for the household. Pure, so it's tested without a database. Running it again on the
/// same file changes nothing: everything is matched by the web app's ids (`legacyID`).
nonisolated enum WebAppImporter {
    static func plan(
        _ export: WebAppExport, options: WebAppImportOptions, me: Member,
        existingCategories: [TransactionCategory], existingMembers: [Member], existingTransactions: [Transaction]
    ) -> WebAppImportPlan {
        var plan = WebAppImportPlan()

        // Categories: the web app's names map to the built-in ones; others are created with a stable id.
        var categoryIDs: [Int: String] = [:]
        var nextSortOrder = (existingCategories.map(\.sortOrder).max() ?? 0) + 1
        for category in export.categories where !options.categoriesAsWithdrawals.contains(category.id) {
            if let builtIn = BuiltInCategories.legacyNames[category.name] {
                categoryIDs[category.id] = builtIn
            } else if let existing = existingCategories.first(where: { $0.legacyID == category.id }) {
                categoryIDs[category.id] = existing.id
            } else {
                let created = TransactionCategory(
                    id: "legacy-\(category.id)", name: category.name, colorName: category.color ?? "neutral",
                    symbolName: "tag", sortOrder: nextSortOrder, legacyID: category.id
                )
                nextSortOrder += 1
                plan.categories.append(created)
                categoryIDs[category.id] = created.id
            }
        }

        // People: the owner, or the partner's placeholder (reused when the import runs again).
        var memberIDs: [Int: UUID] = [:]
        var usedColors = Set(existingMembers.map(\.colorIndex))
        for user in export.users {
            switch options.targets[user.id] ?? .skip {
            case .me:
                memberIDs[user.id] = me.id
            case .partner:
                if let existing = existingMembers.first(where: { $0.legacyUserID == user.id && $0.id != me.id }) {
                    memberIDs[user.id] = existing.id
                } else {
                    let color = (0...).first { !usedColors.contains($0) } ?? 1
                    usedColors.insert(color)
                    let placeholder = Member(displayName: user.firstname, colorIndex: color, legacyUserID: user.id)
                    plan.members.append(placeholder)
                    memberIDs[user.id] = placeholder.id
                }
            case .skip:
                break
            }
        }

        // Transactions: an earlier import's row keeps its id, so it's updated instead of duplicated.
        let existingByLegacyID = Dictionary(
            existingTransactions.compactMap { transaction in transaction.legacyID.map { ($0, transaction) } },
            uniquingKeysWith: { first, _ in first }
        )
        for row in export.transactions {
            guard let memberID = memberIDs[row.userID], let day = Day(string: row.transactionDate) else {
                plan.skipped += 1
                continue
            }
            let becomesWithdrawal = WebAppExport.isWithdrawal(row.type)
                || row.categoryID.map(options.categoriesAsWithdrawals.contains) == true
            var transaction = existingByLegacyID[row.id] ?? Transaction(
                kind: .expense, amount: row.amount, createdAt: createdAt(row.createdAt) ?? day.date() ?? .now, legacyID: row.id
            )
            transaction.kind = becomesWithdrawal ? .withdrawal : .expense
            transaction.amount = row.amount
            transaction.note = row.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            transaction.day = day
            transaction.memberID = memberID
            transaction.categoryID = becomesWithdrawal ? nil : row.categoryID.flatMap { categoryIDs[$0] }
            plan.transactions.append(transaction)
        }
        return plan
    }

    /// The web app's `datetime('now')`: "2025-11-19 12:38:18", in UTC.
    static func createdAt(_ text: String?) -> Date? {
        guard let text else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: text)
    }
}
