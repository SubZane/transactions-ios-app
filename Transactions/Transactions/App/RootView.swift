import SwiftUI

/// The tabs (docs/DESIGN.md, "Flikar"). Seeds and loads the household on first appearance.
struct RootView: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(AppErrorCenter.self) private var errors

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
            #if DEBUG
            await dependencies.bootstrap(withExamples: ExampleData.isRequestedAtLaunch)
            #else
            await dependencies.bootstrap()
            #endif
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
