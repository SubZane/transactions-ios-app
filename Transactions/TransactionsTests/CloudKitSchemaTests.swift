import CloudKit
import Foundation
import Testing
@testable import Transactions

/// `cloudkit/schema.ckdb` (imported in CloudKit Console) must hold every field the app writes, with the right type,
/// or Production rejects the records. The records come from `RecordMapping` itself, so a new field without a schema
/// change fails here (docs/ANALYS.md, A3).
@Suite("CloudKit schema")
struct CloudKitSchemaTests {
    private final class BundleToken {}

    /// `TransactionsTests/schema.ckdb` is a symbolic link to `cloudkit/schema.ckdb`, so the schema is copied into the
    /// test bundle. Xcode Cloud runs the tests on a machine without the repository.
    private static func schemaURL() throws -> URL {
        try #require(Bundle(for: BundleToken.self).url(forResource: "schema", withExtension: "ckdb"),
                     "schema.ckdb is missing from the test bundle")
    }

    /// Record type → field → type, read from the schema file.
    private static func schema() throws -> [String: [String: String]] {
        let text = try String(contentsOf: schemaURL(), encoding: .utf8)
        var result: [String: [String: String]] = [:]
        var current: String?
        for line in text.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("RECORD TYPE ") {
                current = line.dropFirst("RECORD TYPE ".count).split(separator: " ").first.map(String.init)
                result[current!] = [:]
            } else if let type = current, line.hasPrefix("\"") {
                let parts = line.split(separator: " ", omittingEmptySubsequences: true)
                guard parts.count >= 2 else { continue }
                let name = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                result[type]?[name] = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: ","))
            } else if line.hasPrefix(");") {
                current = nil
            }
        }
        return result
    }

    /// One record of each type with every optional field filled in.
    private static func records() -> [CKRecord] {
        let zone = CKRecordZone.ID(zoneName: CloudZone.householdName)
        let member = Member(userRecordName: "_u", displayName: "Kim", colorIndex: 1, legacyUserID: 2)
        return [
            RecordMapping.record(
                for: Transaction(kind: .expense, amount: 100, note: "ICA", memberID: member.id, categoryID: "groceries", legacyID: 1),
                modifiedAt: .now, zoneID: zone, systemFields: nil),
            RecordMapping.record(
                for: TransactionCategory(id: "groceries", name: "Livsmedel", requiresNote: true, isArchived: true, sortOrder: 1, legacyID: 3),
                modifiedAt: .now, zoneID: zone, systemFields: nil),
            RecordMapping.record(for: member, modifiedAt: .now, zoneID: zone, systemFields: nil),
            RecordMapping.record(for: HouseholdSettings(), modifiedAt: .now, zoneID: zone, systemFields: nil),
        ]
    }

    private static func schemaType(of value: CKRecordValue) -> String? {
        switch value {
        case is String: "STRING"
        case is Date: "TIMESTAMP"
        case is NSNumber: "INT64" // Int and Bool; the app writes no Doubles.
        default: nil
        }
    }

    @Test func everyRecordTypeIsInTheSchema() throws {
        let schema = try Self.schema()
        for type in CloudRecordType.allCases {
            #expect(schema[type.rawValue] != nil, "\(type.rawValue) saknas i cloudkit/schema.ckdb")
        }
    }

    @Test func everyFieldTheAppWritesIsInTheSchemaWithItsType() throws {
        let schema = try Self.schema()
        for record in Self.records() {
            let fields = try #require(schema[record.recordType])
            for key in record.allKeys() {
                let value = try #require(record[key])
                #expect(fields[key] != nil, "\(record.recordType).\(key) saknas i cloudkit/schema.ckdb")
                #expect(fields[key] == Self.schemaType(of: value), "\(record.recordType).\(key) har fel typ i schemat")
            }
        }
    }
}
