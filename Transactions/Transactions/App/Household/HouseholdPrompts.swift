import SwiftUI

/// The questions about households, shown over the whole app: an opened invitation, a household that's no longer
/// shared, a notice, and a progress overlay while switching. As in Reseppi.
private struct HouseholdPrompts: ViewModifier {
    @Bindable var session: AppSession

    func body(content: Content) -> some View {
        content
            .overlay {
                if session.isSwitching {
                    ZStack {
                        Color.black.opacity(0.25).ignoresSafeArea()
                        ProgressView("Byter hushåll…")
                            .padding(Theme.Spacing.l)
                            .background(.regularMaterial, in: .rect(cornerRadius: Theme.Radius.card))
                    }
                    .transition(.opacity)
                }
            }
            .fullScreenCover(item: $session.invitation) { invitation in
                JoinHouseholdView(invitation: invitation)
            }
            .alert("Hushållet delas inte längre med dig", isPresented: $session.isHouseholdLost) {
                Button("OK") { Task { await session.finishLostHousehold() } }
            } message: {
                Text("Ägaren har slutat dela eller tagit bort dig. Ditt eget hushåll visas igen, med det du hade där.")
            }
            .alert(
                Text(session.notice ?? ""),
                isPresented: Binding(get: { session.notice != nil }, set: { if !$0 { session.notice = nil } })
            ) {
                Button("OK", role: .cancel) {}
            }
    }
}

extension View {
    func householdPrompts(_ session: AppSession) -> some View {
        modifier(HouseholdPrompts(session: session))
    }
}
