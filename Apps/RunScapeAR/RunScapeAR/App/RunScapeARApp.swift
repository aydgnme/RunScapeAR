import DataLayer
import Domain
import SwiftUI

@main
struct RunScapeARApp: App {
    @State private var authViewModel: AuthViewModel
    @State private var showsStravaConnection = false
    @AppStorage("hasCompletedSourceSetup") private var hasCompletedSourceSetup = false
    @State private var healthAccess: HealthAccessViewModel
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    private let tokenStore: any TokenStore
    private let oauthClient: StravaOAuthClient
    private let oauthConfig: StravaOAuthConfig
    private let httpClient: any HTTPClient
    private let stravaClient: StravaClient
    private let healthStore: any HealthWorkoutStore

    init() {
        #if DEBUG
            // Explicit test reset; unlike launch defaults, these values remain writable during the flow.
            if ProcessInfo.processInfo.arguments.contains("--reset-onboarding") {
                UserDefaults.standard.removeObject(forKey: "hasCompletedOnboarding")
                UserDefaults.standard.removeObject(forKey: "hasCompletedSourceSetup")
            }
        #endif
        let httpClient = URLSessionHTTPClient()
        self.httpClient = httpClient

        let brokerURLString = Self.configurationValue("OAUTH_BROKER_URL")
            ?? "http://localhost:3000"

        let config = StravaOAuthConfig(
            clientID: Self.configurationValue("STRAVA_CLIENT_ID") ?? "",
            brokerURL: URL(string: brokerURLString) ?? URL(string: "http://localhost:3000")!
        )

        oauthConfig = config

        let tokenStore = KeychainTokenStore()
        self.tokenStore = tokenStore

        let oauthClient = StravaOAuthClient(
            httpClient: httpClient,
            config: config
        )

        self.oauthClient = oauthClient

        let session = OAuthAccessTokenProvider(
            tokenStore: tokenStore,
            oauthClient: oauthClient
        )

        stravaClient = StravaClient(
            httpClient: httpClient,
            tokenProvider: session
        )

        let authVM = AuthViewModel(
            config: config,
            oauthClient: oauthClient,
            tokenStore: tokenStore,
            session: session
        )

        _authViewModel = State(initialValue: authVM)

        let healthStore = HealthKitWorkoutStore()
        self.healthStore = healthStore
        _healthAccess = State(initialValue: HealthAccessViewModel(store: healthStore))
    }

    /// Reads values baked into Info.plist from the target's build settings.
    private static func configurationValue(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else { return nil }
        return trimmed
    }

    var body: some Scene {
        WindowGroup {
            rootContent
                .tint(TrailTheme.ink)
                .sheet(isPresented: $showsStravaConnection) {
                    StravaConnectionSheet(viewModel: authViewModel)
                }
        }
    }

    @ViewBuilder
    private var rootContent: some View {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--course-scene-preview") {
                CourseScenePreview()
            } else if let preview = DesignPreviewScreen.requested {
                preview
            } else {
                authenticatedContent
            }
        #else
            authenticatedContent
        #endif
    }

    @ViewBuilder
    private var authenticatedContent: some View {
        if !hasCompletedOnboarding {
            OnboardingView { hasCompletedOnboarding = true }
        } else if !hasCompletedSourceSetup {
            SourceSetupView(
                auth: authViewModel,
                health: healthAccess,
                onConnectStrava: { showsStravaConnection = true },
                onContinue: { hasCompletedSourceSetup = true }
            )
        } else {
            RoutesView(
                viewModel: makeRoutesViewModel(),
                isStravaConnected: authViewModel.isAuthenticated,
                makeRouteDetailViewModel: makeRouteDetailViewModel,
                makeActivityDetailViewModel: makeActivityDetailViewModel,
                onConnectStrava: { showsStravaConnection = true },
                settings: { SettingsView(auth: authViewModel, health: healthAccess) }
            )
        }
    }

    @MainActor
    private func makeRoutesViewModel() -> RoutesViewModel {
        let repository = StravaRouteRepository(
            client: stravaClient
        )

        let activityRepository = StravaActivityRepository(
            client: stravaClient
        )

        let healthAccess = healthAccess

        return RoutesViewModel(
            getRoutes: GetRoutesUseCase(
                repository: repository
            ),
            getStravaActivities: GetActivitiesUseCase(
                repository: activityRepository
            ),
            getHealthActivities: GetActivitiesUseCase(
                repository: HealthKitActivityRepository(store: healthStore)
            ),
            isStravaConnected: authViewModel.isAuthenticated,
            prepareHealth: { await healthAccess.refresh() }
        )
    }

    @MainActor
    private func makeRouteDetailViewModel(
        routeID: String
    ) -> RouteDetailViewModel {
        let repository = StravaRouteRepository(
            client: stravaClient
        )

        return RouteDetailViewModel(
            routeID: routeID,
            getRoute: GetRouteUseCase(
                repository: repository
            )
        )
    }

    @MainActor
    private func makeActivityDetailViewModel(
        activity: LibraryActivity
    ) -> RouteDetailViewModel {
        let repository: any ActivityRepository = switch activity.source {
        case .appleFitness:
            HealthKitActivityRepository(store: healthStore)
        case .strava:
            StravaActivityRepository(client: stravaClient)
        }

        return RouteDetailViewModel(
            activityID: activity.summary.id,
            activitySource: activity.source,
            getActivity: GetActivityUseCase(
                repository: repository
            )
        )
    }
}
