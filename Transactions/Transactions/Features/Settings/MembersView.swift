import SwiftUI

/// Settings → Personer, owner only: everyone in the household, and merging two of them. A household ends up with
/// more than two people when an imported placeholder hasn't been claimed, or an earlier partner is still there;
/// the balance compares two (docs/ANALYS.md, B1).
struct MembersView: View {
    @Environment(MemberService.self) private var memberService
    @Environment(MemberStore.self) private var memberStore
    @Environment(TransactionStore.self) private var transactionStore
    @State private var merging: (source: Member, target: Member)?

    var body: some View {
        let counts = Dictionary(grouping: transactionStore.transactions.compactMap(\.memberID), by: { $0 }).mapValues(\.count)
        List {
            Group {
                Section {
                    ForEach(memberStore.members) { member in
                        row(member, count: counts[member.id] ?? 0)
                    }
                } footer: {
                    Text("Saldot jämför två personer. Finns det fler, till exempel en tidigare partner eller en person från webbappen som ingen har kopplat, slår du ihop dem här. Transaktionerna flyttas med.")
                }
            }
            .warmRows()
        }
        .warmGroupedBackground()
        .navigationTitle("Personer")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            mergeTitle, isPresented: Binding(get: { merging != nil }, set: { if !$0 { merging = nil } }),
            titleVisibility: .visible, presenting: merging
        ) { pair in
            Button("Slå ihop", role: .destructive) {
                Task { await memberService.merge(pair.source, into: pair.target) }
            }
            Button("Avbryt", role: .cancel) {}
        } message: { pair in
            Text("\(pair.source.displayName)s transaktioner flyttas till \(pair.target.displayName), och \(pair.source.displayName) tas bort.")
        }
    }

    private var mergeTitle: Text {
        guard let merging else { return Text(verbatim: "") }
        return Text("Slå ihop \(merging.source.displayName) med \(merging.target.displayName)?")
    }

    private func row(_ member: Member, count: Int) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            Circle()
                .fill(Theme.Colors.member(member.colorIndex))
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.displayName)
                Text(subtitle(member, count: count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if member.id != memberStore.me?.id {
                Menu {
                    ForEach(memberService.mergeCandidates(for: member)) { target in
                        Button(target.displayName) { merging = (member, target) }
                    }
                } label: {
                    Label("Slå ihop med…", systemImage: "arrow.triangle.merge")
                        .labelStyle(.iconOnly)
                }
                .accessibilityLabel(Text("Slå ihop \(member.displayName) med…"))
            }
        }
    }

    private func subtitle(_ member: Member, count: Int) -> String {
        let transactions = String(localized: "\(count) transaktioner")
        if member.id == memberStore.me?.id { return String(localized: "Du") + " · " + transactions }
        if member.isPlaceholder { return String(localized: "Från webbappen, inte kopplad") + " · " + transactions }
        return transactions
    }
}

#Preview {
    NavigationStack { MembersView() }
        .appEnvironment(.preview)
}
