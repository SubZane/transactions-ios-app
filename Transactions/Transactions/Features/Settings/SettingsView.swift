import CloudKit
import SwiftUI

/// The user's name, the household (sharing, categories), iCloud status, and debug tools in debug and staging
/// builds (docs/PLAN.md, chapter 8).
struct SettingsView: View {
    @Environment(HouseholdLoader.self) private var loader
    @Environment(MemberService.self) private var memberService
    @Environment(SyncStatus.self) private var syncStatus
    @Environment(\.householdMembership) private var membership
    @Environment(MemberStore.self) private var memberStore
    @Environment(CategoryStore.self) private var categoryStore
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(HouseholdSettingsStore.self) private var settingsStore
    @State private var name = ""
    @State private var accountStatus: CKAccountStatus?
    @State private var isConfirmingErase = false
    @State private var language = AppLanguage.current()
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
                            Label(membership == nil ? "Dela med din partner" : "Hushåll", systemImage: "person.2")
                        }
                        if memberService.canMergeMembers {
                            NavigationLink {
                                MembersView()
                            } label: {
                                LabeledContent {
                                    if memberStore.members.count > 2 {
                                        Text("\(memberStore.members.count)").foregroundStyle(.orange)
                                    }
                                } label: {
                                    Label("Personer", systemImage: "person.crop.circle")
                                }
                            }
                        }
                        if categoryStore.canManage {
                            NavigationLink {
                                CategoriesView()
                            } label: {
                                Label("Kategorier", systemImage: "tag")
                            }
                        } else {
                            Label("Kategorierna hanteras av hushållets ägare", systemImage: "tag")
                                .foregroundStyle(.secondary)
                        }
                        if settingsStore.canManage {
                            Picker(selection: Binding(
                                get: { settingsStore.currencyCode },
                                set: { code in Task { await settingsStore.setCurrency(code) } }
                            )) {
                                ForEach(Currency.choices(including: settingsStore.currencyCode), id: \.self) { code in
                                    Text(Currency.name(of: code)).tag(code)
                                }
                            } label: {
                                Label("Valuta", systemImage: "banknote")
                            }
                        } else {
                            LabeledContent {
                                Text(Currency.name(of: settingsStore.currencyCode))
                            } label: {
                                Label("Valuta", systemImage: "banknote")
                            }
                        }
                    } header: {
                        Text("Hushåll")
                    } footer: {
                        Text(settingsStore.canManage
                             ? "Valutan gäller hela hushållet. Beloppen räknas inte om när du byter."
                             : "Valutan väljs av hushållets ägare.")
                    }
    
                    Section {
                        ShareLink(
                            item: CSVFile(
                                transactions: transactionStore.transactions, categories: categoryStore.byID,
                                members: memberStore.byID, name: "\(String(localized: "Housebalance")) \(Day.today.string).csv"
                            ),
                            preview: SharePreview(Text("Transaktioner (CSV)"))
                        ) {
                            Label("Exportera transaktioner", systemImage: "square.and.arrow.up")
                        }
                        .disabled(transactionStore.transactions.isEmpty)
                        ImportTransactionsButton()
                    } header: {
                        Text("Exportera och importera")
                    } footer: {
                        Text("Alla hushållets transaktioner som en CSV-fil för Numbers eller Excel. Importen läser samma format och hoppar över transaktioner som redan finns.")
                    }
    
                    Section {
                        LabeledContent("iCloud", value: iCloudText)
                        if syncStatus.isEnabled, accountStatus == .available {
                            LabeledContent("Senast synkad") {
                                if let lastSync = syncStatus.lastSync {
                                    Text(lastSync, format: .relative(presentation: .named))
                                } else {
                                    Text("Inte än")
                                }
                            }
                            if syncStatus.hasPendingChanges {
                                Label("Ändringar väntar på att skickas", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.footnote)
                                    .foregroundStyle(.orange)
                            }
                        }
                    } header: {
                        Text("Synk")
                    } footer: {
                        Text("Transaktionerna sparas på telefonen och synkas med ditt iCloud-konto.")
                    }

                    Section {
                        Picker(selection: Binding(
                            get: { language },
                            set: { choice in
                                language = choice
                                AppLanguage.set(choice)
                            }
                        )) {
                            ForEach(AppLanguage.allCases) { choice in
                                if let name = choice.nativeName {
                                    Text(verbatim: name).tag(choice)
                                } else {
                                    Text("Automatiskt").tag(choice)
                                }
                            }
                        } label: {
                            Label("Språk", systemImage: "globe")
                        }
                    } footer: {
                        Text(language == AppLanguage.atLaunch
                             ? "Gäller bara appen. Automatiskt följer telefonens språk."
                             : "Starta om appen för att byta språk.")
                    }

                    Section {
                        LabeledContent("Version", value: AppVersionInfo.current)
                    }

                    #if DEBUG || STAGING
                    Section("Felsökning") {
                        // Never in a joined household: that data is someone else's.
                        if membership == nil {
                            Button("Lägg till exempeldata") {
                                Task { await loader.addExamples() }
                            }
                        }
                        // Never in a joined household: the welcome screen is for the own one.
                    if membership == nil {
                        Button("Visa välkomstskärmen") {
                            UserDefaults.standard.set(false, forKey: WelcomeView.completedKey)
                            UserDefaults.standard.set(true, forKey: WelcomeView.debugShowAgainKey)
                        }
                    }
                    Button("Hämta från iCloud nu") {
                            Task { await loader.refreshFromCloud() }
                        }
                        // Never in a joined household: that data is someone else's.
                        if membership == nil {
                            Button("Rensa all data", role: .destructive) { isConfirmingErase = true }
                                .confirmationDialog("Rensa all data?", isPresented: $isConfirmingErase, titleVisibility: .visible) {
                                    Button("Rensa all data", role: .destructive) {
                                        Task { await loader.eraseAll() }
                                    }
                                } message: {
                                    Text("Alla transaktioner, personer utom du och kategorier du har lagt till tas bort, här och i iCloud. De inbyggda kategorierna återställs.")
                                }
                        }
                    }
                    #endif
                }
                .warmRows()
            }
            .warmGroupedBackground()
            .navigationTitle("Inställningar")
            .onAppear { name = memberStore.me?.displayName ?? "" }
            // A name changed on another device (or loaded after the tab appeared) shows up, unless the user is typing.
            .onChange(of: memberStore.me?.displayName) { _, newName in
                if !isEditingName { name = newName ?? "" }
            }
            .onChange(of: isEditingName) { _, editing in
                if !editing { Task { await saveName() } }
            }
            .task {
                guard syncStatus.isEnabled else { return }
                accountStatus = try? await CKContainer(identifier: CloudSyncEngine.containerIdentifier).accountStatus()
            }
        }
    }

    private var iCloudText: String {
        guard syncStatus.isEnabled else { return String(localized: "Av") }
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
