import CloudKit
import SwiftUI
import UIKit

/// Settings → Hushåll: invite the partner to the own household, or leave the one the user joined
/// (docs/PLAN.md, 3.3). Ported from Reseppi's HouseholdSharingView.
struct HouseholdView: View {
    @Environment(AppSession.self) private var session
    @Environment(AppDependencies.self) private var dependencies
    @Environment(MemberStore.self) private var memberStore
    @State private var state: LoadState = .loading
    @State private var isConfirmingLeave = false
    @State private var sharingCoordinator = CloudSharingCoordinator()

    private enum LoadState {
        case loading
        case noAccount
        /// `share` is `nil` when nothing is shared (yet), or when iCloud couldn't be reached.
        case loaded(share: CKShare?)
    }

    /// The partner sees the owner's name, so it has to be set before inviting.
    private var hasName: Bool {
        guard let name = memberStore.me?.displayName else { return false }
        return !name.isEmpty && name != String(localized: "Jag")
    }

    var body: some View {
        List {
            Group {
                Section {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Label("Håll koll tillsammans", systemImage: "person.2.fill")
                            .font(.headline)
                        Text("Ni ser samma transaktioner och vem som ligger före. Ändringar synkas via iCloud.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, Theme.Spacing.xs)
                }
    
                switch state {
                case .loading:
                    Section { HStack { Spacer(); ProgressView(); Spacer() } }
                case .noAccount:
                    Section {
                        Label("Logga in på iCloud för att dela", systemImage: "icloud.slash")
                    } footer: {
                        Text("Hushållet delas via iCloud. Logga in i inställningarna på telefonen. Appen fungerar utan iCloud, men utan delning.")
                    }
                case .loaded(let share):
                    if let membership = session.membership {
                        joinedSections(share: share, membership: membership)
                    } else {
                        ownSections(share: share)
                    }
                }
            }
            .warmRows()
        }
        .warmGroupedBackground()
        .navigationTitle("Hushåll")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .onAppear {
            sharingCoordinator.onChange = { Task { await load() } }
        }
        .confirmationDialog("Lämna hushållet?", isPresented: $isConfirmingLeave, titleVisibility: .visible) {
            Button("Lämna", role: .destructive) { Task { _ = await session.leave() } }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text("Hushållets transaktioner finns kvar hos ägaren. Ditt eget hushåll visas igen.")
        }
    }

    // MARK: Own household

    @ViewBuilder
    private func ownSections(share: CKShare?) -> some View {
        Section {
            if hasName {
                ShareLink(
                    item: HouseholdInvite(sharing: session.sharing, existing: share) { created in
                        // "Hantera deltagare" and the list appear as soon as the share exists.
                        Task { @MainActor in state = .loaded(share: created) }
                    },
                    preview: SharePreview(Text("Hushållets ekonomi"))
                ) {
                    Label("Bjud in din partner", systemImage: "person.badge.plus")
                }
            } else {
                Label("Bjud in din partner", systemImage: "person.badge.plus")
                    .foregroundStyle(.secondary)
            }
            if let share {
                Button("Hantera deltagare", systemImage: "person.2") {
                    sharingCoordinator.present(share: share, container: session.sharing.container)
                }
            }
        } footer: {
            if hasName {
                Text("Den du bjuder in ser och lägger till transaktioner i ditt hushåll. Kategorierna hanterar du. Datan ligger i din iCloud.")
            } else {
                Text("Ange ditt namn under Inställningar först, så att din partner ser vem du är.")
            }
        }

        if let share {
            participantsSection(share)
        }
    }

    // MARK: Joined household

    @ViewBuilder
    private func joinedSections(share: CKShare?, membership: HouseholdMembership) -> some View {
        Section {
            Label {
                Text(share.map { "Du är med i hushållet som \($0.owner.displayName) delar." } ?? "Du är med i ett delat hushåll.")
            } icon: {
                Image(systemName: "house")
            }
        } footer: {
            Text("Ditt eget hushåll finns kvar och visas igen om du lämnar.")
        }

        if let share {
            participantsSection(share)
        }

        Section {
            Button("Lämna hushållet", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                isConfirmingLeave = true
            }
            .disabled(session.isSwitching)
        }
    }

    // MARK: Shared

    private func participantsSection(_ share: CKShare) -> some View {
        Section("Med i hushållet") {
            ForEach(share.participants.filter { $0.acceptanceStatus != .removed }, id: \.self) { participant in
                HStack {
                    Text(verbatim: participantName(participant))
                    Spacer()
                    Text(status(of: participant))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func participantName(_ participant: CKShare.Participant) -> String {
        // CloudKit often hides the current account's name. In the user's own household the owner is the user.
        if session.membership == nil, participant.role == .owner { return String(localized: "Du") }
        return participant.displayName
    }

    private func status(of participant: CKShare.Participant) -> LocalizedStringKey {
        if participant.role == .owner { return "Ägare" }
        switch participant.acceptanceStatus {
        case .pending: return "Inbjuden"
        case .accepted: return "Med"
        default: return ""
        }
    }

    private func load() async {
        guard dependencies.cloudSyncEngine != nil, await session.sharing.accountStatus() == .available else {
            state = .noAccount
            return
        }
        let share: CKShare? = if let membership = session.membership {
            try? await session.sharing.joinedShare(of: membership)
        } else {
            try? await session.sharing.ownShare()
        }
        state = .loaded(share: share)
    }
}

/// What the invite button shares: the household's existing share, or one created when the user picks how to send
/// the invitation.
private struct HouseholdInvite: Transferable {
    let sharing: HouseholdSharing
    let existing: CKShare?
    let onCreate: @Sendable (CKShare) -> Void

    static var transferRepresentation: some TransferRepresentation {
        CKShareTransferRepresentation { invite in
            if let existing = invite.existing {
                return .existing(existing, container: invite.sharing.container, allowedSharingOptions: HouseholdSharing.sharingOptions)
            }
            return .prepareShare(container: invite.sharing.container, allowedSharingOptions: HouseholdSharing.sharingOptions) {
                let share = try await invite.sharing.makeOwnShare()
                invite.onCreate(share)
                return share
            }
        }
    }
}

/// Shows Apple's participant management (remove someone, stop sharing). It's a UIKit view controller that must be
/// presented by itself, so it's presented from the top view controller.
@Observable
final class CloudSharingCoordinator: NSObject, UICloudSharingControllerDelegate {
    @ObservationIgnored var onChange: (() -> Void)?

    func present(share: CKShare, container: CKContainer) {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = self
        topViewController()?.present(controller, animated: true)
    }

    func itemTitle(for csc: UICloudSharingController) -> String? {
        (csc.share?[CKShare.SystemFieldKey.title] as? String) ?? String(localized: "Hushållets ekonomi")
    }

    func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
        onChange?()
    }

    func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
        onChange?()
    }

    func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
        onChange?()
    }

    private func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
