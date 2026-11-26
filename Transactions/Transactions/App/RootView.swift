import SwiftUI

/// The tabs (docs/DESIGN.md, "Flikar"). The screens themselves come in phase 1.
struct RootView: View {
    @Environment(AppErrorCenter.self) private var errors

    var body: some View {
        TabView {
            Tab("Översikt", systemImage: "house") {
                PlaceholderScreen(title: "Översikt")
            }
            Tab("Mina", systemImage: "person") {
                PlaceholderScreen(title: "Mina")
            }
            Tab("Statistik", systemImage: "chart.bar") {
                PlaceholderScreen(title: "Statistik")
            }
            Tab("Inställningar", systemImage: "gearshape") {
                PlaceholderScreen(title: "Inställningar")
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

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: "hammer", description: Text("Byggs i fas 1."))
                .navigationTitle(title)
        }
    }
}

#Preview {
    RootView()
        .environment(AppDependencies.preview)
        .environment(AppDependencies.preview.errors)
}
