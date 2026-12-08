import SwiftUI
import UniformTypeIdentifiers

/// Settings → Importera från webbappen, owner only (docs/PLAN.md, chapter 6): pick the JSON from
/// `scripts/export_webapp.php`, choose who is who, import, and compare the totals with the export.
struct WebAppImportView: View {
    @Environment(\.currencyCode) private var currencyCode
    @Environment(WebAppImportService.self) private var webAppImport
    @Environment(MemberStore.self) private var memberStore
    @State private var isPickingFile = false
    @State private var export: WebAppExport?
    @State private var options = WebAppImportOptions()
    @State private var loadError: String?
    @State private var isImporting = false
    @State private var result: WebAppImportService.Result?

    var body: some View {
        Form {
            Group {
                Section {
                    Text("Exportera webbappens databas med `scripts/export_webapp.php` och välj JSON-filen här. Importen kan köras flera gånger utan dubbletter.")
                        .font(.subheadline)
                    Button(export == nil ? "Välj exportfil" : "Välj en annan fil", systemImage: "doc.badge.arrow.up") {
                        isPickingFile = true
                    }
                } footer: {
                    if let loadError { Text(loadError).foregroundStyle(.red) }
                }
    
                if let export {
                    peopleSection(export)
                    categoriesSection(export)
                    Section {
                        Button {
                            Task { await runImport(export) }
                        } label: {
                            HStack {
                                Text("Importera \(export.transactions.count) transaktioner")
                                if isImporting { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(isImporting || !options.targets.values.contains(.me))
                    } footer: {
                        Text("Allt synkas till din iCloud. Din partner ser det när hen har gått med i hushållet.")
                    }
                }
    
                if let result {
                    resultSection(result)
                }
            }
            .warmRows()
        }
        .warmGroupedBackground()
        .navigationTitle("Importera från webbappen")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.json]) { picked in
            load(picked)
        }
    }

    // MARK: Sections

    private func peopleSection(_ export: WebAppExport) -> some View {
        Section {
            ForEach(export.users) { user in
                Picker(selection: target(for: user.id)) {
                    Text("Jag").tag(WebAppImportOptions.Target.me)
                    Text("Min partner").tag(WebAppImportOptions.Target.partner)
                    Text("Hoppa över").tag(WebAppImportOptions.Target.skip)
                } label: {
                    VStack(alignment: .leading) {
                        Text(verbatim: "\(user.firstname) \(user.surname)")
                        Text("\(export.transactions.filter { $0.userID == user.id }.count) transaktioner")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Vem är vem")
        } footer: {
            Text("Din partners transaktioner sparas på en platshållare. När hen går med i hushållet kopplar hen ihop sig med den.")
        }
    }

    @ViewBuilder
    private func categoriesSection(_ export: WebAppExport) -> some View {
        let unknown = export.categories.filter { BuiltInCategories.legacyNames[$0.name] == nil }
        if !unknown.isEmpty {
            Section {
                ForEach(unknown) { category in
                    Toggle(isOn: asWithdrawal(category.id)) {
                        VStack(alignment: .leading) {
                            Text(verbatim: category.name)
                            Text(options.categoriesAsWithdrawals.contains(category.id) ? "Blir uttag" : "Skapas som kategori")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Kategorier som saknas i appen")
            } footer: {
                Text("Slå på för att göra kategorins utgifter till uttag i stället. Övriga kategorier kopplas till appens egna.")
            }
        }
    }

    private func resultSection(_ result: WebAppImportService.Result) -> some View {
        Section {
            LabeledContent("Importerade", value: "\(result.imported)")
            if result.skipped > 0 { LabeledContent("Hoppade över", value: "\(result.skipped)") }
            if result.createdCategories > 0 { LabeledContent("Nya kategorier", value: "\(result.createdCategories)") }
            ForEach(result.checks) { check in
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Label(check.name, systemImage: check.matches ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(check.matches ? .green : .orange)
                    Text("Netto \(Formatters.amount(check.actual.net, currencyCode: currencyCode)) · utgifter \(Formatters.amount(check.actual.expenses, currencyCode: currencyCode)) · uttag \(Formatters.amount(check.actual.withdrawals, currencyCode: currencyCode))")
                        .font(.caption)
                    if !check.matches {
                        Text("Exporten: netto \(Formatters.amount(check.expected.net, currencyCode: currencyCode))")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
        } header: {
            Text("Resultat")
        } footer: {
            Text(result.allMatch
                 ? "Summorna stämmer med exporten. Jämför gärna med webbappen innan den stängs."
                 : "Summorna skiljer sig från exporten. Kontrollera innan webbappen stängs.")
        }
    }

    // MARK: Actions

    private func target(for user: Int) -> Binding<WebAppImportOptions.Target> {
        Binding(get: { options.targets[user] ?? .skip }, set: { options.targets[user] = $0 })
    }

    private func asWithdrawal(_ category: Int) -> Binding<Bool> {
        Binding(
            get: { options.categoriesAsWithdrawals.contains(category) },
            set: { isOn in
                if isOn { options.categoriesAsWithdrawals.insert(category) } else { options.categoriesAsWithdrawals.remove(category) }
            }
        )
    }

    private func load(_ picked: Result<URL, Error>) {
        loadError = nil
        result = nil
        do {
            let url = try picked.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let loaded = try WebAppExport.decode(try Data(contentsOf: url))
            export = loaded
            options = .suggested(for: loaded, myName: memberStore.me?.displayName ?? "")
        } catch {
            export = nil
            loadError = error.localizedDescription
        }
    }

    private func runImport(_ export: WebAppExport) async {
        isImporting = true
        defer { isImporting = false }
        result = await webAppImport.importFromWebApp(export, options: options)
    }
}
