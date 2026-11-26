import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// CloudKit's silent pushes tell the sync engine when the household's data changed. The engine handles them
    /// itself; the app only has to register. Household invitations (phase 4) arrive in a scene delegate.
    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }
}
