import SwiftUI

@main
struct TransactionsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session = AppSession.shared

    var body: some Scene {
        WindowGroup {
            Group {
                switch session.launch {
                case .ready(let dependencies):
                    RootView()
                        .appEnvironment(dependencies)
                        // A new household gets a new view tree, so nothing shows the previous one's data.
                        .id(ObjectIdentifier(dependencies))
                case .failed(let message):
                    // The database file isn't touched, so "Försök igen" can still succeed.
                    DatabaseErrorView(message: message) { session.retry() }
                }
            }
            .environment(session)
            .householdPrompts(session)
        }
    }
}
