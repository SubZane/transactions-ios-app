import CloudKit
import SwiftUI

/// Joining someone's household changes what the app shows, so the explanation comes before the button
/// (docs/PLAN.md, 3.3). The user also picks the name their partner will see.
struct JoinHouseholdView: View {
    let invitation: AppSession.Invitation
    @Environment(AppSession.self) private var session
    @State private var name = ""
    @State private var ownTransactions = 0
    @State private var ownParticipants: [String] = []
    @State private var isReady = false

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                            Text("Gå med i hushållet som \(invitation.ownerName) delar?")
                                .font(.title2.bold())
                            Text("Ni loggar utgifter och uttag tillsammans och ser vem som ligger före.")
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, Theme.Spacing.xs)
                    }
    
                    Section {
                        TextField("Ditt namn", text: $name)
                            .textContentType(.givenName)
                    } header: {
                        Text("Ditt namn")
                    } footer: {
                        Text("Visas för \(invitation.ownerName) vid dina transaktioner.")
                    }
    
                    if session.membership == nil {
                        if !ownParticipants.isEmpty {
                            Section {
                                Label {
                                    Text("\(ownParticipants.formatted(.list(type: .and))) förlorar tillgången till ditt hushåll om du går med.")
                                } icon: {
                                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                                }
                            }
                        }
                        if ownTransactions > 0 {
                            Section {
                                Text("Dina \(ownTransactions) transaktioner i ditt eget hushåll finns kvar på telefonen och i din iCloud, men syns inte medan du är med i \(invitation.ownerName)s hushåll.")
                            } header: {
                                Text("Det här finns kvar")
                            }
                        }
                    } else {
                        Section {
                            Text("Du lämnar hushållet du är med i nu.")
                        }
                    }
    
                    Section {
                        Button(ownParticipants.isEmpty ? "Gå med" : "Gå med ändå") {
                            Task { await session.join(invitation, displayName: trimmedName) }
                        }
                        .frame(maxWidth: .infinity)
                        .disabled(!isReady || trimmedName.isEmpty || session.isSwitching)
                    }
                }
                .warmRows()
            }
            .warmGroupedBackground()
            .navigationTitle("Gå med i hushållet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { session.invitation = nil }
                        .accessibilityLabel(Text("Avbryt"))
                        .disabled(session.isSwitching)
                }
            }
            .task { await loadSummary() }
        }
        .interactiveDismissDisabled(session.isSwitching)
        // A plain form over the green screens: back to the system's status bar style while it's shown.
        .statusBarStyle(.default)
    }

    private func loadSummary() async {
        if name.isEmpty {
            name = invitation.suggestedName
            if name.isEmpty, let me = session.dependencies?.memberStore.me, me.displayName != String(localized: "Jag") {
                name = me.displayName
            }
        }
        if session.membership == nil, let dependencies = session.dependencies {
            await dependencies.bootstrap()
            ownTransactions = dependencies.transactionStore.transactions.count
            if dependencies.cloudSyncEngine != nil {
                ownParticipants = (try? await session.sharing.ownShare())?.participants
                    .filter { $0.role != .owner && $0.acceptanceStatus != .removed }
                    .map(\.displayName) ?? []
            }
        }
        isReady = true
    }
}
