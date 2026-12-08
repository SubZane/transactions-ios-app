import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// The household's transactions as CSV, for a spreadsheet (docs/PLAN.md, chapter 7). Semicolons and a UTF-8 byte
/// order mark, so Excel and Numbers with Swedish settings open it in columns with å, ä and ö intact.
nonisolated enum CSVExport {
    static var header: [String] {
        [String(localized: "Datum"), String(localized: "Typ"), String(localized: "Belopp"),
         String(localized: "Kategori"), String(localized: "Beskrivning"), String(localized: "Person")]
    }

    static func csv(_ transactions: [Transaction], categories: [String: TransactionCategory], members: [UUID: Member]) -> String {
        let sorted = transactions.sorted { $0.day != $1.day ? $0.day < $1.day : $0.createdAt < $1.createdAt }
        var lines = [line(header)]
        for transaction in sorted {
            let kind = transaction.kind.displayName
            let category = transaction.categoryID.flatMap { categories[$0]?.displayName } ?? ""
            let member = transaction.memberID.flatMap { members[$0]?.displayName } ?? ""
            lines.append(line([transaction.day.string, kind, String(transaction.amount), category, transaction.note, member]))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func line(_ fields: [String]) -> String {
        fields.map(field).joined(separator: ";")
    }

    static func data(_ transactions: [Transaction], categories: [String: TransactionCategory], members: [UUID: Member]) -> Data {
        Data([0xEF, 0xBB, 0xBF]) + Data(csv(transactions, categories: categories, members: members).utf8)
    }

    /// Quoted when it contains a separator, a quote or a line break; quotes are doubled. A leading =, +, - or @
    /// gets an apostrophe, so a spreadsheet never runs a note as a formula.
    static func field(_ value: String) -> String {
        var value = value
        if let first = value.first, "=+-@".contains(first) { value = "'" + value }
        guard value.contains(where: { ";\"\n\r".contains($0) }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// What the export button shares: a CSV file named after today's date. The file is only built when the user
/// actually shares it, not each time the settings screen is drawn (docs/ANALYS.md, P2).
nonisolated struct CSVFile: Transferable {
    let transactions: [Transaction]
    let categories: [String: TransactionCategory]
    let members: [UUID: Member]
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { file in
            CSVExport.data(file.transactions, categories: file.categories, members: file.members)
        }
        .suggestedFileName { $0.name }
    }
}
