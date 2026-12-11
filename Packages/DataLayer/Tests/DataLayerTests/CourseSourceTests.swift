@testable import DataLayer
import Foundation
import Testing

private struct FakeStrava: StravaCourseAPI {
    var activityList: [StravaActivitySummaryDTO] = []
    var streamsJSON = "{}"

    func authenticatedAthlete() async throws -> StravaAthleteDTO {
        StravaAthleteDTO(id: 7, username: nil, firstName: nil, lastName: nil)
    }

    func routes(athleteID: Int64, page: Int, perPage: Int) async throws -> [StravaRouteDTO] {
        page == 1 ? [StravaRouteDTO(id: 1, name: "Ridge loop", distance: 21000, elevationGain: 1200)] : []
    }

    func activities(page: Int, perPage: Int) async throws -> [StravaActivitySummaryDTO] {
        activityList
    }

    func routeGPX(id: Int64) async throws -> Data {
        Data("<gpx/>".utf8)
    }

    func activityTrack(id: Int64) async throws -> [StravaStreamDTO] {
        try Array(JSONDecoder().decode([String: StravaStreamDTO].self, from: Data(streamsJSON.utf8)).values)
    }
}

private func activity(_ id: Int64, sport: String, distance: Double = 10000) -> StravaActivitySummaryDTO {
    StravaActivitySummaryDTO(
        id: id,
        name: "A\(id)",
        distance: distance,
        movingTime: 3600,
        elapsedTime: 3700,
        totalElevationGain: 300,
        sportType: sport
    )
}

struct StravaCourseSourceTests {
    @Test func routesComeBackAsCourseItems() async throws {
        let items = try await StravaCourseSource(api: FakeStrava()).routes()
        #expect(items == [StravaCourseItem(
            kind: .route,
            stravaID: 1,
            name: "Ridge loop",
            distance: 21000,
            elevationGain: 1200,
            sport: nil
        )])
        #expect(items[0].id == "route-1")
    }

    @Test func onlyFootActivitiesWithDistanceAreListed() async throws {
        var api = FakeStrava()
        api.activityList = [
            activity(1, sport: "TrailRun"), activity(2, sport: "Ride"), activity(3, sport: "Hike"),
            activity(4, sport: "Run", distance: 0)
        ]
        let items = try await StravaCourseSource(api: api).activities()
        #expect(items.map(\.stravaID) == [1, 3])
    }

    @Test func activityGPXIsBuiltFromTheStreams() async throws {
        var api = FakeStrava()
        api.streamsJSON = """
        {"latlng": {"type": "latlng", "data": [[46.0, 10.0], [46.001, 10.001], [46.002, 10.002]]},
         "altitude": {"type": "altitude", "data": [1000, 1010, 1025]}}
        """
        let item = StravaCourseItem(
            kind: .activity,
            stravaID: 9,
            name: "Up & over <ridge>",
            distance: 300,
            elevationGain: 25,
            sport: "TrailRun"
        )
        let data = try await StravaCourseSource(api: api).gpx(for: item)
        let xml = try #require(String(bytes: data, encoding: .utf8))
        #expect(xml.contains("<name>Up &amp; over &lt;ridge&gt;</name>"))
        #expect(xml.components(separatedBy: "<trkpt").count - 1 == 3)
        #expect(xml.contains("<ele>1025.0</ele>"))
    }

    @Test func aTrackWithoutPositionsCannotBecomeACourse() async {
        let item = StravaCourseItem(
            kind: .activity,
            stravaID: 9,
            name: "Treadmill",
            distance: 5000,
            elevationGain: 0,
            sport: "Run"
        )
        await #expect(throws: StravaError.self) { try await StravaCourseSource(api: FakeStrava()).gpx(for: item) }
    }

    @Test func gpxExportAsksForXML() {
        #expect(StravaEndpoint.routeGPX(id: 3).path == "/routes/3/export_gpx")
        #expect(StravaEndpoint.routeGPX(id: 3).accept.hasPrefix("application/gpx+xml"))
        #expect(StravaEndpoint.authenticatedAthlete.accept == "application/json")
    }
}

private struct FakeHealth: HealthWorkoutStore {
    func authorizationState() async -> HealthAuthorizationState {
        .requested
    }

    func requestAuthorization() async throws {}

    func workouts(limit: Int) async throws -> [HealthWorkoutSample] {
        [
            sample("a", "Run", distance: 10000, ascent: 200, duration: 3600),
            sample("b", "Ride", distance: 40000, ascent: 500, duration: 5400),
            sample("c", "Hike", distance: 12000, ascent: 900, duration: 14400),
            sample("d", "Run", distance: nil, ascent: nil, duration: 1800)
        ]
    }

    func workout(id: String) async throws -> HealthWorkoutSample {
        sample(id, "Run", distance: 1, ascent: 0, duration: 1)
    }

    func routeLocations(workoutID: String) async throws -> [HealthLocationSample] {
        workoutID == "a" ? [
            HealthLocationSample(latitude: 46, longitude: 10, altitude: 1000, timestamp: .now),
            HealthLocationSample(latitude: 46.001, longitude: 10, altitude: 1004, timestamp: .now)
        ] : []
    }

    private func sample(_ id: String, _ sport: String, distance: Double?, ascent: Double?, duration: Double)
        -> HealthWorkoutSample
    {
        HealthWorkoutSample(
            id: id,
            sportType: sport,
            startDate: .now,
            duration: duration,
            elapsedTime: duration,
            distance: distance,
            elevationAscended: ascent
        )
    }
}

struct HealthCourseSourceTests {
    @Test func listsFootWorkoutsOnly() async throws {
        let items = try await HealthCourseSource(store: FakeHealth()).workouts()
        #expect(items.map(\.id) == ["a", "c", "d"])
    }

    @Test func routeBecomesGPXAndNoRouteGivesNil() async throws {
        let source = HealthCourseSource(store: FakeHealth())
        let items = try await source.workouts()
        let gpx = try await source.gpx(for: items[0], name: "Morning run")
        let xml = try #require(gpx.flatMap { String(bytes: $0, encoding: .utf8) })
        #expect(xml.contains("<ele>1004.0</ele>"))
        #expect(try await source.gpx(for: items[1], name: "Hike") == nil)
    }

    @Test func recentRunsKeepRunsWithDistance() async throws {
        let runs = try await HealthCourseSource(store: FakeHealth()).recentRuns()
        #expect(runs == [HealthRunSummary(distance: 10000, ascent: 200, duration: 3600)])
    }
}
