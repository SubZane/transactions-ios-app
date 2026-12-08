import SwiftUI
import UIKit

/// Add, edit or delete a transaction (the web app's `AddTransactionPage`). Validation follows the web app:
/// amount at least 1 kr, a category for expenses, and a note when the category requires one ("Övrigt").
struct TransactionEditor: View {
    let route: EditorRoute

    @Environment(\.dismiss) private var dismiss
    @Environment(\.currencyCode) private var currencyCode
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(CategoryStore.self) private var categoryStore
    @Environment(MemberStore.self) private var memberStore

    @State private var draft: TransactionDraft
    /// Errors are shown once the user has tried to save, not while they're still typing.
    @State private var hasTriedToSave = false
    @State private var isSaving = false
    @State private var isConfirmingDelete = false
    @State private var isConfirmingDiscard = false
    @FocusState private var focusedField: Field?

    private enum Field { case amount, note }

    init(route: EditorRoute) {
        self.route = route
        switch route {
        case .new: _draft = State(initialValue: TransactionDraft())
        case .edit(let transaction): _draft = State(initialValue: TransactionDraft(transaction))
        }
    }

    private var original: Transaction? {
        if case .edit(let transaction) = route { transaction } else { nil }
    }

    /// Someone else's transaction: shown, but only they can change it (docs/ANALYS.md, U3).
    private var isReadOnly: Bool {
        original.map { !transactionStore.canEdit($0) } ?? false
    }

    private var authorName: String {
        original?.memberID.flatMap { memberStore.byID[$0]?.displayName } ?? String(localized: "Okänd")
    }

    private var errors: [TransactionValidationError] {
        draft.validationErrors(categories: categoryStore.byID)
    }

    private var selectedCategory: TransactionCategory? {
        draft.categoryID.flatMap { categoryStore.byID[$0] }
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Picker("Typ", selection: $draft.kind) {
                            Text(TransactionKind.expense.displayName).tag(TransactionKind.expense)
                            Text(TransactionKind.withdrawal.displayName).tag(TransactionKind.withdrawal)
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
    
                    Section {
                        HStack {
                            TextField("0", text: $draft.amountText)
                                .keyboardType(.numberPad)
                                .focused($focusedField, equals: .amount)
                                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                                .monospacedDigit()
                            Text(Formatters.currencySymbol(for: currencyCode))
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(Text("Belopp"))
                    } header: {
                        Text("Belopp")
                    } footer: {
                        errorText(for: [.amountMissing, .amountInvalid, .amountTooSmall, .amountTooLarge])
                    }
    
                    Section {
                        if draft.kind == .expense {
                            Picker("Kategori", selection: $draft.categoryID) {
                                Text("Välj kategori").tag(String?.none)
                                ForEach(categoryStore.pickerCategories(including: original?.categoryID)) { category in
                                    Label(category.displayName, systemImage: category.symbolName).tag(Optional(category.id))
                                }
                            }
                        }
                        // Not in the future: the balance would count it, but the statistics end today.
                        DatePicker("Datum", selection: dateBinding, in: ...Date.now, displayedComponents: .date)
                    } footer: {
                        if draft.kind == .expense {
                            if categoryStore.pickerCategories().isEmpty {
                                Text(categoryStore.canManage ? "Lägg till kategorier under Inställningar." : "Kategorierna hämtas från hushållet.")
                            } else {
                                errorText(for: [.categoryMissing])
                            }
                        }
                    }
    
                    Section {
                        TextField(notePlaceholder, text: $draft.note, axis: .vertical)
                            .lineLimit(2...5)
                            .focused($focusedField, equals: .note)
                    } header: {
                        Text(noteIsRequired ? "Beskrivning (krävs)" : "Beskrivning")
                    } footer: {
                        if hasTriedToSave, let error = errors.first(where: { if case .noteRequired = $0 { true } else { false } }) {
                            Text(error.message(currencyCode: currencyCode)).foregroundStyle(.red)
                        }
                    }
    
                    if original != nil, !isReadOnly {
                        Section {
                            Button("Ta bort transaktionen", role: .destructive) { isConfirmingDelete = true }
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .warmRows()
                .disabled(isReadOnly)

                if isReadOnly {
                    Section {
                        Label("Lades till av \(authorName). Bara \(authorName) kan ändra den.", systemImage: "lock")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .warmRows()
                }
            }
            .warmGroupedBackground()
            .navigationTitle(original == nil ? "Ny transaktion" : isReadOnly ? "Transaktion" : "Redigera")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // The system's X and checkmark (iOS 26 button roles); the words stay for VoiceOver.
                    Button(role: .cancel) {
                        if draft == initialDraft { dismiss() } else { isConfirmingDiscard = true }
                    }
                    .accessibilityLabel(Text("Avbryt"))
                    .confirmationDialog("Släng ändringarna?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
                        Button("Släng", role: .destructive) { dismiss() }
                        Button("Fortsätt redigera", role: .cancel) {}
                    }
                }
                if !isReadOnly {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm) { Task { await save() } }
                            .accessibilityLabel(Text("Spara"))
                            .disabled(isSaving)
                    }
                }
            }
            .confirmationDialog("Ta bort transaktionen?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Ta bort", role: .destructive) { Task { await delete() } }
            } message: {
                Text("Det går inte att ångra.")
            }
            .onAppear {
                if original == nil { focusedField = .amount }
            }
            .sensoryFeedback(.error, trigger: hasTriedToSave && !errors.isEmpty)
        }
        .interactiveDismissDisabled(draft != initialDraft)
    }

    private var initialDraft: TransactionDraft {
        original.map(TransactionDraft.init) ?? TransactionDraft()
    }

    private var noteIsRequired: Bool {
        draft.kind == .expense && selectedCategory?.requiresNote == true
    }

    private var notePlaceholder: LocalizedStringKey {
        noteIsRequired ? "Beskriv vad det gällde" : "Anteckning eller butik"
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { draft.day.date() ?? .now },
            set: { draft.day = Day($0) }
        )
    }

    @ViewBuilder
    private func errorText(for kinds: [TransactionValidationError]) -> some View {
        if hasTriedToSave, let error = errors.first(where: kinds.contains) {
            Text(error.message(currencyCode: currencyCode)).foregroundStyle(.red)
        }
    }

    private func save() async {
        hasTriedToSave = true
        guard errors.isEmpty,
              let transaction = draft.transaction(editing: original, memberID: memberStore.me?.id) else { return }
        isSaving = true
        defer { isSaving = false }
        if await transactionStore.save(transaction) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        }
    }

    private func delete() async {
        guard let original else { return }
        if await transactionStore.delete(id: original.id) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        }
    }
}

#Preview("Ny") {
    TransactionEditor(route: .new)
        .appEnvironment(.preview)
}
