import SwiftUI
import UIKit

/// White status bar text over the green headers (Översikt, Mina, Välkommen), the system's default elsewhere.
///
/// SwiftUI has no status bar style API, and `toolbarColorScheme` has no effect with the Liquid Glass navigation bar.
/// So the style comes from a view controller in a transparent window above the app: the status bar follows the
/// topmost window's root view controller. The window lets every touch through and is hidden from VoiceOver.
///
/// Screens ask for a style while they're on screen; the most recent request wins, and with none the system default
/// applies (dark text in light mode, light text in dark mode).
@MainActor
final class StatusBarStyleController {
    static let shared = StatusBarStyleController()

    private var requests: [(id: UUID, style: UIStatusBarStyle)] = []
    private var window: PassthroughWindow?
    private let controller = StatusBarStyleViewController()

    /// The style that applies now, for tests.
    var currentStyle: UIStatusBarStyle { requests.last?.style ?? .default }

    func request(_ style: UIStatusBarStyle, id: UUID) {
        requests.removeAll { $0.id == id }
        requests.append((id, style))
        update()
    }

    func withdraw(id: UUID) {
        requests.removeAll { $0.id == id }
        update()
    }

    private func update() {
        installWindowIfNeeded()
        controller.style = currentStyle
        UIView.animate(withDuration: 0.2) { self.controller.setNeedsStatusBarAppearanceUpdate() }
    }

    private func installWindowIfNeeded() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let window = PassthroughWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.backgroundColor = .clear
        window.rootViewController = controller
        window.accessibilityElementsHidden = true
        // Shown, never made key: the app's own window keeps the keyboard and focus.
        window.isHidden = false
        self.window = window
    }
}

private final class StatusBarStyleViewController: UIViewController {
    var style: UIStatusBarStyle = .default

    override var preferredStatusBarStyle: UIStatusBarStyle { style }

    override func loadView() {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        self.view = view
    }
}

/// Lets every touch through to the app's window below.
private final class PassthroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

private struct StatusBarStyleModifier: ViewModifier {
    let style: UIStatusBarStyle
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { StatusBarStyleController.shared.request(style, id: id) }
            .onDisappear { StatusBarStyleController.shared.withdraw(id: id) }
    }
}

extension View {
    /// Asks for this status bar style while the view is on screen.
    func statusBarStyle(_ style: UIStatusBarStyle) -> some View {
        modifier(StatusBarStyleModifier(style: style))
    }
}
