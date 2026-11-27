import SwiftUI

/// The tabs (docs/DESIGN.md, "Flikar"). Seeds and loads the household on first appearance.
struct RootView: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(AppErrorCenter.self) private var errors
    @Environment(\.scenePhase) private var scenePhase
    @Environment(MemberStore.self) private var memberStore
    @Environment(HouseholdSettingsStore.self) private var settingsStore
    @AppStorage(WelcomeView.completedKey) private var hasCompletedWelcome = false
    @AppStorage(WelcomeView.debugShowAgainKey) private var showsWelcomeAgain = false
    @State private var tab = RootView.initialTab

    enum AppTab: String { case overview, mine, statistics, settings }

    /// Debug and staging: `-initialTab statistics` opens another tab at launch (screenshots).
    private static var initialTab: AppTab {
        #if DEBUG || STAGING
        LaunchOptions.initialTab.flatMap(AppTab.init(rawValue:)) ?? .overview
        #else
        .overview
        #endif
    }

    var body: some View {
        Group {
            if showsWelcome {
                WelcomeView()
            } else if dependencies.isLoaded {
                TabView(selection: $tab) {
                    Tab("Översikt", systemImage: "house", value: AppTab.overview) {
                        OverviewView()
                    }
                    Tab("Mina", systemImage: "person", value: AppTab.mine) {
                        MyTransactionsView()
                    }
                    Tab("Statistik", systemImage: "chart.bar", value: AppTab.statistics) {
                        StatisticsView()
                    }
                    Tab("Inställningar", systemImage: "gearshape", value: AppTab.settings) {
                        SettingsView()
                    }
                }
                // Amounts are formatted with the household's currency (`Formatters.currencyCode`), which views don't
                // observe; a new currency draws everything again.
                .id(settingsStore.currencyCode)
            } else {
                ProgressView()
            }
        }
        .task {
            #if DEBUG || STAGING
            // Never in a joined household: that data is someone else's.
            await dependencies.bootstrap(withExamples: LaunchOptions.exampleData && dependencies.membership == nil)
            #else
            await dependencies.bootstrap()
            #endif
        }
        // Silent pushes aren't guaranteed, so the app also fetches when it becomes active.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, dependencies.isLoaded {
                Task { await dependencies.refreshFromCloud() }
            }
        }
        .animation(.smooth, value: showsWelcome)
        .alert(
            "Något gick fel",
            isPresented: Binding(get: { errors.current != nil }, set: { if !$0 { errors.dismissCurrent() } }),
            presenting: errors.current
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    /// Once, in the user's own household, until they've given their name. Someone who joined a household chose
    /// their name on the join screen; someone who already renamed themselves skips it.
    private var showsWelcome: Bool {
        guard dependencies.isLoaded, dependencies.membership == nil else { return false }
        #if DEBUG || STAGING
        if showsWelcomeAgain { return true }
        if LaunchOptions.exampleData { return false }
        #endif
        guard !hasCompletedWelcome else { return false }
        return memberStore.me?.hasDefaultName == true
    }
}

#Preview {
    RootView()
        .appEnvironment(.preview)
}
