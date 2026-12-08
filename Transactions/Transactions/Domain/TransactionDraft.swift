import Foundation

/// What the editor holds while the user types. Validated and turned into a `Transaction` on save.
/// The rules are the web app's (`AddTransactionPage` and `validation.ts`, docs/PLAN.md, chapter 2).
nonisolated struct TransactionDraft: Hashable, Sendable {
    var kind: TransactionKind = .expense
    var amountText = ""
    var categoryID: String?
    var note = ""
    var day: Day = .today

    init(kind: TransactionKind = .expense, amountText: String = "", categoryID: String? = nil, note: String = "", day: Day = .today) {
        self.kind = kind
        self.amountText = amountText
        self.categoryID = categoryID
        self.note = note
        self.day = day
    }

    init(_ transaction: Transaction) {
        self.init(
            kind: transaction.kind, amountText: String(transaction.amount), categoryID: transaction.categoryID,
            note: transaction.note, day: transaction.day
        )
    }

    /// Whole kronor. Spaces (also the thin ones a formatter adds) are ignored; decimals aren't allowed.
    var amount: Int? {
        let digits = amountText.filter { !$0.isWhitespace }
        return Int(digits)
    }

    var trimmedNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The problems, in the order the form shows its fields. Empty when the draft can be saved.
    func validationErrors(categories: [String: TransactionCategory]) -> [TransactionValidationError] {
        var errors: [TransactionValidationError] = []
        if amountText.allSatisfy(\.isWhitespace) {
            errors.append(.amountMissing)
        } else if let amount {
            if amount < Transaction.minimumAmount { errors.append(.amountTooSmall) }
            if amount > Transaction.maximumAmount { errors.append(.amountTooLarge) }
        } else if amountText.filter({ !$0.isWhitespace }).allSatisfy(\.isASCIIDigitCharacter) {
            // Only digits, but too many for an Int.
            errors.append(.amountTooLarge)
        } else {
            errors.append(.amountInvalid)
        }
        if kind == .expense {
            if let categoryID, let category = categories[categoryID] {
                if category.requiresNote && trimmedNote.isEmpty {
                    errors.append(.noteRequired(categoryName: category.displayName))
                }
            } else {
                errors.append(.categoryMissing)
            }
        }
        return errors
    }

    /// The transaction to save. A new one gets `memberID`; an edited one keeps its id, member, creation date and
    /// import id. Withdrawals never have a category.
    func transaction(editing original: Transaction?, memberID: UUID?) -> Transaction? {
        guard let amount else { return nil }
        var transaction = original ?? Transaction(kind: kind, amount: amount, memberID: memberID)
        transaction.kind = kind
        transaction.amount = amount
        transaction.categoryID = kind == .expense ? categoryID : nil
        transaction.note = trimmedNote
        transaction.day = day
        return transaction
    }
}

nonisolated enum TransactionValidationError: Error, Hashable, Sendable {
    case amountMissing
    case amountInvalid
    case amountTooSmall
    case amountTooLarge
    case categoryMissing
    case noteRequired(categoryName: String)

    /// - Parameter currencyCode: the household's, for the limits.
    func message(currencyCode: String) -> String {
        switch self {
        case .amountMissing: String(localized: "Ange ett belopp.")
        case .amountInvalid: String(localized: "Beloppet ska vara ett heltal.")
        case .amountTooSmall: String(localized: "Beloppet måste vara minst \(Formatters.amount(Transaction.minimumAmount, currencyCode: currencyCode)).")
        case .amountTooLarge: String(localized: "Beloppet får vara högst \(Formatters.amount(Transaction.maximumAmount, currencyCode: currencyCode)).")
        case .categoryMissing: String(localized: "Välj en kategori för utgiften.")
        case .noteRequired(let name): String(localized: "Lägg till en beskrivning när kategorin är \(name).")
        }
    }
}

nonisolated private extension Character {
    var isASCIIDigitCharacter: Bool { isASCII && isNumber }
}
