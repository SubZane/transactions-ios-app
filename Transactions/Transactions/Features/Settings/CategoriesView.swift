import SwiftUI

/// Settings → Kategorier, owner only (docs/PLAN.md, 3.5). Categories are archived rather than deleted, so old
/// transactions keep theirs.
struct CategoriesView: View {
    @Environment(CategoryStore.self) private var categoryStore
    @State private var editing: TransactionCategory?

    var body: some View {
        let active = categoryStore.categories.filter { !$0.isArchived }
        let archived = categoryStore.categories.filter(\.isArchived)
        List {
            Group {
                Section {
                    ForEach(active) { row($0) }
                } footer: {
                    Text("Du hanterar hushållets kategorier. Din partner kan välja dem men inte ändra dem.")
                }
                if !archived.isEmpty {
                    Section("Arkiverade") {
                        ForEach(archived) { row($0) }
                    }
                }
            }
            .warmRows()
        }
        .warmGroupedBackground()
        .navigationTitle("Kategorier")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Ny kategori", systemImage: "plus") {
                    let next = (categoryStore.categories.map(\.sortOrder).max() ?? 0) + 1
                    editing = TransactionCategory(name: "", sortOrder: next)
                }
            }
        }
        .sheet(item: $editing) { CategoryEditor(category: $0) }
    }

    private func row(_ category: TransactionCategory) -> some View {
        Button { editing = category } label: {
            HStack(spacing: Theme.Spacing.m) {
                CategoryIcon(category: category, kind: .expense)
                Text(category.displayName).foregroundStyle(.primary)
                Spacer()
                if category.requiresNote {
                    Text("Kräver beskrivning").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Adds or changes one category.
private struct CategoryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CategoryStore.self) private var categoryStore
    @State private var category: TransactionCategory
    private let isNew: Bool
    /// The stored name, kept when the shown name is saved unchanged, so a built-in category keeps following the
    /// phone's language.
    private let originalName: String
    private let originalDisplayName: String

    /// The web app's palette names, in the order they're offered.
    private static let colors = ["primary", "secondary", "accent", "info", "success", "warning", "error", "neutral"]
    private static let symbols = [
        "cart", "car", "fork.knife", "bag", "airplane", "hammer", "doc.text", "house", "figure.and.child.holdinghands",
        "pawprint", "heart", "cross.case", "gift", "tshirt", "gamecontroller", "book", "bolt", "drop", "wifi",
        "phone", "tram", "fuelpump", "cup.and.saucer", "sportscourt", "ellipsis.circle", "tag",
    ]

    init(category: TransactionCategory) {
        var shown = category
        shown.name = category.displayName
        _category = State(initialValue: shown)
        isNew = category.name.isEmpty
        originalName = category.name
        originalDisplayName = category.displayName
    }

    private var trimmedName: String { category.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        HStack(spacing: Theme.Spacing.m) {
                            CategoryIcon(category: category, kind: .expense)
                            TextField("Namn", text: $category.name)
                        }
                    }
                    Section("Färg") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8)) {
                            ForEach(Self.colors, id: \.self) { name in
                                Button { category.colorName = name } label: {
                                    Circle()
                                        .fill(Theme.Colors.category(name))
                                        .frame(width: 28, height: 28)
                                        .overlay {
                                            if category.colorName == name {
                                                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(Theme.Colors.categoryColorName(name)))
                                .accessibilityAddTraits(category.colorName == name ? .isSelected : [])
                            }
                        }
                    }
                    Section("Symbol") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: Theme.Spacing.m) {
                            ForEach(Self.symbols, id: \.self) { symbol in
                                Button { category.symbolName = symbol } label: {
                                    Image(systemName: symbol)
                                        .frame(width: 36, height: 36)
                                        .background(
                                            category.symbolName == symbol ? Theme.Colors.brand.opacity(0.2) : .clear,
                                            in: .rect(cornerRadius: 8)
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(symbol))
                                .accessibilityAddTraits(category.symbolName == symbol ? .isSelected : [])
                            }
                        }
                    }
                    Section {
                        Toggle("Kräver beskrivning", isOn: $category.requiresNote)
                        if !isNew {
                            Toggle("Arkiverad", isOn: $category.isArchived)
                        }
                    } footer: {
                        Text("En arkiverad kategori går inte att välja för nya utgifter, men gamla behåller den.")
                    }
                }
                .warmRows()
            }
            .warmGroupedBackground()
            .navigationTitle(isNew ? "Ny kategori" : "Kategori")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                        .accessibilityLabel(Text("Avbryt"))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        Task {
                            var saved = category
                            saved.name = trimmedName == originalDisplayName ? originalName : trimmedName
                            if await categoryStore.save([saved]) { dismiss() }
                        }
                    }
                    .accessibilityLabel(Text("Spara"))
                    .disabled(trimmedName.isEmpty)
                }
            }
        }
    }
}
