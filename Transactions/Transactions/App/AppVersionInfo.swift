import Foundation

/// The running app's version, shown at the bottom of Inställningar.
nonisolated enum AppVersionInfo {
    /// "1.0 (3)", with " · Debug" for Xcode debug builds and " · Staging" for Housebalance Staging,
    /// so neither looks like a store build (docs/STAGING.md).
    static var current: String {
        label(version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) + suffix
    }

    static var suffix: String {
        #if DEBUG
        " · Debug"
        #elseif STAGING
        " · Staging"
        #else
        ""
        #endif
    }

    static func label(version: String?, build: String?) -> String {
        "\(version ?? "?") (\(build ?? "?"))"
    }
}
