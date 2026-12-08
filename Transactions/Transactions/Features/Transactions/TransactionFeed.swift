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

/// The scrolling screen shared by Översikt and Mina: a green header that scrolls away, a dark green bar that pins
/// right under the status bar (the web app's sticky section: balance bar or day strip, search, filter, add), and the
/// transactions grouped by month on the sand background.
struct TransactionFeed<Header: View, PinnedTop: View>: View {
    @Environment(\.currencyCode) private var currencyCode
    /// The screen's scope: `nil` is everyone (Översikt), `.some(id)` one member (Mina).
    let memberID: UUID??
    @Binding var query: TransactionQuery
    let onSelect: (Transaction) -> Void
    let onAdd: () -> Void
    @ViewBuilder var header: Header
    /// Extra content at the top of the pinned bar, e.g. the balance bar.
    @ViewBuilder var pinnedTop: PinnedTop

    @Environment(HouseholdLoader.self) private var loader
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(CategoryStore.self) private var categoryStore
    @Environment(MemberStore.self) private var memberStore
    /// The row whose delete button is showing; at most one.
    @State private var openRowID: UUID?
    /// The scroll view's top safe area, and whether the bar sits pinned against it.
    @State private var safeTop: CGFloat = 0
    /// The scroll view's height, so the list below the bar is never shorter than the screen.
    @State private var viewportHeight: CGFloat = 520
    @State private var isPinned = false
    @FocusState private var isSearching: Bool

    var body: some View {
        let feed = transactionStore.feed(query, memberID: memberID, categories: categoryStore.byID, members: memberStore.byID)
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                header
                    .overlay { dismissSearchLayer }
                Section {
                    content(feed)
                        .padding(.horizontal, Theme.Spacing.l)
                        .padding(.top, Theme.Spacing.s)
                        .padding(.bottom, Theme.Spacing.xxl)
                        // At least a screen tall: the green behind the scroll view never shows under a short list,
                        // and a search that shrinks the list never makes the scroll view jump while the bar is
                        // pinned (that rebuilt the bar and took the keyboard away after the first letter).
                        .frame(maxWidth: .infinity, minHeight: max(520, viewportHeight), alignment: .top)
                        // Reaches up under the pinned bar, so the wave's cut-out shows sand, never the green
                        // scroll view background behind it. The bar is opaque elsewhere and covers the rest.
                        .background {
                            Theme.Colors.background
                                .padding(.top, -2 * WaveShape.pinnedDepth)
                        }
                        .overlay { dismissSearchLayer }
                } header: {
                    pinnedBar
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { safeTop = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
        .overlay(alignment: .bottom) {
            if let pending = transactionStore.pendingDeletion {
                UndoToast(transaction: pending) { transactionStore.undoDelete() }
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.bottom, Theme.Spacing.s)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: transactionStore.pendingDeletion?.id)
        // Leaving the tab finishes a pending delete, so it never lingers out of sight.
        .onDisappear { Task { await transactionStore.commitPendingDeletion() } }
        // Interactively, not immediately: when the first letter shrinks the list, the scroll view adjusts itself, and
        // `.immediately` could take that for a scroll and drop the keyboard mid-word.
        .scrollDismissesKeyboard(.interactively)
        // Screenshots only (`-scrolledToEnd`): it keeps the bottom anchored, so a search that changes the list jumps.
        // Normal use has no anchor.
        .defaultScrollAnchor(Self.startsScrolledToEnd ? .bottom : nil)
        // The search field is always at the top, so the keyboard never covers it. Without this the scroll view
        // moves itself to keep the focused field above the keyboard, jumping on every letter while the list
        // changes, and the jump rebuilt the pinned bar and took the keyboard away mid-word.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .refreshable { await loader.refreshFromCloud() }
        // Green when pulling down past the top; the content has its own backgrounds.
        .background {
            VStack(spacing: 0) {
                Theme.Colors.brand.frame(height: 360)
                Theme.Colors.background
            }
            .ignoresSafeArea()
        }
        // No navigation bar: the bar pins right under the status bar. Adding is in the header and the pinned bar.
        .toolbar(.hidden, for: .navigationBar)
        .statusBarStyle(.lightContent)
    }

    /// While the search field has the keyboard, a tap anywhere outside the bar lets go of it (and does nothing else).
    @ViewBuilder
    private var dismissSearchLayer: some View {
        if isSearching {
            Color.clear
                .contentShape(.rect)
                .onTapGesture { isSearching = false }
                .accessibilityHidden(true)
        }
    }

    /// Debug and staging: `-scrolledToEnd YES` opens the list scrolled to the end, with the bar pinned (screenshots).
    private static var startsScrolledToEnd: Bool {
        #if DEBUG || STAGING
        LaunchOptions.scrolledToEnd
        #else
        false
        #endif
    }

    /// The bar that pins under the status bar. Dark green like the bottom of the header, so they meet without a
    /// seam, with the header's wave as its lower edge. White controls (dark colour scheme) on the green.
    private var pinnedBar: some View {
        VStack(spacing: Theme.Spacing.m) {
            pinnedTop
            FilterBar(query: $query, isSearching: $isSearching, onAdd: onAdd)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.m + WaveShape.pinnedDepth)
        .environment(\.colorScheme, .dark)
        .background {
            Theme.Colors.brandDeep
                .clipShape(WaveShape(depth: WaveShape.pinnedDepth))
                // Reaches up under the status bar once pinned. Only then, so at rest it doesn't cover the header.
                .overlay(alignment: .top) {
                    if isPinned {
                        Theme.Colors.brandDeep
                            .frame(height: 64)
                            .offset(y: -64)
                    }
                }
                .accessibilityHidden(true)
        }
        .onGeometryChange(for: Bool.self) { [safeTop] proxy in
            proxy.frame(in: .global).minY <= safeTop + 1
        } action: { isPinned = $0 }
    }

    @ViewBuilder
    private func content(_ feed: Feed) -> some View {
        if feed.visible.isEmpty {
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
                ForEach(feed.sections, id: \.month) { section in
                    let expenses = Formatters.amount(section.expenses, currencyCode: currencyCode)
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        SectionHeader(title: Formatters.month(section.month)) {
                            Text(expenses)
                                .monospacedDigit()
                                .accessibilityLabel(Text("Utgifter \(expenses)"))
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
                let editable = transactionStore.canEdit(transaction)
                SwipeToDelete(id: transaction.id, openID: $openRowID, isEnabled: editable) {
                    transactionStore.scheduleDelete(transaction)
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
                    // Someone else's transaction: only theirs to change (docs/ANALYS.md, U3).
                    if editable {
                        Button("Redigera", systemImage: "pencil") { onSelect(transaction) }
                        Button("Ta bort", systemImage: "trash", role: .destructive) {
                            transactionStore.scheduleDelete(transaction)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.xs)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }
}

/// Search field, filter menu and add button, like the web app's `FilterTabs`. Made for the dark green pinned bar.
struct FilterBar: View {
    @Binding var query: TransactionQuery
    var isSearching: FocusState<Bool>.Binding
    let onAdd: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Sök", text: $query.searchText)
                    .focused(isSearching)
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
            .background(.white.opacity(0.15), in: .capsule)
            // The whole capsule starts a search, not just the text line in it.
            .contentShape(.capsule)
            .onTapGesture { isSearching.wrappedValue = true }

            Menu {
                Picker("Visa", selection: $query.filter) {
                    Text("Alla transaktioner").tag(TransactionQuery.Filter.all)
                    Text("Uttag").tag(TransactionQuery.Filter.withdrawals)
                    Text("Utgifter").tag(TransactionQuery.Filter.expenses)
                }
            } label: {
                // Glass like the search field; wheat while a filter is on, so it's visible that one is.
                Label(filterTitle, systemImage: "line.3.horizontal.decrease")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.vertical, Theme.Spacing.s + 2)
                    .background(query.filter == .all ? AnyShapeStyle(.white.opacity(0.15)) : AnyShapeStyle(Theme.Colors.wheat), in: .capsule)
                    .foregroundStyle(query.filter == .all ? .white : Theme.Colors.brandDeep)
            }
            .accessibilityLabel(Text("Filter: \(filterTitle)"))

            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(Theme.Colors.wheat, in: .circle)
                    .foregroundStyle(Theme.Colors.brandDeep)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Lägg till"))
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

/// "Transaktionen togs bort · Ångra", while a delete from the list can still be undone.
private struct UndoToast: View {
    @Environment(\.currencyCode) private var currencyCode
    let transaction: Transaction
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: "trash")
                .foregroundStyle(.white.opacity(0.8))
            Text("Borttagen: \(Formatters.amount(transaction.amount, currencyCode: currencyCode))")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer()
            Button("Ångra", action: onUndo)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.Colors.wheat)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
        .background(Theme.Colors.brandDeep, in: .capsule)
        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("Ångra"), onUndo)
    }
}
