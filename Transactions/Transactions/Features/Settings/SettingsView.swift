import CloudKit
import SwiftUI

/// The user's name, the household (sharing, categories), iCloud status, and debug tools in debug and staging
/// builds (docs/PLAN.md, chapter 8).
struct SettingsView: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(MemberStore.self) private var memberStore
    @Environment(CategoryStore.self) private var categoryStore
    @Environment(TransactionStore.self) private var transactionStore
    @State private var name = ""
    @State private var accountStatus: CKAccountStatus?
    @FocusState private var isEditingName: Bool

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    #if STAGING
                    Section {
                        Label("Staging – testdata, inte den riktiga appen", systemImage: "testtube.2")
                            .foregroundStyle(.orange)
                            .font(.subheadline.weight(.semibold))
                    }
                    #endif
    
                    Section {
                        TextField("Ditt namn", text: $name)
                            .textContentType(.givenName)
                            .focused($isEditingName)
                            .submitLabel(.done)
                            .onSubmit { Task { await saveName() } }
                    } header: {
                        Text("Mitt namn")
                    } footer: {
                        Text("Visas för din partner vid dina transaktioner.")
                    }
    
                    Section {
                        NavigationLink {
                            HouseholdView()
                        } label: {
                            Label(dependencies.membership == nil ? "Dela med din partner" : "Hushåll", systemImage: "person.2")
                        }
                        if categoryStore.canManage {
                            NavigationLink {
                                CategoriesView()
                            } label: {
                                Label("Kategorier", systemImage: "tag")
                            }
                            NavigationLink {
                                WebAppImportView()
                            } label: {
                                Label("Importera från webbappen", systemImage: "square.and.arrow.down")
                            }
                        } else {
                            Label("Kategorierna hanteras av hushållets ägare", systemImage: "tag")
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Hushåll")
                    }
    
                    Section {
                        ShareLink(
                            item: CSVFile(
                                data: CSVExport.data(transactionStore.transactions, categories: categoryStore.byID, members: memberStore.byID),
                                name: "Housebalance \(Day.today.string).csv"
                            ),
                            preview: SharePreview(Text("Transaktioner (CSV)"))
                        ) {
                            Label("Exportera transaktioner (CSV)", systemImage: "tablecells")
                        }
                        .disabled(transactionStore.transactions.isEmpty)
                    } footer: {
                        Text("Alla hushållets transaktioner som en fil för Numbers eller Excel.")
                    }
    
                    Section {
                        LabeledContent("iCloud", value: iCloudText)
                    } header: {
                        Text("Synk")
                    } footer: {
                        Text("Transaktionerna sparas på telefonen och synkas med ditt iCloud-konto.")
                    }
    
                    #if DEBUG || STAGING
                    Section("Felsökning") {
                        // Never in a joined household: that data is someone else's.
                        if dependencies.membership == nil {
                            Button("Lägg till exempeldata") {
                                Task {
                                    try? await ExampleData.add(to: dependencies.repositories, userRecordName: HouseholdSeeder.ownerUserRecordName)
                                    await dependencies.reload()
                                }
                            }
                        }
                        // Never in a joined household: the welcome screen is for the own one.
                    if dependencies.membership == nil {
                        Button("Visa välkomstskärmen") {
                            UserDefaults.standard.set(false, forKey: WelcomeView.completedKey)
                            UserDefaults.standard.set(true, forKey: WelcomeView.debugShowAgainKey)
                        }
                    }
                    Button("Hämta från iCloud nu") {
                            Task { await dependencies.refreshFromCloud() }
                        }
                    }
                    #endif
                }
                .warmRows()
            }
            .warmGroupedBackground()
            .navigationTitle("Inställningar")
            .onAppear { name = memberStore.me?.displayName ?? "" }
            .onChange(of: isEditingName) { _, editing in
                if !editing { Task { await saveName() } }
            }
            .task {
                guard dependencies.cloudSyncEngine != nil else { return }
                accountStatus = try? await CKContainer(identifier: CloudSyncEngine.containerIdentifier).accountStatus()
            }
        }
    }

    private var iCloudText: String {
        guard dependencies.cloudSyncEngine != nil else { return String(localized: "Av") }
        return switch accountStatus {
        case .available: String(localized: "Synkar")
        case .noAccount: String(localized: "Inte inloggad")
        case .restricted: String(localized: "Begränsad")
        case .temporarilyUnavailable: String(localized: "Inte tillgänglig just nu")
        case .couldNotDetermine, nil: String(localized: "Okänd")
        @unknown default: String(localized: "Okänd")
        }
    }

    private func saveName() async {
        if !(await memberStore.renameMe(to: name)) {
            name = memberStore.me?.displayName ?? ""
        }
    }
}

#Preview {
    SettingsView()
        .appEnvironment(.preview)
}
