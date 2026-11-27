import SwiftUI

/// The first screen in the user's own household (docs/DESIGN.md, "Login" → Välkommen): no account or password,
/// iCloud handles that, just the name the partner will see. Green full screen, like the concept's login.
struct WelcomeView: View {
    static let completedKey = "hasCompletedWelcome"
    /// Debug and staging: Inställningar → Felsökning shows the screen again, whatever the name is.
    static let debugShowAgainKey = "debugShowWelcomeAgain"

    @Environment(MemberStore.self) private var memberStore
    @Environment(HouseholdSettingsStore.self) private var settingsStore
    @AppStorage(WelcomeView.completedKey) private var hasCompleted = false
    @State private var name = ""
    @State private var currency = Currency.suggested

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
                    // Never cut short when the keyboard takes the space.
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Vad heter du?")
                    .font(.subheadline.weight(.semibold))
                HStack(spacing: Theme.Spacing.s) {
                    TextField("", text: $name, prompt: Text("Ditt förnamn").foregroundStyle(.white.opacity(0.6)))
                        .textContentType(.givenName)
                        .submitLabel(.done)
                        .onSubmit { Task { await finish() } }
                        .padding(Theme.Spacing.m)
                        .background(.white.opacity(0.18), in: .rect(cornerRadius: Theme.Radius.row))
                    Button {
                        Task { await finish() }
                    } label: {
                        Image(systemName: "arrow.right")
                            .font(.headline)
                            .frame(width: 50, height: 50)
                            .background(Theme.Colors.wheat, in: .rect(cornerRadius: Theme.Radius.row))
                            .foregroundStyle(Theme.Colors.brandDeep)
                    }
                    .buttonStyle(.plain)
                    .disabled(trimmedName.isEmpty)
                    .opacity(trimmedName.isEmpty ? 0.5 : 1)
                    .accessibilityLabel(Text("Kom igång"))
                }
                Text("Din partner ser namnet vid dina transaktioner.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                // One currency for the household; it can be changed later in Inställningar.
                Menu {
                    Picker("Valuta", selection: $currency) {
                        ForEach(Currency.choices(including: currency), id: \.self) { code in
                            Text(Currency.name(of: code)).tag(code)
                        }
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text("Valuta: \(currency)")
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.Colors.wheat)
                }
                .padding(.top, Theme.Spacing.s)
            }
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
        .onAppear { currency = settingsStore.currencyCode }
    }

    private func finish() async {
        guard !trimmedName.isEmpty, await memberStore.renameMe(to: trimmedName) else { return }
        await settingsStore.setCurrency(currency)
        UserDefaults.standard.removeObject(forKey: Self.debugShowAgainKey)
        hasCompleted = true
    }
}

#Preview {
    WelcomeView()
        .appEnvironment(.preview)
}
