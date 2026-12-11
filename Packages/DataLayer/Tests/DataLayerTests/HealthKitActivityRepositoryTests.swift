//
//  HealthKitActivityRepositoryTests.swift
//  DataLayer
//

@testable import DataLayer
import Foundation
import Testing

private actor FakeHealthWorkoutStore: HealthWorkoutStore {
    var samples: [HealthWorkoutSample] = []
    var locations: [HealthLocationSample] = []
    private(set) var requestedLimit: Int?
    private var permissionState: HealthAuthorizationState = .requested

    func setPermissionState(_ state: HealthAuthorizationState) {
        permissionState = state
    }

    func configure(samples: [HealthWorkoutSample], locations: [HealthLocationSample]) {
        self.samples = samples
        self.locations = locations
    }

    func authorizationState() async -> HealthAuthorizationState {
        permissionState
    }

    func requestAuthorization() async throws {}

    func workouts(limit: Int) async throws -> [HealthWorkoutSample] {
        requestedLimit = limit
        return samples
    }

    func workout(id: String) async throws -> HealthWorkoutSample {
        guard let sample = samples.first(where: { $0.id == id }) else {
            throw HealthWorkoutStoreError.workoutNotFound
        }
        return sample
    }

    func routeLocations(workoutID _: String) async throws -> [HealthLocationSample] {
        locations
    }
}

private let start = Date(timeIntervalSince1970: 1_800_000_000)

private let morningRun = HealthWorkoutSample(
    id: "6F1C2E4A-0000-4000-8000-000000000001",
    sportType: "Run",
    startDate: start,
    duration: 1500,
    elapsedTime: 1620,
    distance: 4200,
    elevationAscended: 38
)

private func location(
    _ latitude: Double,
    _ longitude: Double,
    altitude: Double,
    seconds: Double
) -> HealthLocationSample {
    HealthLocationSample(
        latitude: latitude,
        longitude: longitude,
        altitude: altitude,
        timestamp: start.addingTimeInterval(seconds)
    )
}

@Test
func healthWorkoutsMapToActivitySummaries() async throws {
    let store = FakeHealthWorkoutStore()
    await store.configure(samples: [morningRun], locations: [])
    let repository = HealthKitActivityRepository(store: store)

    let activities = try await repository.fetchActivities()

    #expect(await store.requestedLimit == HealthKitActivityRepository.workoutLimit)
    #expect(activities.count == 1)
    #expect(activities[0].id == morningRun.id)
    #expect(activities[0].sportType == "Run")
    #expect(activities[0].distance == 4200)
    #expect(activities[0].elevationGain == 38)
    #expect(activities[0].movingTime == 1500)
    #expect(activities[0].elapsedTime == 1620)
    #expect(activities[0].name.hasPrefix("Run · "))
}

@Test
func routePointsAccumulateDistanceAndTime() {
    // 0.001° of latitude is ~111.2 m everywhere on Earth.
    let points = HealthKitActivityRepository.points(from: [
        location(47.000, 26.000, altitude: 300, seconds: 0),
        location(47.001, 26.000, altitude: 305, seconds: 30),
        location(47.002, 26.000, altitude: 302, seconds: 60)
    ])

    #expect(points.count == 3)
    #expect(points[0].trackPoint.distance == 0)
    #expect(abs(points[1].trackPoint.distance - 111.19) < 0.5)
    #expect(abs(points[2].trackPoint.distance - 222.39) < 1)
    #expect(points[2].time == 60)
    #expect(points[1].trackPoint.altitude == 305)
}

@Test
func fetchActivityBuildsActivityFromRoute() async throws {
    let store = FakeHealthWorkoutStore()
    await store.configure(samples: [morningRun], locations: [
        location(47.000, 26.000, altitude: 300, seconds: 0),
        location(47.001, 26.000, altitude: 305, seconds: 30)
    ])
    let repository = HealthKitActivityRepository(store: store)

    let activity = try await repository.fetchActivity(id: morningRun.id)

    #expect(activity.id == morningRun.id)
    #expect(activity.points.count == 2)
    #expect(activity.distance == 4200)
    #expect(activity.elevationGain == 38)
}

@Test
func fetchActivityWithoutRouteThrowsMissingLocationData() async {
    let store = FakeHealthWorkoutStore()
    await store.configure(samples: [morningRun], locations: [])
    let repository = HealthKitActivityRepository(store: store)

    await #expect(throws: StravaRepositoryError.missingLocationData) {
        _ = try await repository.fetchActivity(id: morningRun.id)
    }
}

@Test(arguments: [HealthAuthorizationState.notDetermined, .unavailable])
func healthLibraryDoesNotQueryWorkoutsBeforePermissionRequest(state: HealthAuthorizationState) async throws {
    let store = FakeHealthWorkoutStore()
    await store.setPermissionState(state)
    let activities = try await HealthKitActivityRepository(store: store).fetchActivities()
    #expect(activities.isEmpty)
    #expect(await store.requestedLimit == nil)
}
