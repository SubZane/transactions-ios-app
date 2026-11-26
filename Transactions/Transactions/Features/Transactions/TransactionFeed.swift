import SwiftUI

/// What the editor sheet shows.
enum EditorRoute: Identifiable, Hashable {
    case new
    case edit(Transaction)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let transaction): transaction.id.uuidString
        }
    }
}

/// The scrolling screen shared by Översikt and Mina: a green header that scrolls away, a pinned bar with search
/// and filter (the web app's sticky section), and the transactions grouped by month.
struct TransactionFeed<Header: View, PinnedTop: View>: View {
    /// Already limited to the screen's scope (everyone, or only the user).
    let transactions: [Transaction]
    @Binding var query: TransactionQuery
    let onSelect: (Transaction) -> Void
    @ViewBuilder var header: Header
    /// Extra content at the top of the pinned bar, e.g. the balance bar.
    @ViewBuilder var pinnedTop: PinnedTop

    @Environment(AppDependencies.self) private var dependencies
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(CategoryStore.self) private var categoryStore
    @Environment(MemberStore.self) private var memberStore
    /// The row whose delete button is showing; at most one.
    @State private var openRowID: UUID?

    var body: some View {
        let visible = query.apply(to: transactions, categories: categoryStore.byID, members: memberStore.byID)
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                header
                Section {
                    content(visible)
                        .padding(.horizontal, Theme.Spacing.l)
                        .padding(.top, Theme.Spacing.l)
                        .padding(.bottom, Theme.Spacing.xxl)
                } header: {
                    VStack(spacing: Theme.Spacing.m) {
                        pinnedTop
                        FilterBar(query: $query)
                    }
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.vertical, Theme.Spacing.m)
                    .background(.bar)
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await dependencies.refreshFromCloud() }
        // Green behind the (glass) navigation bar and status bar, so the header continues up to the top edge;
        // the rest of the screen has the normal background.
        .background {
            VStack(spacing: 0) {
                Theme.Colors.brand.frame(height: 360)
                Theme.Colors.background
            }
            .ignoresSafeArea()
        }
        // A solid green band under the status bar, so its white text never lands on a white card when scrolled.
        .overlay(alignment: .top) {
            Theme.Colors.brand
                .frame(height: 0)
                .ignoresSafeArea(edges: .top)
                .accessibilityHidden(true)
        }
        .statusBarStyle(.lightContent)
    }

    @ViewBuilder
    private func content(_ visible: [Transaction]) -> some View {
        if visible.isEmpty {
            if let day = query.day, query.searchText.allSatisfy(\.isWhitespace), query.filter == .all {
                ContentUnavailableView {
                    Label("Inga transaktioner \(Formatters.day(day))", systemImage: "calendar")
                } description: {
                    Text("Välj en annan dag, eller tryck på dagen igen för att se alla.")
                } actions: {
                    Button("Visa alla dagar") { query.day = nil }
                }
            } else if query.isActive {
                ContentUnavailableView.search(text: query.searchText)
            } else {
                ContentUnavailableView(
                    "Inga transaktioner än", systemImage: "list.bullet.rectangle",
                    description: Text("Tryck på Lägg till för att logga en utgift eller ett uttag.")
                )
            }
        } else {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                ForEach(Month.sections(of: visible), id: \.month) { section in
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        SectionHeader(title: Formatters.month(section.month)) {
                            Text(Formatters.kronor(BalanceCalculator.totals(of: section.transactions).expenses))
                                .monospacedDigit()
                                .accessibilityLabel(Text("Utgifter \(Formatters.kronor(BalanceCalculator.totals(of: section.transactions).expenses))"))
                        }
                        card(section.transactions)
                    }
                }
            }
        }
    }

    private func card(_ transactions: [Transaction]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(transactions.enumerated()), id: \.element.id) { index, transaction in
                if index > 0 { Divider().padding(.leading, 46) }
                SwipeToDelete(id: transaction.id, openID: $openRowID) {
                    Task { await transactionStore.delete(id: transaction.id) }
                } content: {
                    Button { onSelect(transaction) } label: {
                        TransactionRow(
                            transaction: transaction,
                            category: transaction.categoryID.flatMap { categoryStore.byID[$0] },
                            member: transaction.memberID.flatMap { memberStore.byID[$0] }
                        )
                    }
                    .buttonStyle(.plain)
                }
                .contextMenu {
                    Button("Redigera", systemImage: "pencil") { onSelect(transaction) }
                    Button("Ta bort", systemImage: "trash", role: .destructive) {
                        Task { await transactionStore.delete(id: transaction.id) }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.xs)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }
}

/// Search field and filter menu, like the web app's `FilterTabs`.
struct FilterBar: View {
    @Binding var query: TransactionQuery
    @FocusState private var isSearching: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Sök", text: $query.searchText)
                    .focused($isSearching)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                if !query.searchText.isEmpty {
                    Button("Rensa sökning", systemImage: "xmark.circle.fill") { query.searchText = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s + 2)
            .background(Theme.Colors.track, in: .capsule)

            Menu {
                Picker("Visa", selection: $query.filter) {
                    Text("Alla transaktioner").tag(TransactionQuery.Filter.all)
                    Text("Uttag").tag(TransactionQuery.Filter.withdrawals)
                    Text("Utgifter").tag(TransactionQuery.Filter.expenses)
                }
            } label: {
                Label(filterTitle, systemImage: "line.3.horizontal.decrease")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.vertical, Theme.Spacing.s + 2)
                    .background(Theme.Colors.brand, in: .capsule)
                    .foregroundStyle(.white)
            }
            .accessibilityLabel(Text("Filter: \(filterTitle)"))
        }
    }

    private var filterTitle: String {
        switch query.filter {
        case .all: String(localized: "Filter")
        case .withdrawals: String(localized: "Uttag")
        case .expenses: String(localized: "Utgifter")
        }
    }
}
