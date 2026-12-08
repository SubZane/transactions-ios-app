import SwiftUI

/// The category's symbol in a rounded square tinted with its colour. Withdrawals get a banknote.
struct CategoryIcon: View {
    let category: TransactionCategory?
    let kind: TransactionKind

    var body: some View {
        let color = kind == .withdrawal ? Theme.Colors.withdrawal : Theme.Colors.category(category?.colorName ?? "neutral")
        Image(systemName: kind == .withdrawal ? "banknote" : (category?.symbolName ?? "questionmark"))
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 34, height: 34)
            .background(color.opacity(0.15), in: .rect(cornerRadius: 9))
            .accessibilityHidden(true)
    }
}

/// One transaction in a list (docs/DESIGN.md, "Listrad").
struct TransactionRow: View {
    @Environment(\.currencyCode) private var currencyCode
    let transaction: Transaction
    let category: TransactionCategory?
    let member: Member?

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            CategoryIcon(category: category, kind: transaction.kind)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: Theme.Spacing.xs) {
                    Text(Formatters.day(transaction.day))
                    if let member {
                        Text("·")
                        Circle()
                            .fill(Theme.Colors.member(member.colorIndex))
                            .frame(width: 7, height: 7)
                        Text(member.displayName)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: Theme.Spacing.s)
            Text(signedAmount)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(transaction.kind == .expense ? Theme.Colors.expense : Theme.Colors.withdrawal)
        }
        .padding(.vertical, Theme.Spacing.s)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var kindName: String { transaction.kind.displayName }

    /// "+1 254 kr" for an expense (counts for you), "−2 000 kr" for a withdrawal (counts against).
    private var signedAmount: String {
        (transaction.kind == .expense ? "+" : "−") + Formatters.amount(transaction.amount, currencyCode: currencyCode)
    }

    /// "Livsmedel · ICA Maxi". A withdrawal is named as such; a missing category reads "Okänd kategori".
    private var title: String {
        let base = transaction.kind == .withdrawal ? kindName : (category?.displayName ?? String(localized: "Okänd kategori"))
        return transaction.note.isEmpty ? base : "\(base) · \(transaction.note)"
    }

    private var accessibilityText: String {
        [kindName, title, Formatters.amount(transaction.amount, currencyCode: currencyCode), Formatters.day(transaction.day), member?.displayName]
            .compactMap { $0 }
            .joined(separator: ", ")
    }
}

/// A section title with an optional action on the right ("Filter", "2/3").
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack {
            Text(title)
                .font(.headline)
            Spacer()
            trailing
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityAddTraits(.isHeader)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}
