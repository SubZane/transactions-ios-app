import Foundation
import Observation

/// The household's settings, today its currency. The owner's (docs/PLAN.md, 3.5): a participant sees the owner's
/// choice from iCloud and can't change it.
@Observable
final class HouseholdSettingsStore {
    private(set) var settings = HouseholdSettings()

    @ObservationIgnored private let repository: HouseholdSettingsRepository
    @ObservationIgnored private let errors: AppErrorCenter
    @ObservationIgnored private let policy: HouseholdPolicy

    init(repository: HouseholdSettingsRepository, policy: HouseholdPolicy, errors: AppErrorCenter) {
        self.repository = repository
        self.policy = policy
        self.errors = errors
    }

    var canManage: Bool { policy.canManageSettings }
    var currencyCode: String { settings.currencyCode }

    func load() async {
        do {
            // A participant waits for the owner's settings; until then the defaults apply.
            settings = try await repository.fetch() ?? HouseholdSettings()
            Formatters.currencyCode = settings.currencyCode
        } catch {
            errors.report(error, while: String(localized: "Kunde inte läsa hushållets inställningar"))
        }
    }

    /// Owner only. Changes how amounts are shown; nothing is converted.
    @discardableResult
    func setCurrency(_ code: String) async -> Bool {
        guard canManage, code != settings.currencyCode else { return canManage }
        var changed = settings
        changed.currencyCode = code
        do {
            try await repository.save(changed)
            await load()
            return true
        } catch {
            errors.report(error, while: String(localized: "Kunde inte spara valutan"))
            return false
        }
    }
}
