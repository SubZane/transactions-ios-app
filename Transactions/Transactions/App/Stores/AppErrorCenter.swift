import CloudKit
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
        messages.append("\(action): \(Self.explanation(for: error))")
    }

    func dismissCurrent() {
        if !messages.isEmpty { messages.removeFirst() }
    }

    /// Plain words for the errors people actually meet (no network, not signed in, iCloud full), instead of
    /// CloudKit's technical descriptions. Anything else keeps the system's description.
    nonisolated static func explanation(for error: Error) -> String {
        if let error = error as? CKError {
            switch error.code {
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
                return String(localized: "Ingen kontakt med iCloud just nu. Försök igen om en stund.")
            case .notAuthenticated:
                return String(localized: "Du är inte inloggad på iCloud. Logga in i inställningarna på telefonen.")
            case .quotaExceeded:
                return String(localized: "iCloud är fullt. Frigör utrymme eller uppgradera lagringen.")
            case .permissionFailure, .participantMayNeedVerification:
                return String(localized: "Du har inte behörighet. Be den som delar hushållet att bjuda in dig igen.")
            case .unknownItem, .zoneNotFound:
                return String(localized: "Hushållet finns inte längre i iCloud.")
            default:
                break
            }
        }
        if let error = error as? URLError, [.notConnectedToInternet, .networkConnectionLost, .timedOut].contains(error.code) {
            return String(localized: "Ingen internetanslutning.")
        }
        return error.localizedDescription
    }
}
