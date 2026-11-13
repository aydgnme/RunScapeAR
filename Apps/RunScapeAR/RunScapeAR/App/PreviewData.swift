import DataLayer
import Domain
import Foundation

enum PreviewData {
    static let trackPoints: [TrackPoint] = [
        TrackPoint(latitude: 41.015, longitude: 28.979, altitude: 50, distance: 0),
        TrackPoint(latitude: 41.016, longitude: 28.980, altitude: 55, distance: 130),
        TrackPoint(latitude: 41.017, longitude: 28.982, altitude: 70, distance: 320),
        TrackPoint(latitude: 41.018, longitude: 28.983, altitude: 85, distance: 480),
        TrackPoint(latitude: 41.019, longitude: 28.985, altitude: 65, distance: 700),
        TrackPoint(latitude: 41.020, longitude: 28.986, altitude: 50, distance: 900),
        TrackPoint(latitude: 41.021, longitude: 28.988, altitude: 60, distance: 1150),
        TrackPoint(latitude: 41.022, longitude: 28.990, altitude: 80, distance: 1400),
        TrackPoint(latitude: 41.023, longitude: 28.991, altitude: 95, distance: 1600),
        TrackPoint(latitude: 41.024, longitude: 28.993, altitude: 75, distance: 1850),
        TrackPoint(latitude: 41.025, longitude: 28.994, altitude: 55, distance: 2100)
    ]

    static let route = Route(
        id: "1",
        name: "Bosphorus Morning Run",
        distance: 2100,
        elevationGain: 120,
        points: trackPoints
    )

    static let routeSummaries: [RouteSummary] = [
        RouteSummary(
            id: "1",
            name: "Bosphorus Morning Run",
            distance: route.distance,
            elevationGain: route.elevationGain
        ),
        RouteSummary(
            id: "2",
            name: "Belgrad Forest Loop",
            distance: 8500,
            elevationGain: 180
        ),
        RouteSummary(
            id: "3",
            name: "Kadiköy Coastal Path",
            distance: 5400,
            elevationGain: 35
        )
    ]

    static let activity = Activity(
        id: "101",
        name: "Golden Horn Tempo",
        distance: route.distance,
        movingTime: 690,
        elapsedTime: 720,
        elevationGain: route.elevationGain,
        averageSpeed: 3.0,
        maximumSpeed: 4.4,
        averageHeartRate: 152,
        maximumHeartRate: 171,
        points: trackPoints.map {
            ActivityPoint(trackPoint: $0, time: nil, speed: nil, heartRate: nil, cadence: nil, grade: nil)
        }
    )

    static let activitySummaries: [ActivitySummary] = [
        ActivitySummary(
            id: "101",
            name: "Golden Horn Tempo",
            distance: activity.distance,
            movingTime: activity.movingTime,
            elapsedTime: activity.elapsedTime,
            elevationGain: activity.elevationGain,
            sportType: "Run"
        ),
        ActivitySummary(
            id: "102",
            name: "Polonezköy Trail Run",
            distance: 12400,
            movingTime: 4980,
            elapsedTime: 5400,
            elevationGain: 310,
            sportType: "TrailRun"
        ),
        ActivitySummary(
            id: "103",
            name: "Sunday Coast Ride",
            distance: 42000,
            movingTime: 5400,
            elapsedTime: 6100,
            elevationGain: 220,
            sportType: "Ride"
        )
    ]
}

private struct PreviewActivityRepository: ActivityRepository {
    func fetchActivities() async throws -> [ActivitySummary] {
        await PreviewData.activitySummaries
    }

    func fetchActivity(id _: String) async throws -> Activity {
        await PreviewData.activity
    }
}

private struct PreviewRouteRepository: RouteRepository {
    func fetchRoutes() async throws -> [RouteSummary] {
        await PreviewData.routeSummaries
    }

    func fetchRoute(id _: String) async throws -> Route {
        await PreviewData.route
    }
}

@MainActor
enum PreviewFactory {
    static func routesViewModel() -> RoutesViewModel {
        RoutesViewModel(
            getRoutes: GetRoutesUseCase(
                repository: PreviewRouteRepository()
            ),
            getStravaActivities: GetActivitiesUseCase(
                repository: PreviewActivityRepository()
            ),
            getHealthActivities: GetActivitiesUseCase(
                repository: PreviewActivityRepository()
            ),
            isStravaConnected: true
        )
    }

    static func routeDetailViewModel() -> RouteDetailViewModel {
        RouteDetailViewModel(
            routeID: "1",
            getRoute: GetRouteUseCase(
                repository: PreviewRouteRepository()
            )
        )
    }

    static func activityDetailViewModel() -> RouteDetailViewModel {
        RouteDetailViewModel(
            activityID: "101",
            getActivity: GetActivityUseCase(
                repository: PreviewActivityRepository()
            )
        )
    }

    static func healthAccessViewModel() -> HealthAccessViewModel {
        HealthAccessViewModel(store: PreviewHealthStore())
    }

    static func authViewModel() -> AuthViewModel {
        let httpClient = URLSessionHTTPClient()
        let config = StravaOAuthConfig(
            clientID: "preview",
            brokerURL: URL(string: "http://localhost:3000")!
        )
        let oauthClient = StravaOAuthClient(
            httpClient: httpClient,
            config: config
        )

        return AuthViewModel(
            config: config,
            oauthClient: oauthClient,
            tokenStore: PreviewTokenStore(),
            session: OAuthAccessTokenProvider(
                tokenStore: PreviewTokenStore(),
                oauthClient: oauthClient
            )
        )
    }
}

private struct PreviewTokenStore: TokenStore {
    func save(_: StravaToken) throws {}
    func load() throws -> StravaToken? {
        nil
    }

    func delete() throws {}
}

/// Behaves like a device without Apple Health, so previews never touch HealthKit.
private struct PreviewHealthStore: HealthWorkoutStore {
    func authorizationState() async -> HealthAuthorizationState {
        .unavailable
    }

    func requestAuthorization() async throws {
        throw HealthWorkoutStoreError.unavailable
    }

    func workouts(limit _: Int) async throws -> [HealthWorkoutSample] {
        []
    }

    func workout(id _: String) async throws -> HealthWorkoutSample {
        throw HealthWorkoutStoreError.workoutNotFound
    }

    func routeLocations(workoutID _: String) async throws -> [HealthLocationSample] {
        []
    }
}
