import SwiftUI

@main
struct TransactionsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var launch = Launch.start()

    var body: some Scene {
        WindowGroup {
            switch launch {
            case .ready(let dependencies):
                RootView()
                    .appEnvironment(dependencies)
            case .failed(let message):
                DatabaseErrorView(message: message) { launch = Launch.start() }
            }
        }
    }
}

/// Opening the database. A failure shows an error screen with "Försök igen" instead of crashing; the file is
/// never touched (as in Reseppi).
enum Launch {
    case ready(AppDependencies)
    case failed(String)

    static func start() -> Launch {
        // Unit tests run inside the app: keep them away from the real database.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return .ready(.inMemory())
        }
        do {
            return .ready(try .live())
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
