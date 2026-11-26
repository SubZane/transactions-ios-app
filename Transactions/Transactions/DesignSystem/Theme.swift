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
        static let expense = Color.red
        static let withdrawal = Color.green

        /// Member colours, as in the web app: amber, teal.
        static let members: [Color] = [
            Color(red: 0xFB / 255, green: 0xBF / 255, blue: 0x24 / 255),
            Color(red: 0x2D / 255, green: 0xD4 / 255, blue: 0xBF / 255),
        ]

        static func member(_ index: Int) -> Color {
            members[((index % members.count) + members.count) % members.count]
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
