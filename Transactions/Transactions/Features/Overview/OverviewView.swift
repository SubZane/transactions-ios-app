import SwiftUI

/// Everyone's transactions and how far apart the two people are (the web app's `TransactionsPage`).
struct OverviewView: View {
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(MemberStore.self) private var memberStore
    @Environment(AppDependencies.self) private var dependencies
    @State private var query = TransactionQuery()
    @State private var editor: EditorRoute?

    var body: some View {
        let balance = BalanceCalculator.balance(of: transactionStore.transactions, members: memberStore.members)
        NavigationStack {
            TransactionFeed(transactions: transactionStore.transactions, query: $query, onSelect: { editor = .edit($0) }) {
                BrandHeader {
                    headerAmount(balance)
                    PillButton(title: "Lägg till") { editor = .new }
                    if !balance.members.isEmpty {
                        HStack(alignment: .top, spacing: Theme.Spacing.m) {
                            ForEach(balance.members) { MemberBalanceCard(balance: $0) }
                        }
                        .padding(.top, Theme.Spacing.s)
                    }
                }
            } pinnedTop: {
                ForEach(dependencies.claimablePlaceholders) { placeholder in
                    ClaimPlaceholderBanner(placeholder: placeholder)
                }
                BalanceBar(balance: balance)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Lägg till", systemImage: "plus") { editor = .new }
                }
            }
            .sheet(item: $editor) { TransactionEditor(route: $0) }
        }
    }

    /// The gap between the two people; with only one person, their net.
    @ViewBuilder
    private func headerAmount(_ balance: HouseholdBalance) -> some View {
        if balance.pair != nil {
            HeaderAmount(caption: "Skillnad", amount: balance.difference, subtitle: leaderText(balance))
        } else {
            HeaderAmount(
                caption: "Netto", amount: balance.members.first?.net ?? 0,
                subtitle: dependencies.role == .owner
                    ? String(localized: "Bjud in din partner under Inställningar")
                    : String(localized: "Hämtar hushållet…")
            )
        }
    }

    private func leaderText(_ balance: HouseholdBalance) -> String {
        if let leader = balance.leader {
            String(localized: "\(leader.member.displayName) ligger före")
        } else {
            String(localized: "Ni är jämna")
        }
    }
}

/// Shown to the partner after joining when the owner imported the web app's data: "Är du Kim från webbappen?"
/// (docs/PLAN.md, chapter 6).
private struct ClaimPlaceholderBanner: View {
    let placeholder: Member
    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Är du \(placeholder.displayName) från webbappen?")
                .font(.subheadline.weight(.semibold))
            Text("Då kopplas dina gamla transaktioner till dig.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("Ja, det är jag") { Task { await dependencies.claim(placeholder) } }
                    .buttonStyle(.borderedProminent)
                Button("Nej") { dependencies.dismissClaim(placeholder) }
                    .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.row))
    }
}

#Preview {
    OverviewView()
        .appEnvironment(.preview)
}
