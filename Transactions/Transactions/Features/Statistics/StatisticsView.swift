import Charts
import SwiftUI

/// The Statistik tab (docs/DESIGN.md, chapter 3): headline numbers, each person's expenses per month, and
/// expenses per category. Chart rules from the dataviz method: grouped bars per person in the members' colours
/// with a legend and a tap-to-read value, one hue for the category bars, values as text, no second axis.
struct StatisticsView: View {
    @Environment(\.currencyCode) private var currencyCode
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(CategoryStore.self) private var categoryStore
    @Environment(MemberStore.self) private var memberStore
    @State private var period: Statistics.Period = .sixMonths
    @State private var selectedMonth: Date?

    var body: some View {
        let transactions = transactionStore.transactions
        let months = Statistics.months(in: period, transactions: transactions)
        let totals = Statistics.totals(transactions, months: months)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    Picker("Period", selection: $period) {
                        Text("6 mån").tag(Statistics.Period.sixMonths)
                        Text("12 mån").tag(Statistics.Period.twelveMonths)
                        Text("Allt").tag(Statistics.Period.all)
                    }
                    .pickerStyle(.segmented)

                    if totals.expenses == 0 && totals.withdrawals == 0 {
                        ContentUnavailableView(
                            "Ingen statistik än", systemImage: "chart.bar",
                            description: Text("Här syns utgifterna per månad och kategori när ni har loggat några.")
                        )
                    } else {
                        tiles(totals: totals, months: months, transactions: transactions)
                        monthlyCard(Statistics.monthlyExpenses(transactions, members: memberStore.members, months: months))
                        categoryCard(Statistics.expensesByCategory(transactions, months: months))
                    }
                }
                .padding(Theme.Spacing.l)
            }
            .background(Theme.Colors.background)
            .navigationTitle("Statistik")
        }
    }

    // MARK: Headline numbers

    private func tiles(totals: Totals, months: [Month], transactions: [Transaction]) -> some View {
        let thisMonth = Statistics.totals(transactions, months: [Month(.today)])
        return HStack(spacing: Theme.Spacing.m) {
            tile("Utgifter denna månad", Formatters.amount(thisMonth.expenses, currencyCode: currencyCode))
            tile("Snitt per månad", Formatters.amount(totals.expenses / max(1, months.count), currencyCode: currencyCode))
            tile("Uttag i perioden", Formatters.amount(totals.withdrawals, currencyCode: currencyCode))
        }
    }

    private func tile(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
            Text(value)
                .font(.headline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.row))
        .accessibilityElement(children: .combine)
    }

    // MARK: Per month

    private func monthlyCard(_ amounts: [Statistics.MonthlyAmount]) -> some View {
        // Keyed by the member's id, not the name: two people can have the same name (an unclaimed placeholder).
        let ids = memberStore.members.map(\.id.uuidString)
        let colors = memberStore.members.map { Theme.Colors.member($0.colorIndex) }
        let selected = selectedMonth.map { Month(Day($0)) }
        return card(title: "Utgifter per månad") {
            legend
            Chart(amounts) { item in
                BarMark(
                    x: .value("Månad", item.month.firstDay.date() ?? .now, unit: .month),
                    y: .value("Utgifter", item.amount)
                )
                .position(by: .value("Person", item.memberID.uuidString), axis: .horizontal)
                .foregroundStyle(by: .value("Person", item.memberID.uuidString))
                .cornerRadius(4)
                .opacity(selected == nil || selected == item.month ? 1 : 0.35)
                .accessibilityLabel("\(Formatters.month(item.month)), \(name(of: item.memberID))")
                .accessibilityValue(Formatters.amount(item.amount, currencyCode: currencyCode))
            }
            .chartForegroundStyleScale(domain: ids, range: colors)
            // Its own legend, since the scale's values are ids.
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    // Text inks, explicitly: the default axis ink is too faint on the dark surface.
                    AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine().foregroundStyle(Theme.Colors.track)
                    AxisValueLabel {
                        if let amount = value.as(Int.self) { Text(Formatters.amount(amount, currencyCode: currencyCode)).foregroundStyle(Theme.Colors.secondaryText) }
                    }
                }
            }
            .chartXSelection(value: $selectedMonth)
            .frame(height: 220)

            selectionDetail(selected, amounts: amounts)
        }
    }

    /// The tapped month's numbers as text: the chart's tooltip, and readable without telling colours apart.
    @ViewBuilder
    private func selectionDetail(_ month: Month?, amounts: [Statistics.MonthlyAmount]) -> some View {
        if let month {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(Formatters.month(month)).font(.subheadline.weight(.semibold))
                ForEach(memberStore.members) { member in
                    HStack {
                        Circle().fill(Theme.Colors.member(member.colorIndex)).frame(width: 8, height: 8)
                        Text(member.displayName)
                        Spacer()
                        Text(Formatters.amount(amounts.first { $0.month == month && $0.memberID == member.id }?.amount ?? 0, currencyCode: currencyCode))
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text("Tryck på en månad för att se beloppen.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// The members' colours and names, in the chart's order.
    private var legend: some View {
        HStack(spacing: Theme.Spacing.l) {
            ForEach(memberStore.members) { member in
                HStack(spacing: Theme.Spacing.xs) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Theme.Colors.member(member.colorIndex))
                        .frame(width: 10, height: 10)
                    Text(member.displayName)
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Per category

    private func categoryCard(_ amounts: [Statistics.CategoryAmount]) -> some View {
        let total = max(1, amounts.reduce(0) { $0 + $1.amount })
        return card(title: "Utgifter per kategori") {
            if amounts.isEmpty {
                Text("Inga utgifter i perioden.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Chart(amounts) { item in
                    BarMark(
                        x: .value("Utgifter", item.amount),
                        y: .value("Kategori", categoryName(item.categoryID))
                    )
                    .foregroundStyle(Theme.Colors.brand)
                    .cornerRadius(4)
                    .annotation(position: .trailing, alignment: .leading, spacing: 4) {
                        // The share as well, so the card reads as a table without the bars.
                        Text(verbatim: "\(Formatters.amount(item.amount, currencyCode: currencyCode)) · \((Double(item.amount) / Double(total)).formatted(.percent.precision(.fractionLength(0))))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .accessibilityLabel(categoryName(item.categoryID))
                    .accessibilityValue("\(Formatters.amount(item.amount, currencyCode: currencyCode)), \((Double(item.amount) / Double(total)).formatted(.percent.precision(.fractionLength(0))))")
                }
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks { _ in AxisValueLabel().font(.caption).foregroundStyle(Theme.Colors.primaryText) }
                }
                // Room for the value labels after the longest bar.
                .chartXScale(domain: 0...(Double(amounts.first?.amount ?? 1) * 1.6))
                .frame(height: CGFloat(amounts.count) * 32 + 8)
            }
        }
    }

    // MARK: Helpers

    private func card<Content: View>(title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(Theme.Spacing.l)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card))
    }

    private func name(of memberID: UUID) -> String {
        memberStore.byID[memberID]?.displayName ?? String(localized: "Okänd")
    }

    private func categoryName(_ id: String?) -> String {
        id.flatMap { categoryStore.byID[$0]?.name } ?? String(localized: "Okänd kategori")
    }
}

#Preview {
    StatisticsView()
        .appEnvironment(.preview)
}
