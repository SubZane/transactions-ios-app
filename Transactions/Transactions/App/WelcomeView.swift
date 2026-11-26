import SwiftUI

/// The first screen in the user's own household (docs/DESIGN.md, "Login" → Välkommen): no account or password,
/// iCloud handles that, just the name the partner will see. Green full screen, like the concept's login.
struct WelcomeView: View {
    static let completedKey = "hasCompletedWelcome"

    @Environment(MemberStore.self) private var memberStore
    @AppStorage(WelcomeView.completedKey) private var hasCompleted = false
    @State private var name = ""
    @FocusState private var isEditing: Bool

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: Theme.Spacing.xl) {
            Spacer()
            Image(systemName: "scalemass.fill")
                .font(.system(size: 56, weight: .semibold))
                .frame(width: 120, height: 120)
                .background(.white.opacity(0.14), in: .circle)
                .overlay(Circle().strokeBorder(.white.opacity(0.25)))
                .accessibilityHidden(true)
            VStack(spacing: Theme.Spacing.s) {
                Text("Housebalance")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("Logga utgifter och uttag tillsammans och se vem som ligger före.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer()
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Vad heter du?")
                    .font(.subheadline.weight(.semibold))
                TextField("", text: $name, prompt: Text("Ditt förnamn").foregroundStyle(.white.opacity(0.6)))
                    .textContentType(.givenName)
                    .submitLabel(.done)
                    .focused($isEditing)
                    .onSubmit { Task { await finish() } }
                    .padding(Theme.Spacing.m)
                    .background(.white.opacity(0.18), in: .rect(cornerRadius: Theme.Radius.row))
                Text("Din partner ser namnet vid dina transaktioner.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }
            Button {
                Task { await finish() }
            } label: {
                Text("Kom igång")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.m)
                    .background(.white, in: .rect(cornerRadius: Theme.Radius.row))
                    .foregroundStyle(Theme.Colors.brandDeep)
            }
            .buttonStyle(.plain)
            .disabled(trimmedName.isEmpty)
            .opacity(trimmedName.isEmpty ? 0.6 : 1)
            Text("Har du fått en inbjudan? Öppna länken från din partner, så går du med i hushållet.")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.75))
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.bottom, Theme.Spacing.l)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            LinearGradient(colors: [Theme.Colors.brand, Theme.Colors.brandDeep], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .statusBarStyle(.lightContent)
        .sensoryFeedback(.success, trigger: hasCompleted)
    }

    private func finish() async {
        guard !trimmedName.isEmpty, await memberStore.renameMe(to: trimmedName) else { return }
        hasCompleted = true
    }
}

#Preview {
    WelcomeView()
        .appEnvironment(.preview)
}
