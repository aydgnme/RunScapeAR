import Foundation

/// A workout from Apple Health that has a GPS route.
public struct HealthCourseItem: Sendable, Equatable, Identifiable {
    public let id: String
    public let sport: String
    public let date: Date
    public let distance: Double?
    public let elevationGain: Double?
    public let duration: TimeInterval
}

/// One finished run, for the learned pace.
public struct HealthRunSummary: Sendable, Equatable {
    public let distance: Double
    public let ascent: Double
    public let duration: TimeInterval
}

/// Apple Health (Apple Watch, iPhone, and apps that save workouts there: Garmin Connect, Suunto,
/// WorkOutDoors…) as a course source. Read-only, on the phone; nothing is uploaded.
public final class HealthCourseSource: Sendable {
    static let footSports: Set<String> = ["Run", "Walk", "Hike"]

    private let store: any HealthWorkoutStore

    public init(store: any HealthWorkoutStore) {
        self.store = store
    }

    public func authorizationState() async -> HealthAuthorizationState {
        await store.authorizationState()
    }

    public func requestAccess() async throws {
        try await store.requestAuthorization()
    }

    /// Outdoor runs, walks and hikes, newest first.
    public func workouts(limit: Int = 100) async throws -> [HealthCourseItem] {
        try await store.workouts(limit: limit)
            .filter { Self.footSports.contains($0.sportType) }
            .map {
                HealthCourseItem(
                    id: $0.id,
                    sport: $0.sportType,
                    date: $0.startDate,
                    distance: $0.distance,
                    elevationGain: $0.elevationAscended,
                    duration: $0.duration
                )
            }
    }

    /// The workout's GPS route as GPX; nil when the workout has no route.
    public func gpx(for item: HealthCourseItem, name: String) async throws -> Data? {
        let locations = try await store.routeLocations(workoutID: item.id)
        return GPXWriter.gpx(name: name, points: locations.map {
            GPXWriter.Point(latitude: $0.latitude, longitude: $0.longitude, elevation: $0.altitude)
        })
    }

    /// Recent runs with distance, for the "learned" pace.
    public func recentRuns(limit: Int = 30) async throws -> [HealthRunSummary] {
        try await store.workouts(limit: limit * 2)
            .filter { $0.sportType == "Run" }
            .compactMap { sample in
                sample.distance.map {
                    HealthRunSummary(distance: $0, ascent: sample.elevationAscended ?? 0, duration: sample.duration)
                }
            }
            .prefix(limit)
            .map(\.self)
    }
}
