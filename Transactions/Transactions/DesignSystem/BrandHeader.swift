import SwiftUI

/// The green header with one big number (docs/DESIGN.md, "Header med våg"). The gradient reaches up under the
/// status bar and ends in a soft wave.
struct BrandHeader<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: Theme.Spacing.m) {
            content
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.xxl + WaveShape.depth)
        .foregroundStyle(.white)
        .background {
            LinearGradient(colors: [Theme.Colors.brand, Theme.Colors.brandDeep], startPoint: .top, endPoint: .bottom)
                .clipShape(WaveShape())
                .ignoresSafeArea(edges: .top)
        }
    }
}

/// The header's lower edge: a gentle wave that's higher on the left, like the concept.
struct WaveShape: Shape {
    static let depth: CGFloat = 36

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let bottom = rect.maxY
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
        path.addCurve(
            to: CGPoint(x: rect.minX, y: bottom - Self.depth),
            control1: CGPoint(x: rect.width * 0.55, y: bottom + Self.depth * 0.2),
            control2: CGPoint(x: rect.width * 0.35, y: bottom - Self.depth * 1.4)
        )
        path.closeSubpath()
        return path
    }
}

/// The big number in the header: rounded, monospaced digits so it doesn't jump when it changes.
struct HeaderAmount: View {
    let caption: LocalizedStringKey
    let amount: Int
    var subtitle: String?

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.8))
            Text(Formatters.kronor(amount))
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

/// A capsule button on the green header ("+ Lägg till").
struct PillButton: View {
    let title: LocalizedStringKey
    var systemImage = "plus"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.s)
                .background(.white.opacity(0.22), in: .capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

#Preview {
    ScrollView {
        BrandHeader {
            HeaderAmount(caption: "Skillnad", amount: 1_250, subtitle: "Andreas ligger före")
            PillButton(title: "Lägg till") {}
        }
    }
    .background(Theme.Colors.background)
}
