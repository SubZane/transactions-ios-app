import SwiftUI

/// Shown when the database can't be opened. The file isn't touched, so "Försök igen" can still succeed.
struct DatabaseErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Databasen kunde inte öppnas", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Försök igen", action: retry)
                .buttonStyle(.borderedProminent)
        }
    }
}

#Preview {
    DatabaseErrorView(message: "Filen är skadad.") {}
}
