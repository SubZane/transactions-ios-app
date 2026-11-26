import Foundation
import Observation

/// Collects errors from the stores so the root view can present them, one at a time.
@Observable
final class AppErrorCenter {
    private(set) var messages: [String] = []

    /// The error being shown.
    var current: String? { messages.first }

    /// - Parameter action: what the app was doing, e.g. "Kunde inte spara transaktionen".
    func report(_ error: Error, while action: String) {
        messages.append("\(action): \(error.localizedDescription)")
    }

    func dismissCurrent() {
        if !messages.isEmpty { messages.removeFirst() }
    }
}
