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
                Text(Formatters.amount(balance.net))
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
            Text(Formatters.amount(amount)).monospacedDigit()
        }
    }
}

/// How far apart the two people are (the web app's `BalanceBar`): each person's share of `abs(net)`.
/// A tug of war: the middle is even, and a bar grows from the middle towards whoever is ahead, in their colour.
/// The further ahead, the longer (`HouseholdBalance.tilt`). Made for the dark green pinned bar.
struct TugOfWarBar: View {
    /// −1…1: towards the first member (left) or the second (right).
    let tilt: Double
    let firstColor: Color
    let secondColor: Color

    var body: some View {
        GeometryReader { proxy in
            let half = proxy.size.width / 2
            // Square root: a small lead is still clearly visible, and the ends still mean "all of it".
            let length = min(1, abs(tilt)).squareRoot() * half
            ZStack {
                Capsule().fill(.white.opacity(0.12))

                // The pull, from the middle towards the leader.
                Capsule()
                    .fill(tilt < 0 ? firstColor : secondColor)
                    .frame(width: length > 0 ? max(length, proxy.size.height) : 0)
                    .offset(x: tilt < 0 ? -max(length, proxy.size.height) / 2 : max(length, proxy.size.height) / 2)
                    .opacity(length > 0 ? 1 : 0)

                // The middle: even.
                Capsule()
                    .fill(.white)
                    .frame(width: 3, height: proxy.size.height + 6)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .animation(.smooth, value: tilt)
        .accessibilityHidden(true)
    }
}

struct BalanceBar: View {
    let balance: HouseholdBalance

    var body: some View {
        if let pair = balance.pair {
            VStack(spacing: Theme.Spacing.s) {
                HStack {
                    Text(pair.first.member.displayName)
                    Spacer()
                    Text(balance.difference == 0 ? String(localized: "Lika") : String(localized: "\(Formatters.amount(balance.difference)) isär"))
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(pair.second.member.displayName)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                TugOfWarBar(
                    tilt: balance.tilt,
                    firstColor: Theme.Colors.member(pair.first.member.colorIndex),
                    secondColor: Theme.Colors.member(pair.second.member.colorIndex)
                )
                .frame(height: 28)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText(pair: pair))
        }
    }

    private func accessibilityText(pair: (first: MemberBalance, second: MemberBalance)) -> String {
        if let leader = balance.leader {
            String(localized: "\(leader.member.displayName) ligger \(Formatters.amount(balance.difference)) före")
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
            Text(Formatters.amount(amount)).font(.headline).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(.white.opacity(0.14), in: .rect(cornerRadius: Theme.Radius.row))
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
    }
}
