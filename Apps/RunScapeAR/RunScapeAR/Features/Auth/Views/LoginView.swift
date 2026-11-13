import SwiftUI

struct LoginView: View {
    @Bindable var viewModel: AuthViewModel
    @State private var showsIntroduction = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                TrailBrand().padding(.top, 20)
                illustration
                VStack(alignment: .leading, spacing: 16) {
                    Text("Your routes.\nReady to explore.")
                        .font(.system(.largeTitle, design: .serif, weight: .medium))
                        .tracking(-1)
                        .foregroundStyle(TrailTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(
                        "Sign in with Strava to bring your saved routes into RunScape. "
                            + "Your next perspective is waiting."
                    )
                    .font(.body)
                    .foregroundStyle(TrailTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 16) {
                    Label("Read-only access. Your Strava data stays unchanged.", systemImage: "lock")
                    Label(
                        "Sign in securely with Strava. RunScape never sees your password.",
                        systemImage: "person.crop.circle.badge.checkmark"
                    )
                }
                .font(.footnote)
                .foregroundStyle(TrailTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .background(TrailTheme.canvas)
        .safeAreaInset(edge: .bottom, spacing: 0) { connectPanel }
        .sheet(isPresented: $showsIntroduction) {
            OnboardingView { showsIntroduction = false }
        }
    }

    private var illustration: some View {
        ZStack {
            TrailTheme.forest
            TrailContours(color: TrailTheme.cream)
            VStack {
                HStack {
                    Text("A DIFFERENT POINT OF VIEW")
                        .font(.system(.caption2, design: .monospaced))
                        .tracking(1.5)
                    Spacer()
                    Image(systemName: "location.north.circle")
                        .font(.title2.weight(.ultraLight))
                }
                Spacer()
                Image(systemName: "mountain.2")
                    .font(.system(size: 64, weight: .ultraLight))
                    .padding(26)
                    .background(TrailTheme.forest.opacity(0.75), in: Circle())
                Spacer()
                HStack {
                    Text("OUT THERE. RIGHT HERE.")
                        .font(.system(.caption2, design: .monospaced))
                        .tracking(1.2)
                    Spacer()
                    Image(systemName: "plus")
                }
            }
            .foregroundStyle(TrailTheme.cream)
            .padding(24)
        }
        .frame(height: 260)
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .accessibilityHidden(true)
    }

    private var connectPanel: some View {
        VStack(spacing: 14) {
            if let error = viewModel.errorMessage {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(TrailTheme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Button {
                Task { await viewModel.signIn() }
            } label: {
                HStack(spacing: 12) {
                    if viewModel.isLoading {
                        ProgressView().tint(TrailTheme.canvas)
                    }
                    Text(viewModel.isLoading ? "Connecting…" : "Connect with Strava")
                    Spacer()
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(TrailButtonStyle())
            .disabled(viewModel.isLoading)
            Button("New here? See how it works") { showsIntroduction = true }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(TrailTheme.ink)
                .frame(minHeight: 44)
                .disabled(viewModel.isLoading)
            Text("You'll continue to Strava to authorize your account.")
                .font(.caption)
                .foregroundStyle(TrailTheme.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .background(TrailTheme.canvas)
    }
}

#Preview {
    LoginView(viewModel: PreviewFactory.authViewModel())
}
