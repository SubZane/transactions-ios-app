import SwiftUI
import UniformTypeIdentifiers

/// "Importera transaktioner" in Inställningar: pick a CSV in the export's format, see what it would add, then add it.
/// Rows already in the household are left out (`CSVImporter`).
struct ImportTransactionsButton: View {
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(CategoryStore.self) private var categoryStore
    @Environment(MemberStore.self) private var memberStore
    @Environment(AppErrorCenter.self) private var errors
    @Environment(\.householdRole) private var role
    @State private var isPickingFile = false
    @State private var preview: ImportPreview?

    var body: some View {
        Button {
            isPickingFile = true
        } label: {
            Label("Importera transaktioner", systemImage: "square.and.arrow.down")
        }
        .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error): errors.report(error, while: String(localized: "Kunde inte läsa filen"))
            }
        }
        .sheet(item: $preview) { ImportPreviewView(preview: $0) }
    }

    private func read(_ url: URL) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let parsed = try CSVImport.parse(try Data(contentsOf: url))
            let plan = CSVImporter.plan(
                parsed, me: memberStore.me, members: memberStore.members, categories: categoryStore.categories,
                existing: transactionStore.transactions, policy: HouseholdPolicy(role: role)
            )
            preview = ImportPreview(fileName: url.lastPathComponent, plan: plan)
        } catch {
            errors.report(error, while: String(localized: "Kunde inte läsa filen"))
        }
    }
}

struct ImportPreview: Identifiable {
    let id = UUID()
    let fileName: String
    let plan: CSVImportPlan
}

/// What the file would add and what it leaves out, before anything is saved.
private struct ImportPreviewView: View {
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(\.dismiss) private var dismiss
    let preview: ImportPreview
    @State private var isSaving = false

    private var plan: CSVImportPlan { preview.plan }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Nya transaktioner", value: "\(plan.transactions.count)")
                    if plan.duplicates > 0 {
                        LabeledContent("Finns redan", value: "\(plan.duplicates)")
                    }
                    if !plan.invalidLines.isEmpty {
                        LabeledContent("Kunde inte läsas", value: "\(plan.invalidLines.count)")
                    }
                    if plan.notAllowed > 0 {
                        LabeledContent("Någon annans", value: "\(plan.notAllowed)")
                    }
                    ForEach(plan.unknownPeople.sorted { $0.key < $1.key }, id: \.key) { name, count in
                        LabeledContent("Okänd person: \(name)", value: "\(count)")
                    }
                } header: {
                    Text(preview.fileName)
                } footer: {
                    Text(footer)
                }
            }
            .navigationTitle("Importera")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Avbryt", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Importera") { Task { await save() } }
                        .disabled(plan.transactions.isEmpty || isSaving)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Why rows are left out, only for the reasons that apply.
    private var footer: String {
        var lines: [String] = []
        if plan.transactions.isEmpty {
            lines.append(plan.duplicates > 0
                ? String(localized: "Alla transaktioner i filen finns redan.")
                : String(localized: "Filen har inga transaktioner att importera."))
        }
        if plan.duplicates > 0 {
            lines.append(String(localized: "Transaktioner med samma datum, typ, belopp, kategori, beskrivning och person som redan finns hoppas över."))
        }
        if !plan.invalidLines.isEmpty {
            let rows = plan.invalidLines.prefix(10).map(String.init).joined(separator: ", ")
            lines.append(String(localized: "Rader som inte gick att läsa: \(rows)."))
        }
        if plan.notAllowed > 0 {
            lines.append(String(localized: "Andras transaktioner hoppas över: bara de själva kan lägga till sina."))
        }
        if !plan.unknownPeople.isEmpty {
            lines.append(String(localized: "Rader med en person som inte finns i hushållet hoppas över."))
        }
        if !plan.unknownCategories.isEmpty {
            let names = plan.unknownCategories.sorted().joined(separator: ", ")
            lines.append(String(localized: "Kategorier som saknas i hushållet (\(names)): de utgifterna importeras utan kategori."))
        }
        return lines.joined(separator: "\n\n")
    }

    private func save() async {
        isSaving = true
        if await transactionStore.save(plan.transactions) { dismiss() }
        isSaving = false
    }
}
