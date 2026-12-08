import Foundation
import Testing
@testable import Transactions

/// The tests run in the production app, so these pin the identities that Housebalance Staging replaces under
/// `STAGING` (docs/STAGING.md). A staging value leaking into production would point App Store users at the
/// wrong CloudKit container.
@Suite("Production identity")
struct ProductionIdentityTests {
    @Test func cloudKitContainerIsProduction() {
        #expect(CloudSyncEngine.containerIdentifier == "iCloud.com.lee-norman.transactions")
    }

    @Test func bundleIdentifierIsProduction() {
        #expect(Bundle.main.bundleIdentifier == "com.lee-norman.transactions")
    }

    @Test func displayNameIsProduction() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "Housebalance")
    }

    @Test func versionLabelHasNoStagingSuffix() {
        #expect(!AppVersionInfo.current.contains("Staging"))
        #expect(AppVersionInfo.label(version: "1.2", build: "7") == "1.2 (7)")
        #expect(AppVersionInfo.label(version: nil, build: nil) == "? (?)")
    }
}
