import Foundation

/// Reads the file `CSVExport` writes, so transactions can be exported and imported again (Inställningar).
///
/// Columns are found by their header, in Swedish or English and in any order, so a file opened and saved again in
/// Numbers or Excel still reads. The separator is whatever the header uses: a spreadsheet may save with commas.
nonisolated enum CSVImport {
    /// One readable row of the file.
    struct Row: Hashable, Sendable {
        /// The row's number in the file; the header is 1.
        let line: Int
        let day: Day
        let kind: TransactionKind
        let amount: Int
        let category: String
        let note: String
        let person: String
    }

    struct Parsed: Hashable, Sendable {
        var rows: [Row] = []
        /// Rows that couldn't be read (a missing date, an unknown type, an amount that isn't whole and in range).
        var invalidLines: [Int] = []
    }

    enum Column: CaseIterable, Sendable {
        case date, type, amount, category, description, person

        /// The header in Swedish, in English and in the current language (what `CSVExport` writes).
        var names: Set<String> {
            let names: [String] = switch self {
            case .date: ["Datum", "Date", String(localized: "Datum")]
            case .type: ["Typ", "Type", String(localized: "Typ")]
            case .amount: ["Belopp", "Amount", String(localized: "Belopp")]
            case .category: ["Kategori", "Category", String(localized: "Kategori")]
            case .description: ["Beskrivning", "Description", String(localized: "Beskrivning")]
            case .person: ["Person", String(localized: "Person")]
            }
            return Set(names.map(CSVImport.normalized))
        }

        /// The file reads without the others: an empty category, note or person.
        var isRequired: Bool { [.date, .type, .amount].contains(self) }
    }

    static func parse(_ data: Data) throws -> Parsed {
        var bytes = data
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        // Excel without "UTF-8" in the save dialog writes Windows-1252.
        guard let text = String(data: bytes, encoding: .utf8) ?? String(data: bytes, encoding: .windowsCP1252),
              let headerLine = text.split(whereSeparator: \.isNewline).first else {
            throw CSVImportError.unreadable
        }
        let records = records(in: text, separator: separator(in: String(headerLine)))
        guard let header = records.first else { throw CSVImportError.unreadable }

        var columns: [Column: Int] = [:]
        for (index, name) in header.enumerated() {
            let name = normalized(name)
            if let column = Column.allCases.first(where: { $0.names.contains(name) }), columns[column] == nil {
                columns[column] = index
            }
        }
        let missing = Column.allCases.filter { $0.isRequired && columns[$0] == nil }
        guard missing.isEmpty else { throw CSVImportError.notAnExport }

        var parsed = Parsed()
        for (index, record) in records.enumerated().dropFirst() {
            if record.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            func value(_ column: Column) -> String {
                guard let index = columns[column], index < record.count else { return "" }
                return unescaped(record[index]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let day = Day(string: value(.date)), let kind = kind(value(.type)), let amount = amount(value(.amount)) else {
                parsed.invalidLines.append(index + 1)
                continue
            }
            parsed.rows.append(Row(
                line: index + 1, day: day, kind: kind, amount: amount,
                category: value(.category), note: value(.description), person: value(.person)
            ))
        }
        return parsed
    }

    /// The one of ; , and tab that the header uses most (outside quotes).
    static func separator(in headerLine: String) -> Character {
        var counts: [Character: Int] = [";": 0, ",": 0, "\t": 0]
        var inQuotes = false
        for character in headerLine {
            if character == "\"" { inQuotes.toggle() } else if !inQuotes, counts[character] != nil { counts[character]! += 1 }
        }
        return counts.max { $0.value != $1.value ? $0.value < $1.value : $0.key != ";" }?.key ?? ";"
    }

    /// The file's records and their fields. Quoted fields may hold the separator, line breaks and doubled quotes.
    static func records(in text: String, separator: Character) -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var field = ""
        var inQuotes = false
        var characters = Array(text)[...]
        while let character = characters.popFirst() {
            if inQuotes {
                if character == "\"" {
                    if characters.first == "\"" { field.append("\""); characters.removeFirst() } else { inQuotes = false }
                } else {
                    field.append(character)
                }
            } else if character == "\"" {
                inQuotes = true
            } else if character == separator {
                record.append(field)
                field = ""
            } else if character.isNewline {
                // "\r\n" is one Character in Swift, so a Windows line ending ends one record, not two.
                record.append(field)
                records.append(record)
                record = []
                field = ""
            } else {
                field.append(character)
            }
        }
        if !field.isEmpty || !record.isEmpty {
            record.append(field)
            records.append(record)
        }
        return records
    }

    /// Undoes `CSVExport.field`'s apostrophe before =, +, - and @.
    static func unescaped(_ value: String) -> String {
        guard value.hasPrefix("'"), let second = value.dropFirst().first, "=+-@".contains(second) else { return value }
        return String(value.dropFirst())
    }

    static func kind(_ value: String) -> TransactionKind? {
        let value = normalized(value)
        for kind in TransactionKind.allCases {
            let names: [String] = switch kind {
            case .expense: ["Utgift", "Expense", kind.rawValue, kind.displayName]
            case .withdrawal: ["Uttag", "Withdrawal", kind.rawValue, kind.displayName]
            }
            if names.map(normalized).contains(value) { return kind }
        }
        return nil
    }

    /// Whole kronor within the app's limits. Spaces between thousands and zero decimals ("1 254,00") are fine.
    static func amount(_ value: String) -> Int? {
        var digits = value.filter { !$0.isWhitespace }
        for decimals in [",00", ".00", ",0", ".0"] where digits.hasSuffix(decimals) {
            digits.removeLast(decimals.count)
            break
        }
        guard let amount = Int(digits), (Transaction.minimumAmount...Transaction.maximumAmount).contains(amount) else {
            return nil
        }
        return amount
    }

    /// For comparing names: trimmed, case and diacritics ignored.
    static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

nonisolated enum CSVImportError: LocalizedError, Equatable {
    case unreadable
    case notAnExport

    var errorDescription: String? {
        switch self {
        case .unreadable: String(localized: "Filen gick inte att läsa.")
        case .notAnExport: String(localized: "Filen saknar kolumnerna Datum, Typ och Belopp. Importera en fil i samma format som exporten.")
        }
    }
}

/// What an import will do, shown before anything is saved.
nonisolated struct CSVImportPlan: Hashable, Sendable {
    /// New transactions to save.
    var transactions: [Transaction] = []
    /// Rows that match a transaction already in the household. Left out.
    var duplicates = 0
    var invalidLines: [Int] = []
    /// Names in the person column that match no one in the household, with how many rows each.
    var unknownPeople: [String: Int] = [:]
    /// Rows for someone else in the household: only they add their transactions.
    var notAllowed = 0
    /// Category names that match no category. Those expenses come in without a category.
    var unknownCategories: Set<String> = []
}

/// Turns the file's rows into new transactions. Pure, so it's tested without a database.
nonisolated enum CSVImporter {
    /// What makes two transactions the same for the duplicate check: everything the file holds.
    struct Key: Hashable {
        let day: Day
        let kind: TransactionKind
        let amount: Int
        let note: String
        let memberID: UUID?
        let categoryID: String?

        init(_ transaction: Transaction) {
            day = transaction.day
            kind = transaction.kind
            amount = transaction.amount
            note = CSVImport.normalized(transaction.note)
            memberID = transaction.memberID
            categoryID = transaction.kind == .expense ? transaction.categoryID : nil
        }
    }

    /// - Parameters:
    ///   - me: the user. A row without a person is theirs.
    ///   - existing: the household's transactions. Each one cancels one equal row in the file, so a file imported
    ///     twice adds nothing the second time, while two equal purchases on the same day in a new file both come in.
    static func plan(
        _ parsed: CSVImport.Parsed, me: Member?, members: [Member], categories: [TransactionCategory],
        existing: [Transaction], policy: HouseholdPolicy, now: Date = .now
    ) -> CSVImportPlan {
        var plan = CSVImportPlan(invalidLines: parsed.invalidLines)
        let membersByID = Dictionary(members.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var remaining = existing.reduce(into: [Key: Int]()) { $0[Key($1), default: 0] += 1 }

        for (index, row) in parsed.rows.enumerated() {
            let memberID: UUID?
            if row.person.isEmpty {
                memberID = me?.id
            } else if let member = member(named: row.person, me: me, members: members) {
                memberID = member.id
            } else {
                plan.unknownPeople[row.person, default: 0] += 1
                continue
            }

            var categoryID: String?
            if row.kind == .expense, !row.category.isEmpty {
                let name = CSVImport.normalized(row.category)
                categoryID = (categories.first { CSVImport.normalized($0.name) == name && !$0.isArchived }
                    ?? categories.first { CSVImport.normalized($0.name) == name })?.id
                if categoryID == nil { plan.unknownCategories.insert(row.category) }
            }

            let transaction = Transaction(
                kind: row.kind, amount: row.amount, note: row.note, day: row.day, memberID: memberID,
                categoryID: categoryID,
                // In the file's order within a day.
                createdAt: now.addingTimeInterval(Double(index) / 1000)
            )
            guard policy.canEdit(transaction, me: me, members: membersByID) else {
                plan.notAllowed += 1
                continue
            }
            let key = Key(transaction)
            if let count = remaining[key], count > 0 {
                remaining[key] = count - 1
                plan.duplicates += 1
                continue
            }
            plan.transactions.append(transaction)
        }
        return plan
    }

    /// The user first when their name matches, so a partner with the same name never takes their rows.
    private static func member(named name: String, me: Member?, members: [Member]) -> Member? {
        let name = CSVImport.normalized(name)
        if let me, CSVImport.normalized(me.displayName) == name { return me }
        return members.first { CSVImport.normalized($0.displayName) == name }
    }
}
