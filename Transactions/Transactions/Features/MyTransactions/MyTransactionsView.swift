import SwiftUI

/// The user's own transactions and their totals (the web app's `MyTransactionsPage`).
struct MyTransactionsView: View {
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(MemberStore.self) private var memberStore
    @State private var query = TransactionQuery()
    @State private var editor: EditorRoute?

    var body: some View {
        let mine = transactionStore.transactions(of: memberStore.me?.id)
        let totals = BalanceCalculator.totals(of: mine)
        NavigationStack {
            TransactionFeed(transactions: mine, query: $query, onSelect: { editor = .edit($0) }, onAdd: { editor = .new }) {
                BrandHeader {
                    HeaderAmount(caption: "Mitt netto", amount: totals.net, subtitle: memberStore.me?.displayName)
                    TotalsRow(totals: totals)
                        .padding(.top, Theme.Spacing.s)
                }
            } pinnedTop: {
                DayStrip(
                    selection: $query.day, counts: Dictionary(grouping: mine, by: \.day).mapValues(\.count),
                    numberOfDays: DayStrip.numberOfDays(reaching: mine.last?.day)
                )
            }
            .sheet(item: $editor) { TransactionEditor(route: $0) }
        }
    }
}

#Preview {
    MyTransactionsView()
        .appEnvironment(.preview)
}
