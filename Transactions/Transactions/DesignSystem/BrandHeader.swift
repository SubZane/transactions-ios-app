import SwiftUI

/// The green header with one big number (docs/DESIGN.md, "Header med våg"). The gradient reaches up under the
/// status bar and ends in the pinned bar's dark green, which carries the wave (`TransactionFeed`).
struct BrandHeader<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: Theme.Spacing.m) {
            content
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        // The pinned bar follows right after; its reach above itself only shows once it's pinned.
        .padding(.bottom, Theme.Spacing.m)
        .foregroundStyle(.white)
        .background {
            // Solid dark green at the bottom, where the pinned bar continues it.
            LinearGradient(
                stops: [.init(color: Theme.Colors.brand, location: 0), .init(color: Theme.Colors.brandDeep, location: 0.8)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea(edges: .top)
        }
    }
}

/// A gentle wave as the lower edge of a green area, higher on the left, like the concept.
nonisolated struct WaveShape: Shape {
    /// The pinned bar's wave.
    static let pinnedDepth: CGFloat = 22

    var depth: CGFloat = 36

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let bottom = rect.maxY
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
        path.addCurve(
            to: CGPoint(x: rect.minX, y: bottom - depth),
            control1: CGPoint(x: rect.width * 0.55, y: bottom + depth * 0.2),
            control2: CGPoint(x: rect.width * 0.35, y: bottom - depth * 1.4)
        )
        path.closeSubpath()
        return path
    }
}

/// The big number in the header: rounded, monospaced digits so it doesn't jump when it changes.
struct HeaderAmount: View {
    @Environment(\.currencyCode) private var currencyCode
    let caption: LocalizedStringKey
    let amount: Int
    var subtitle: String?

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.8))
            Text(Formatters.amount(amount, currencyCode: currencyCode))
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(amount)))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ScrollView {
        BrandHeader {
            HeaderAmount(caption: "Skillnad", amount: 1_250, subtitle: "Andreas ligger före")
        }
    }
    .background(Theme.Colors.background)
}
