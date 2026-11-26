import Foundation
import Testing
import UIKit
@testable import Transactions

/// The most recent request wins; withdrawing it falls back to the one before, then to the system default.
@MainActor
@Suite("Status bar style")
struct StatusBarStyleTests {
    @Test func requestsStackAndFallBack() {
        // Its own instance: the test host app's screens make their own requests to the shared one.
        let controller = StatusBarStyleController()
        let overview = UUID()
        let joinScreen = UUID()
        controller.request(.lightContent, id: overview)
        #expect(controller.currentStyle == .lightContent)

        controller.request(.default, id: joinScreen)
        #expect(controller.currentStyle == .default)

        controller.withdraw(id: joinScreen)
        #expect(controller.currentStyle == .lightContent)

        // Switching tabs: the next screen may appear before the previous one disappears.
        let mine = UUID()
        controller.request(.lightContent, id: mine)
        controller.withdraw(id: overview)
        #expect(controller.currentStyle == .lightContent)

        controller.withdraw(id: mine)
        #expect(controller.currentStyle == .default)
    }
}
