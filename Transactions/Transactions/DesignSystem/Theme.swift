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
        /// Screen background under the header.
        static let background = Color(uiColor: .systemGroupedBackground)
        /// Cards and lists.
        static let surface = Color(uiColor: .secondarySystemGroupedBackground)
        /// Chart tracks and dividers.
        static let track = Color(uiColor: .systemFill)
        /// Text inks as concrete colours, for places where a hierarchical style would pick up the tint (chart axes).
        static let primaryText = Color(uiColor: .label)
        static let secondaryText = Color(uiColor: .secondaryLabel)
        static let expense = Color.red
        static let withdrawal = Color.green

        /// Member colours: amber and aqua, the web app's identities stepped so they pass the dataviz checks
        /// (lightness band, colour-blind separation) on both surfaces. Light: #f2a600, #00b894. Dark: #d28e05, #00a888.
        static let members: [Color] = [
            adaptive(light: 0xF2A600, dark: 0xD28E05),
            adaptive(light: 0x00B894, dark: 0x00A888),
        ]

        private static func adaptive(light: UInt32, dark: UInt32) -> Color {
            Color(uiColor: UIColor { traits in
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
