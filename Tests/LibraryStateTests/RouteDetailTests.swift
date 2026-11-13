import Domain
import Foundation
@testable import LibraryState
import Testing

private struct DetailActivityStub: ActivityRepository {
    var failure: Bool
    func fetchActivities() async throws -> [ActivitySummary] {
        []
    }

    func fetchActivity(id: String) async throws -> Activity {
        if failure {
            throw URLError(.notConnectedToInternet)
        }
        return Activity(
            id: id, name: "Outdoor run", distance: 100, movingTime: 60, elapsedTime: 65,
            elevationGain: 5, averageSpeed: nil, maximumSpeed: nil,
            averageHeartRate: nil, maximumHeartRate: nil,
            points: [
                ActivityPoint(
                    trackPoint: TrackPoint(latitude: 41, longitude: 29, altitude: 10, distance: 0),
                    time: 0, speed: nil, heartRate: nil, cadence: nil, grade: nil
                ),
                ActivityPoint(
                    trackPoint: TrackPoint(latitude: 41.001, longitude: 29, altitude: 15, distance: 100),
                    time: 60, speed: nil, heartRate: nil, cadence: nil, grade: nil
                )
            ]
        )
    }
}

@MainActor
@Test(arguments: [ActivitySource.appleFitness, .strava])
func activityDetailPreservesSourceAndMapsGeometry(source: ActivitySource) async {
    let model = RouteDetailViewModel(
        activityID: "workout", activitySource: source,
        getActivity: GetActivityUseCase(repository: DetailActivityStub(failure: false))
    )
    await model.load()
    #expect(model.activitySource == source)
    #expect(model.route?.points.count == 2)
    #expect(model.statistics?.elevationGain == 5)
    #expect(model.errorMessage == nil)
    #expect(!model.isLoading)
}

@MainActor
@Test
func activityDetailShowsRecoverableOfflineError() async {
    let model = RouteDetailViewModel(
        activityID: "workout",
        getActivity: GetActivityUseCase(repository: DetailActivityStub(failure: true))
    )
    await model.load()
    #expect(model.route == nil)
    #expect(model.statistics == nil)
    #expect(model.errorMessage == "No internet connection. Check your network and try again.")
    #expect(!model.isLoading)
}
