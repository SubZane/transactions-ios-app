import SwiftUI

/// Phase 1: the user's name, and example data in debug builds. Household sharing, categories and import come in
/// later phases (docs/PLAN.md, chapter 8).
struct SettingsView: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(MemberStore.self) private var memberStore
    @State private var name = ""
    @FocusState private var isEditingName: Bool

    var body: some View {
        NavigationStack {
            Form {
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

                #if DEBUG
                Section("Felsökning") {
                    Button("Lägg till exempeldata") {
                        Task {
                            try? await ExampleData.add(to: dependencies.repositories, userRecordName: HouseholdSeeder.ownerUserRecordName)
                            await dependencies.reload()
                        }
                    }
                }
                #endif
            }
            .navigationTitle("Inställningar")
            .onAppear { name = memberStore.me?.displayName ?? "" }
            .onChange(of: isEditingName) { _, editing in
                if !editing { Task { await saveName() } }
            }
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
