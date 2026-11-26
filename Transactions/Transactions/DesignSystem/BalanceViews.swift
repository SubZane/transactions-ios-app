import SwiftUI

/// One person's totals on the green header (the web app's `UserBalanceCard`).
struct MemberBalanceCard: View {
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
                Text(Formatters.kronor(balance.net))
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
            Text(Formatters.kronor(amount)).monospacedDigit()
        }
    }
}

/// How far apart the two people are (the web app's `BalanceBar`): each person's share of `abs(net)`.
struct BalanceBar: View {
    let balance: HouseholdBalance

    var body: some View {
        if let pair = balance.pair {
            let shares = balance.shares
            VStack(spacing: Theme.Spacing.s) {
                HStack {
                    Text(pair.first.member.displayName)
                    Spacer()
                    Text(balance.difference == 0 ? String(localized: "Lika") : String(localized: "\(Formatters.kronor(balance.difference)) isär"))
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(pair.second.member.displayName)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                GeometryReader { proxy in
                    HStack(spacing: 2) {
                        segment(share: shares.first, color: Theme.Colors.member(pair.first.member.colorIndex))
                            .frame(width: max(0, (proxy.size.width - 2) * shares.first))
                        segment(share: shares.second, color: Theme.Colors.member(pair.second.member.colorIndex))
                    }
                    .clipShape(.capsule)
                }
                .frame(height: 22)
                .animation(.smooth, value: shares.first)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText(pair: pair))
        }
    }

    private func segment(share: Double, color: Color) -> some View {
        Rectangle()
            .fill(color)
            .overlay {
                if share > 0.15 {
                    Text(share, format: .percent.precision(.fractionLength(0)))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.black.opacity(0.7))
                }
            }
    }

    private func accessibilityText(pair: (first: MemberBalance, second: MemberBalance)) -> String {
        if let leader = balance.leader {
            String(localized: "\(leader.member.displayName) ligger \(Formatters.kronor(balance.difference)) före")
        } else {
            String(localized: "\(pair.first.member.displayName) och \(pair.second.member.displayName) är jämna")
        }
    }
}

/// Totals for one person ("Mina"), on the green header.
struct TotalsRow: View {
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
            Text(Formatters.kronor(amount)).font(.headline).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(.white.opacity(0.14), in: .rect(cornerRadius: Theme.Radius.row))
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
    }
}
