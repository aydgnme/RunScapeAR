import SwiftUI

struct OnboardingView: View {
    let onComplete: () -> Void
    @State private var page = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack {
                    TrailBrand()
                    Spacer()
                    Button("Skip", action: onComplete)
                        .font(.subheadline.weight(.medium))
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityHint("Go to your library")
                }
                .padding(.top, 12)
                illustration
                VStack(alignment: .leading, spacing: 16) {
                    Text(page == 0 ? "A new way to\nknow your route." : "Take the trail\noff the screen.")
                        .font(.system(.largeTitle, design: .serif, weight: .medium))
                        .tracking(-0.8)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(pageDescription)
                        .font(.body)
                        .foregroundStyle(TrailTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Label(
                        page == 0 ? "Your workouts stay yours. We only read them." :
                            "Next, choose which data sources to connect. "
                            + "Camera access is requested only when you open AR.",
                        systemImage: page == 0 ? "lock" : "camera"
                    )
                    .font(.footnote)
                    .foregroundStyle(TrailTheme.secondary)
                    .padding(.top, 8)
                }
                .id(page)
                .transition(.opacity)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(TrailTheme.ink)
        .background(TrailTheme.canvas)
        .safeAreaInset(edge: .bottom, spacing: 0) { navigation }
    }

    private var pageDescription: String {
        if page == 0 {
            "Bring your Apple Fitness workouts and Strava routes into 3D. Follow every turn, "
                + "explore the climbs, and see the terrain from a new angle."
        } else {
            "Place a route on a table or floor. Move around it, look closer, "
                + "and make the landscape part of your space."
        }
    }

    private var illustration: some View {
        ZStack {
            TrailTheme.forest
            TrailContours(color: TrailTheme.cream)
            VStack(spacing: 0) {
                Text(page == 0 ? "01 / FIND YOUR PERSPECTIVE" : "02 / MAKE SPACE FOR ADVENTURE")
                    .font(.system(.caption2, design: .monospaced))
                    .tracking(1.2)
                Spacer(minLength: 0)
                Image(systemName: page == 0 ? "point.topleft.down.to.point.bottomright.curvepath" : "arkit")
                    .font(.system(size: 76, weight: .ultraLight))
                    .frame(width: 150, height: 150)
                    .background(TrailTheme.forest.opacity(0.8), in: RoundedRectangle(cornerRadius: 40))
                Spacer(minLength: 0)
                Text(page == 0 ? "EVERY TURN. EVERY CLIMB." : "OUT THERE. RIGHT HERE.")
                    .font(.system(.caption2, design: .monospaced))
                    .tracking(1.2)
            }
            .foregroundStyle(TrailTheme.cream)
            .padding(24)
        }
        .frame(height: 280)
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .accessibilityHidden(true)
    }

    private var navigation: some View {
        VStack(spacing: 12) {
            HStack {
                if page > 0 {
                    Button { selectPage(0) } label: {
                        Label("Back", systemImage: "arrow.left")
                            .font(.subheadline)
                            .frame(minHeight: 44)
                    }
                }
                Spacer()
                HStack(spacing: 4) {
                    ForEach(0 ..< 2) { index in
                        Button { selectPage(index) } label: {
                            Capsule()
                                .fill(index == page ? TrailTheme.accent : TrailTheme.line)
                                .frame(width: index == page ? 24 : 8, height: 6)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Introduction page \(index + 1) of 2")
                        .accessibilityAddTraits(index == page ? .isSelected : [])
                    }
                }
                Spacer()
                Text("\(page + 1) / 2")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(TrailTheme.secondary)
            }
            Button {
                if page == 0 {
                    selectPage(1)
                } else {
                    onComplete()
                }
            } label: {
                HStack {
                    Text(page == 0 ? "Continue" : "Let's get started")
                    Spacer()
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(TrailButtonStyle())
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .background(TrailTheme.canvas)
    }

    private func selectPage(_ index: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            page = index
        }
    }
}

#Preview {
    OnboardingView(onComplete: {})
}
