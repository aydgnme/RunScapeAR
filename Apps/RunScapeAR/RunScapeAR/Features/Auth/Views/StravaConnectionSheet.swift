import SwiftUI

/// A shared sign-in surface so every connect action shows progress and errors.
struct StravaConnectionSheet: View {
    let viewModel: AuthViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            LoginView(viewModel: viewModel)
                .navigationTitle("Connect Strava")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                            .disabled(viewModel.isLoading)
                    }
                }
        }
        .interactiveDismissDisabled(viewModel.isLoading)
        .onChange(of: viewModel.isAuthenticated) { _, connected in
            if connected {
                dismiss()
            }
        }
    }
}
