import DataLayer
import SwiftUI

struct SettingsView: View {
    let auth: AuthViewModel
    let health: HealthAccessViewModel
    @State private var showsStravaConnection = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    TrailSectionHeading(
                        title: "Data sources",
                        subtitle: "RunScape AR only reads your workouts. Nothing is written back."
                    )
                    healthSection
                    stravaSection
                }
                .padding(24)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(TrailTheme.canvas)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await health.refresh() }
        }
        .tint(TrailTheme.ink)
        .sheet(isPresented: $showsStravaConnection) {
            StravaConnectionSheet(viewModel: auth)
        }
    }

    private var healthSection: some View {
        TrailSourceCard(
            icon: "heart.text.square",
            title: "Apple Fitness",
            status: healthStatus
        ) {
            switch health.state {
            case .unavailable:
                EmptyView()
            case .notDetermined:
                Button("Allow access to workouts") {
                    Task { await health.requestIfNeeded() }
                }
                .buttonStyle(TrailButtonStyle())
            case .requested:
                Button("Manage Health permissions") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                .buttonStyle(TrailButtonStyle(secondary: true))
            }
            if let error = health.errorMessage {
                Text(error).font(.footnote).foregroundStyle(TrailTheme.accent)
            }
        }
        .disabled(health.isLoading)
    }

    private var healthStatus: String {
        switch health.state {
        case .unavailable:
            "Apple Health isn't available on this device."
        case .notDetermined:
            "Read your outdoor workouts and their GPS routes."
        case .requested:
            "Access was requested. Change which data is shared in Settings › Health › Data Access & Devices."
        }
    }

    private var stravaSection: some View {
        TrailSourceCard(
            icon: "point.topleft.down.to.point.bottomright.curvepath",
            title: "Strava",
            status: auth.isAuthenticated
                ? "Connected. Your saved routes and activities appear in the library."
                : "Optional. Connect to add your saved routes and Strava activities."
        ) {
            if auth.isAuthenticated {
                Button("Disconnect Strava", role: .destructive) {
                    Task { await auth.signOut() }
                }
                .buttonStyle(TrailButtonStyle(secondary: true))
            } else {
                Button {
                    showsStravaConnection = true
                } label: {
                    if auth.isLoading {
                        ProgressView()
                    } else {
                        Text("Connect Strava")
                    }
                }
                .buttonStyle(TrailButtonStyle())
            }
            if let error = auth.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(TrailTheme.accent)
            }
        }
        .disabled(auth.isLoading)
    }
}

#Preview {
    SettingsView(auth: PreviewFactory.authViewModel(), health: PreviewFactory.healthAccessViewModel())
}
