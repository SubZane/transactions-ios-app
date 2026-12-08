import Foundation
import Testing
@testable import Transactions

@Suite("App language")
struct AppLanguageTests {
    private let domain = "AppLanguageTests"

    private func freshDefaults() throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: domain))
        defaults.removePersistentDomain(forName: domain)
        return defaults
    }

    @Test func automaticWhenNothingIsStored() throws {
        let defaults = try freshDefaults()
        #expect(AppLanguage.current(in: defaults, domain: domain) == .automatic)
    }

    @Test func storesTheChoiceAsAppleLanguagesAndClearsItForAutomatic() throws {
        let defaults = try freshDefaults()
        AppLanguage.set(.english, in: defaults)
        #expect(defaults.persistentDomain(forName: domain)?["AppleLanguages"] as? [String] == ["en"])
        #expect(AppLanguage.current(in: defaults, domain: domain) == .english)

        AppLanguage.set(.swedish, in: defaults)
        #expect(AppLanguage.current(in: defaults, domain: domain) == .swedish)

        AppLanguage.set(.automatic, in: defaults)
        #expect(defaults.persistentDomain(forName: domain)?["AppleLanguages"] == nil)
        #expect(AppLanguage.current(in: defaults, domain: domain) == .automatic)
    }

    /// iOS's own per-app setting writes regional codes such as en-GB; a language the app lacks counts as automatic.
    @Test func readsWhatIOSSettingsWrites() throws {
        let defaults = try freshDefaults()
        defaults.set(["en-GB"], forKey: "AppleLanguages")
        #expect(AppLanguage.current(in: defaults, domain: domain) == .english)
        defaults.set(["sv-SE", "en"], forKey: "AppleLanguages")
        #expect(AppLanguage.current(in: defaults, domain: domain) == .swedish)
        defaults.set(["de"], forKey: "AppleLanguages")
        #expect(AppLanguage.current(in: defaults, domain: domain) == .automatic)
    }
}
