import SwiftUI
import UniformTypeIdentifiers

/// "Importera transaktioner" in Inställningar: pick a CSV in the export's format, then a step-by-step sheet:
/// people the household doesn't know, categories it doesn't have, a summary, and the result. Steps without
/// anything to decide are left out. Rows already in the household are never imported twice (`CSVImporter`).
struct ImportTransactionsButton: View {
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(CategoryStore.self) private var categoryStore
    @Environment(MemberStore.self) private var memberStore
    @Environment(AppErrorCenter.self) private var errors
    @Environment(\.householdRole) private var role
    @State private var isPickingFile = false
    @State private var session: ImportSession?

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
        .sheet(item: $session) { ImportWizard(session: $0) }
        #if DEBUG || STAGING
        .task {
            if let path = LaunchOptions.importFile, session == nil { read(URL(fileURLWithPath: path)) }
        }
        #endif
    }

    private func read(_ url: URL) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let parsed = try CSVImport.parse(try Data(contentsOf: url))
            session = ImportSession(
                fileName: url.lastPathComponent, parsed: parsed, policy: HouseholdPolicy(role: role),
                transactionStore: transactionStore, categoryStore: categoryStore, memberStore: memberStore
            )
        } catch {
            errors.report(error, while: String(localized: "Kunde inte läsa filen"))
        }
    }
}

/// One import from file to result: what the file holds, the user's answers, and saving.
@Observable
final class ImportSession: Identifiable {
    enum Step: Hashable {
        case people, categories, summary, done
    }

    let id = UUID()
    let fileName: String
    let parsed: CSVImport.Parsed
    let analysis: CSVImportAnalysis
    let policy: HouseholdPolicy
    var decisions: CSVImportDecisions
    private(set) var imported: (transactions: Int, categories: Int)?
    private(set) var isSaving = false

    @ObservationIgnored private let transactionStore: TransactionStore
    @ObservationIgnored private let categoryStore: CategoryStore
    @ObservationIgnored private let memberStore: MemberStore

    init(
        fileName: String, parsed: CSVImport.Parsed, policy: HouseholdPolicy, transactionStore: TransactionStore,
        categoryStore: CategoryStore, memberStore: MemberStore
    ) {
        self.fileName = fileName
        self.parsed = parsed
        self.policy = policy
        self.transactionStore = transactionStore
        self.categoryStore = categoryStore
        self.memberStore = memberStore
        analysis = CSVImporter.analyze(parsed, me: memberStore.me, members: memberStore.members, categories: categoryStore.categories)
        decisions = CSVImporter.suggestedDecisions(
            for: analysis, me: memberStore.me, members: memberStore.members, categories: categoryStore.categories, policy: policy
        )
    }

    /// The steps this file needs, in order.
    var steps: [Step] {
        var steps: [Step] = []
        if !analysis.unknownPeople.isEmpty { steps.append(.people) }
        if !analysis.unknownCategories.isEmpty { steps.append(.categories) }
        return steps + [.summary]
    }

    func step(after step: Step) -> Step? {
        guard let index = steps.firstIndex(of: step) else { return nil }
        return steps.indices.contains(index + 1) ? steps[index + 1] : nil
    }

    /// Whom unknown names can be given to.
    var importableMembers: [Member] {
        CSVImporter.importableMembers(me: memberStore.me, members: memberStore.members, policy: policy)
    }

    var categoryChoices: [TransactionCategory] { categoryStore.pickerCategories() }
    var canCreateCategories: Bool { policy.canManageCategories }

    /// Recomputed from the answers, so the summary always matches them.
    var plan: CSVImportPlan {
        CSVImporter.plan(
            parsed, decisions: decisions, me: memberStore.me, members: memberStore.members,
            categories: categoryStore.categories, existing: transactionStore.transactions, policy: policy
        )
    }

    func person(_ name: CSVImportAnalysis.Name) -> Binding<CSVImportDecisions.Person> {
        Binding { self.decisions.people[name.id] ?? .skip } set: { self.decisions.people[name.id] = $0 }
    }

    func category(_ name: CSVImportAnalysis.Name) -> Binding<CSVImportDecisions.Category> {
        Binding { self.decisions.categories[name.id] ?? .uncategorized } set: { self.decisions.categories[name.id] = $0 }
    }

    /// Categories first, so the transactions never point at one that doesn't exist yet. `true` when it's done.
    func run() async -> Bool {
        let plan = plan
        isSaving = true
        defer { isSaving = false }
        if !plan.categories.isEmpty {
            guard await categoryStore.save(plan.categories) else { return false }
        }
        guard await transactionStore.importTransactions(plan.transactions) else { return false }
        imported = (plan.transactions.count, plan.categories.count)
        return true
    }
}

/// The import's steps in a sheet, each pushed on the last so Back works as everywhere else.
private struct ImportWizard: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: ImportSession
    @State private var path: [ImportSession.Step] = []

    var body: some View {
        NavigationStack(path: $path) {
            page(session.steps[0])
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Avbryt", role: .cancel) { dismiss() }
                    }
                }
                .navigationDestination(for: ImportSession.Step.self) { page($0) }
        }
        .interactiveDismissDisabled(session.isSaving)
    }

    @ViewBuilder
    private func page(_ step: ImportSession.Step) -> some View {
        Group {
            switch step {
            case .people: PeopleStep(session: session)
            case .categories: CategoriesStep(session: session)
            case .summary: SummaryStep(session: session)
            case .done: DoneStep(session: session) { dismiss() }
            }
        }
        .navigationTitle(title(step))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let next = session.step(after: step) {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Nästa") { path.append(next) }
                }
            } else if step == .summary {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Importera") {
                        Task { if await session.run() { path.append(.done) } }
                    }
                    .disabled(session.plan.transactions.isEmpty || session.isSaving)
                }
            }
        }
        .navigationBarBackButtonHidden(step == .done)
    }

    private func title(_ step: ImportSession.Step) -> String {
        guard let index = session.steps.firstIndex(of: step) else { return String(localized: "Klart") }
        return String(localized: "Steg \(index + 1) av \(session.steps.count)")
    }
}

private struct PeopleStep: View {
    @Bindable var session: ImportSession

    var body: some View {
        Form {
            Section {
                ForEach(session.analysis.unknownPeople) { name in
                    Picker(selection: session.person(name)) {
                        ForEach(session.importableMembers) { member in
                            Text(member.displayName).tag(CSVImportDecisions.Person.member(member.id))
                        }
                        Text("Hoppa över").tag(CSVImportDecisions.Person.skip)
                    } label: {
                        Text(name.name)
                        Text("\(name.rows) rader")
                    }
                }
            } header: {
                Text("Personer som inte finns i hushållet")
            } footer: {
                Text("Kanske en felstavning. Välj vem raderna gäller, eller hoppa över dem.")
            }
        }
    }
}

private struct CategoriesStep: View {
    @Bindable var session: ImportSession

    var body: some View {
        Form {
            Section {
                ForEach(session.analysis.unknownCategories) { name in
                    Picker(selection: session.category(name)) {
                        if session.canCreateCategories {
                            Text("Lägg till som ny kategori").tag(CSVImportDecisions.Category.create)
                        }
                        ForEach(session.categoryChoices) { category in
                            Text(category.displayName).tag(CSVImportDecisions.Category.existing(category.id))
                        }
                        Text("Utan kategori").tag(CSVImportDecisions.Category.uncategorized)
                    } label: {
                        Text(name.name)
                        Text("\(name.rows) rader")
                    }
                }
            } header: {
                Text("Kategorier som saknas")
            } footer: {
                Text(session.canCreateCategories
                     ? "Lägg till kategorin, lägg utgifterna i en befintlig kategori, eller importera dem utan kategori."
                     : "Lägg utgifterna i en befintlig kategori, eller importera dem utan kategori. Bara hushållets ägare kan lägga till kategorier.")
            }
        }
    }
}

private struct SummaryStep: View {
    let session: ImportSession

    var body: some View {
        let plan = session.plan
        Form {
            Section {
                LabeledContent("Nya transaktioner", value: "\(plan.transactions.count)")
                if !plan.categories.isEmpty {
                    LabeledContent("Nya kategorier", value: plan.categories.map(\.name).joined(separator: ", "))
                }
            } header: {
                Text(session.fileName)
            } footer: {
                if plan.transactions.isEmpty {
                    Text(plan.duplicates > 0 ? "Alla transaktioner i filen finns redan." : "Filen har inga transaktioner att importera.")
                }
            }

            if plan.duplicates + plan.invalidLines.count + plan.skippedPeople + plan.notAllowed > 0 {
                Section {
                    if plan.duplicates > 0 {
                        LabeledContent("Finns redan", value: "\(plan.duplicates)")
                    }
                    if !plan.invalidLines.isEmpty {
                        LabeledContent("Kunde inte läsas", value: "\(plan.invalidLines.count)")
                    }
                    if plan.skippedPeople > 0 {
                        LabeledContent("Okänd person", value: "\(plan.skippedPeople)")
                    }
                    if plan.notAllowed > 0 {
                        LabeledContent("Någon annans", value: "\(plan.notAllowed)")
                    }
                } header: {
                    Text("Hoppas över")
                } footer: {
                    Text(footer(plan))
                }
            }
        }
    }

    private func footer(_ plan: CSVImportPlan) -> String {
        var lines: [String] = []
        if plan.duplicates > 0 {
            lines.append(String(localized: "Transaktioner med samma datum, typ, belopp, kategori, beskrivning och person som redan finns hoppas över."))
        }
        if !plan.invalidLines.isEmpty {
            let rows = plan.invalidLines.prefix(10).map(String.init).joined(separator: ", ")
            lines.append(String(localized: "Rader som inte gick att läsa: \(rows)."))
        }
        if plan.notAllowed > 0 {
            lines.append(String(localized: "Andras transaktioner importeras bara av hushållets ägare."))
        }
        return lines.joined(separator: "\n\n")
    }
}

private struct DoneStep: View {
    let session: ImportSession
    let onClose: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Importen är klar", systemImage: "checkmark.circle")
        } description: {
            if let imported = session.imported {
                Text("\(imported.transactions) transaktioner lades till.")
                if imported.categories > 0 {
                    Text("\(imported.categories) nya kategorier lades till.")
                }
            }
        } actions: {
            Button("Klart", action: onClose)
                .buttonStyle(.borderedProminent)
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}
