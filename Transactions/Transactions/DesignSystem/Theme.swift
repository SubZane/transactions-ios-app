import SwiftUI
import UIKit

/// Design tokens from docs/DESIGN.md, chapter 2. Starting values measured from the concept; adjusted once they're
/// tried in the app.
enum Theme {
    enum Colors {
        /// Primary green: header top, selected states, buttons. Same as the asset catalog's `AccentColor`.
        static let brand = Color.accentColor
        /// Header gradient bottom and the wave.
        static let brandDeep = Color(red: 0x1A / 255, green: 0x46 / 255, blue: 0x2B / 255)
        /// Bars and rings in charts.
        static let brandChart = Color(red: 0x14 / 255, green: 0x62 / 255, blue: 0x38 / 255)
        /// Screen background under the header: warm sand, a warm near-black in dark mode (docs/DESIGN.md).
        static let background = adaptive(light: 0xF4EEE4, dark: 0x1C1A17)
        /// Cards, list rows and form rows: warm white, a warm dark grey in dark mode.
        static let surface = adaptive(light: 0xFFFCF7, dark: 0x2A2723)
        /// Warm wheat for controls on the dark green bar (the add button, an active filter, the selected day): it
        /// echoes the sand background and stands out on the green without the glare of white. Dark green on top.
        static let wheat = adaptive(light: 0xE9D7AE, dark: 0xD8C397)
        /// Search field, chart tracks and dividers: beige.
        static let track = adaptive(light: 0xEAE2D5, dark: 0x3A3631)
        /// Text inks as concrete colours, for places where a hierarchical style would pick up the tint (chart axes).
        static let primaryText = Color(uiColor: .label)
        static let secondaryText = Color(uiColor: .secondaryLabel)
        /// Expenses count in your favour: green, with "+". Withdrawals count against: red, with "−".
        static let expense = Color.green
        static let withdrawal = Color.red

        /// Member colours: amber and aqua, the web app's identities stepped so they pass the dataviz checks
        /// (lightness band, colour-blind separation) on both surfaces. Light: #f2a600, #00b894. Dark: #d28e05, #00a888.
        static let members: [Color] = [
            adaptive(light: 0xF2A600, dark: 0xD28E05),
            adaptive(light: 0x00B894, dark: 0x00A888),
        ]

        /// Nonisolated: SwiftUI resolves the colour on its render thread too, e.g. while the day strip animates a
        /// selection. A main-actor closure (the module's default isolation) traps there in Swift 6.
        nonisolated static func adaptive(light: UInt32, dark: UInt32) -> Color {
            Color(uiColor: UIColor { @Sendable traits in
                let hex = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(
                    red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1
                )
            })
        }

        static func member(_ index: Int) -> Color {
            members[((index % members.count) + members.count) % members.count]
        }

        /// Text on a member colour: dark green on amber, where white is hard to read (2.8:1 against 3.9:1), and
        /// white on aqua.
        static func onMember(_ index: Int) -> Color {
            ((index % members.count) + members.count) % members.count == 0 ? brandDeep : .white
        }

        /// What VoiceOver says for a category colour.
        static func categoryColorName(_ name: String) -> String {
            switch name {
            case "primary": String(localized: "Grön")
            case "secondary": String(localized: "Lila")
            case "accent": String(localized: "Turkos")
            case "info": String(localized: "Blå")
            case "success": String(localized: "Ljusgrön")
            case "warning": String(localized: "Orange")
            case "error": String(localized: "Röd")
            default: String(localized: "Grå")
            }
        }

        /// The web app's palette names ("primary", "info" …) for categories.
        static func category(_ name: String) -> Color {
            switch name {
            case "primary": brand
            case "secondary": .purple
            case "accent": .teal
            case "info": .blue
            case "success": .green
            case "warning": .orange
            case "error": .red
            default: .gray
            }
        }
    }

    /// 4-point scale.
    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let card: CGFloat = 16
        static let row: CGFloat = 12
    }
}

extension View {
    /// The warm background behind a `Form` or `List`, instead of the system's cool grey. Rows get the surface
    /// colour through `warmRows()`.
    func warmGroupedBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.Colors.background)
    }

    /// Warm row backgrounds for the rows (or sections) it's applied to.
    func warmRows() -> some View {
        listRowBackground(Theme.Colors.surface)
    }
}
