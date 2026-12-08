import SwiftUI

/// One person's totals on the green header (the web app's `UserBalanceCard`).
struct MemberBalanceCard: View {
    @Environment(\.currencyCode) private var currencyCode
    let balance: MemberBalance

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                Circle()
                    .fill(Theme.Colors.member(balance.member.colorIndex))
                    .frame(width: 10, height: 10)
                Text(balance.member.displayName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("Netto")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
                Text(Formatters.amount(balance.net, currencyCode: currencyCode))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            VStack(spacing: 2) {
                row("Utgifter", balance.expenses)
                row("Uttag", balance.withdrawals)
            }
            .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(.white.opacity(0.14), in: .rect(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(.white.opacity(0.2)))
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
    }

    private func row(_ title: LocalizedStringKey, _ amount: Int) -> some View {
        HStack {
            Text(title).foregroundStyle(.white.opacity(0.75))
            Spacer()
            Text(Formatters.amount(amount, currencyCode: currencyCode)).monospacedDigit()
        }
    }
}

/// How evenly the two people have put in: one bar split in their colours, with each one's percentage. The goal is
/// 50/50 (`HouseholdBalance.percentages`). Made for the dark green pinned bar.
struct SplitBar: View {
    let percentages: (first: Int, second: Int)
    let firstColor: Color
    let secondColor: Color
    var firstTextColor: Color = .white
    var secondTextColor: Color = .white

    /// Narrower than this, a part has no room for its percentage and shows only its colour.
    private static let minimumLabelWidth: CGFloat = 44

    var body: some View {
        GeometryReader { proxy in
            let firstWidth = proxy.size.width * CGFloat(percentages.first) / 100
            HStack(spacing: 0) {
                part(percentages.first, color: firstColor, textColor: firstTextColor, width: firstWidth)
                part(percentages.second, color: secondColor, textColor: secondTextColor, width: proxy.size.width - firstWidth)
            }
            .clipShape(.capsule)
        }
        .animation(.smooth, value: percentages.first)
        .accessibilityHidden(true)
    }

    private func part(_ percent: Int, color: Color, textColor: Color, width: CGFloat) -> some View {
        color
            .frame(width: width)
            .overlay {
                if width >= Self.minimumLabelWidth {
                    Text(percent, format: .percent)
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(textColor)
                        .contentTransition(.numericText(value: Double(percent)))
                }
            }
    }
}

struct BalanceBar: View {
    @Environment(\.currencyCode) private var currencyCode
    let balance: HouseholdBalance

    var body: some View {
        if let pair = balance.pair {
            VStack(spacing: Theme.Spacing.s) {
                HStack {
                    Text(pair.first.member.displayName)
                    Spacer()
                    Text(balance.difference == 0 ? String(localized: "Lika") : String(localized: "\(Formatters.amount(balance.difference, currencyCode: currencyCode)) isär"))
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(pair.second.member.displayName)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                SplitBar(
                    percentages: balance.percentages,
                    firstColor: Theme.Colors.member(pair.first.member.colorIndex),
                    secondColor: Theme.Colors.member(pair.second.member.colorIndex),
                    firstTextColor: Theme.Colors.onMember(pair.first.member.colorIndex),
                    secondTextColor: Theme.Colors.onMember(pair.second.member.colorIndex)
                )
                .frame(height: 40)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText(pair: pair))
            .accessibilityValue(String(localized: "\(pair.first.member.displayName) \(balance.percentages.first) procent, \(pair.second.member.displayName) \(balance.percentages.second) procent"))
        }
    }

    private func accessibilityText(pair: (first: MemberBalance, second: MemberBalance)) -> String {
        if let leader = balance.leader {
            String(localized: "\(leader.member.displayName) ligger \(Formatters.amount(balance.difference, currencyCode: currencyCode)) före")
        } else {
            String(localized: "\(pair.first.member.displayName) och \(pair.second.member.displayName) är jämna")
        }
    }
}

/// Totals for one person ("Mina"), on the green header.
struct TotalsRow: View {
    @Environment(\.currencyCode) private var currencyCode
    let totals: Totals

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            tile("Utgifter", totals.expenses)
            tile("Uttag", totals.withdrawals)
        }
    }

    private func tile(_ title: LocalizedStringKey, _ amount: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.75))
            Text(Formatters.amount(amount, currencyCode: currencyCode)).font(.headline).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(.white.opacity(0.14), in: .rect(cornerRadius: Theme.Radius.row))
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
    }
}
