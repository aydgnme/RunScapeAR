import Domain
import Observation

@MainActor
@Observable
final class RouteDetailViewModel {
    enum Source {
        case route
        case activity
    }

    let source: Source
    let activitySource: ActivitySource?
    private let loadRoute: @Sendable () async throws -> Route
    private let elevationAnalyzer = ElevationAnalyzer()

    private(set) var route: Route?
    private(set) var statistics: RouteStatistics?
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    init(
        routeID: String,
        getRoute: GetRouteUseCase
    ) {
        source = .route
        activitySource = nil
        loadRoute = { try await getRoute.execute(id: routeID) }
    }

    init(
        activityID: String,
        activitySource: ActivitySource = .strava,
        getActivity: GetActivityUseCase
    ) {
        source = .activity
        self.activitySource = activitySource
        loadRoute = {
            let activity = try await getActivity.execute(id: activityID)
            return Route(
                id: activity.id,
                name: activity.name,
                distance: activity.distance,
                elevationGain: activity.elevationGain,
                points: activity.points.map(\.trackPoint)
            )
        }
    }

    func load() async {
        guard
            route == nil,
            !isLoading
        else {
            return
        }

        isLoading = true
        errorMessage = nil

        defer {
            isLoading = false
        }

        do {
            let loaded = try await loadRoute()

            route = loaded
            statistics = elevationAnalyzer.analyze(
                points: loaded.points
            )
        } catch {
            errorMessage = userMessage(for: error)
        }
    }

    func retry() async {
        route = nil
        statistics = nil
        errorMessage = nil
        await load()
    }

    private func userMessage(
        for error: Error
    ) -> String {
        StravaDisplayError(error).userMessage
    }
}
