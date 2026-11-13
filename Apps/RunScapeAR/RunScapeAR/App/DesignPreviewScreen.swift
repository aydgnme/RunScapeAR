#if DEBUG
    import Domain
    import SwiftUI

    /// Explicit debug launch destinations for visual QA; never used in release builds.
    enum DesignPreviewScreen: String, View {
        case terrain = "--preview-terrain"
        case library = "--preview-library"
        case detail = "--preview-detail"
        case activityDetail = "--preview-activity-detail"
        case login = "--preview-login"
        case settings = "--preview-settings"
        case onboarding = "--preview-onboarding"
        case sources = "--preview-sources"

        static var requested: Self? {
            ProcessInfo.processInfo.arguments.compactMap(Self.init(rawValue:)).first
        }

        var body: some View {
            switch self {
            case .terrain:
                TerrainPreviewView(points: [
                    TrackPoint(latitude: 45.85, longitude: 6.86, altitude: 2000, distance: 0),
                    TrackPoint(latitude: 45.86, longitude: 6.88, altitude: 2500, distance: 1800),
                    TrackPoint(latitude: 45.88, longitude: 6.91, altitude: 3000, distance: 5000)
                ], resetRequestID: 0)
            case .library:
                RoutesView(
                    viewModel: PreviewFactory.routesViewModel(),
                    isStravaConnected: true,
                    makeRouteDetailViewModel: { _ in PreviewFactory.routeDetailViewModel() },
                    makeActivityDetailViewModel: { _ in PreviewFactory.activityDetailViewModel() },
                    onConnectStrava: {},
                    settings: { SettingsView(
                        auth: PreviewFactory.authViewModel(),
                        health: PreviewFactory.healthAccessViewModel()
                    ) }
                )
            case .detail:
                NavigationStack {
                    RouteDetailView(viewModel: PreviewFactory.routeDetailViewModel())
                }
            case .activityDetail:
                NavigationStack {
                    RouteDetailView(viewModel: PreviewFactory.activityDetailViewModel())
                }
            case .settings:
                SettingsView(auth: PreviewFactory.authViewModel(), health: PreviewFactory.healthAccessViewModel())
            case .login:
                LoginView(viewModel: PreviewFactory.authViewModel())
            case .onboarding:
                OnboardingPreviewFlow()
            case .sources:
                SourceSetupView(
                    auth: PreviewFactory.authViewModel(), health: PreviewFactory.healthAccessViewModel(),
                    onConnectStrava: {}, onContinue: {}
                )
            }
        }
    }

    private struct OnboardingPreviewFlow: View {
        @State private var completed = false

        var body: some View {
            if completed {
                SourceSetupView(
                    auth: PreviewFactory.authViewModel(), health: PreviewFactory.healthAccessViewModel(),
                    onConnectStrava: {}, onContinue: {}
                )
            } else {
                OnboardingView { completed = true }
            }
        }
    }
#endif
