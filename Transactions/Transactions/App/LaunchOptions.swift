import Foundation

#if DEBUG || STAGING
/// The launch arguments debug and staging builds understand, for screenshots and UI tests (docs/ANALYS.md, A6).
/// Each is read from `UserDefaults`, where `-name value` arguments land.
///
/// - `-exampleData YES`: fills the own household with example transactions.
/// - `-initialTab overview|mine|statistics|settings`: opens that tab.
/// - `-openEditor YES`: opens a new transaction at launch.
/// - `-scrolledToEnd YES`: opens the list scrolled to the end, with the bar pinned.
/// - `-importFile /path/to/file.csv`: opens the import with that file in Inställningar (the file picker can't be
///   driven from a script).
nonisolated enum LaunchOptions {
    static var exampleData: Bool { UserDefaults.standard.bool(forKey: "exampleData") }
    static var initialTab: String? { UserDefaults.standard.string(forKey: "initialTab") }
    static var openEditor: Bool { UserDefaults.standard.bool(forKey: "openEditor") }
    static var scrolledToEnd: Bool { UserDefaults.standard.bool(forKey: "scrolledToEnd") }
    static var importFile: String? { UserDefaults.standard.string(forKey: "importFile") }
}
#endif
