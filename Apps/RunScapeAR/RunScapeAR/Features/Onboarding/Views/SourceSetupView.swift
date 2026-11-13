import DataLayer
import SwiftUI

struct SourceSetupView: View {
    let auth: AuthViewModel
    let health: HealthAccessViewModel
    let onConnectStrava: () -> Void
    let onContinue: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                TrailBrand().padding(.top, 20)
                VStack(alignment: .leading, spacing: 14) {
                    Text("Start with\nyour own adventures.")
                        .font(.system(.largeTitle, design: .serif, weight: .medium))
                        .tracking(-0.8)
                    Text("Choose where your routes come from. You can connect either source now or later in Settings.")
                        .font(.body)
                        .foregroundStyle(TrailTheme.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                healthCard
                TrailSourceCard(
                    icon: "point.topleft.down.to.point.bottomright.curvepath", title: "Strava",
                    status: auth.isAuthenticated
                        ? "Connected. Your routes and recent activities will appear in your library."
                        : "Bring your saved routes and recent outdoor activities into 3D."
                ) {
                    if auth.isAuthenticated {
                        Label("Connected", systemImage: "checkmark.circle")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(TrailTheme.ink)
                    } else {
                        Button("Connect with Strava", action: onConnectStrava)
                            .buttonStyle(TrailButtonStyle(secondary: true))
                    }
                }
                Label("Read-only access. Nothing is posted or changed in your accounts.", systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(TrailTheme.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(TrailTheme.ink)
        .background(TrailTheme.canvas)
        .safeAreaInset(edge: .bottom) {
            Button(action: onContinue) {
                HStack {
                    Text("Continue to library")
                    Spacer()
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(TrailButtonStyle())
            .disabled(health.isLoading || auth.isLoading)
            .padding(24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
            .background(TrailTheme.canvas)
        }
        .task { await health.refresh() }
    }

    private var healthCard: some View {
        TrailSourceCard(icon: "heart.text.square", title: "Apple Fitness", status: healthDescription) {
            if health.state == .notDetermined {
                Button {
                    Task { await health.requestIfNeeded() }
                } label: {
                    HStack {
                        if health.isLoading {
                            ProgressView()
                        }
                        Text(health.isLoading ? "Requesting access…" : "Choose Health permissions")
                    }
                }
                .buttonStyle(TrailButtonStyle(secondary: true))
                .disabled(health.isLoading)
            } else if health.state == .requested {
                Label("Permissions requested", systemImage: "checkmark.circle")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(TrailTheme.ink)
            }
            if let error = health.errorMessage {
                Text(error).font(.footnote).foregroundStyle(TrailTheme.accent)
            }
        }
    }

    private var healthDescription: String {
        switch health.state {
        case .unavailable:
            "Apple Health isn't available here. You can connect Strava or continue without a source."
        case .notDetermined:
            "Read outdoor workouts and GPS routes saved by Apple Watch and other fitness apps."
        case .requested:
            "Workouts you've chosen to share will appear in your library. You can change permissions in Settings."
        }
    }
}

#Preview {
    SourceSetupView(
        auth: PreviewFactory.authViewModel(), health: PreviewFactory.healthAccessViewModel(),
        onConnectStrava: {}, onContinue: {}
    )
}
