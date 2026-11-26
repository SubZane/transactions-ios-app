import Foundation
import Observation

/// The people in the household, and which one is the user.
@Observable
final class MemberStore {
    /// By colour (amber first), as the balance shows them.
    private(set) var members: [Member] = []
    private(set) var byID: [UUID: Member] = [:]

    @ObservationIgnored private let repository: MemberRepository
    @ObservationIgnored private let errors: AppErrorCenter
    @ObservationIgnored private let userRecordName: String

    init(repository: MemberRepository, userRecordName: String, errors: AppErrorCenter) {
        self.repository = repository
        self.userRecordName = userRecordName
        self.errors = errors
    }

    /// The user's own member. `nil` only before the first load.
    var me: Member? { members.first { $0.userRecordName == userRecordName } }

    func load() async {
        do {
            members = try await repository.fetchAll()
            byID = Dictionary(members.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        } catch {
            errors.report(error, while: String(localized: "Kunde inte läsa personerna i hushållet"))
        }
    }

    @discardableResult
    func save(_ member: Member) async -> Bool {
        do {
            try await repository.save(member)
            await load()
            return true
        } catch {
            errors.report(error, while: String(localized: "Kunde inte spara"))
            return false
        }
    }

    /// Changes the user's own name. Empty names are ignored.
    @discardableResult
    func renameMe(to name: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var me, !trimmed.isEmpty else { return false }
        guard me.displayName != trimmed else { return true }
        me.displayName = trimmed
        return await save(me)
    }
}
