import SwiftUI

/// The tabs (docs/DESIGN.md, "Flikar"). Seeds and loads the household on first appearance.
struct RootView: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(AppErrorCenter.self) private var errors
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if dependencies.isLoaded {
                TabView {
                    Tab("Översikt", systemImage: "house") {
                        OverviewView()
                    }
                    Tab("Mina", systemImage: "person") {
                        MyTransactionsView()
                    }
                    Tab("Statistik", systemImage: "chart.bar") {
                        PlaceholderScreen(title: "Statistik", phase: "Byggs i fas 6.")
                    }
                    Tab("Inställningar", systemImage: "gearshape") {
                        SettingsView()
                    }
                }
            } else {
                ProgressView()
            }
        }
        .task {
            #if DEBUG || STAGING
            // Never in a joined household: that data is someone else's.
            await dependencies.bootstrap(withExamples: ExampleData.isRequestedAtLaunch && dependencies.membership == nil)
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
}

/// Temporary content for a tab until its screen is built.
private struct PlaceholderScreen: View {
    let title: LocalizedStringKey
    let phase: LocalizedStringKey

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: "hammer", description: Text(phase))
                .navigationTitle(title)
        }
    }
}

#Preview {
    RootView()
        .appEnvironment(.preview)
}
