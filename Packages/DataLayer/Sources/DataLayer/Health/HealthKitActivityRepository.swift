//
//  HealthKitActivityRepository.swift
//  DataLayer
//

import Domain
import Foundation

public final class HealthKitActivityRepository: ActivityRepository, Sendable {
    /// Matches the Strava cap so both sources show a similar history depth.
    static let workoutLimit = 90

    private let store: any HealthWorkoutStore

    public init(store: any HealthWorkoutStore) {
        self.store = store
    }

    public func fetchActivities() async throws -> [ActivitySummary] {
        guard await store.authorizationState() == .requested else { return [] }
        return try await store.workouts(limit: Self.workoutLimit).map(Self.summary(from:))
    }

    public func fetchActivity(id: String) async throws -> Activity {
        async let workoutRequest = store.workout(id: id)
        async let locationsRequest = store.routeLocations(workoutID: id)
        let (workout, locations) = try await (workoutRequest, locationsRequest)

        guard locations.count >= 2 else {
            throw StravaRepositoryError.missingLocationData
        }

        let points = Self.points(from: locations)
        let summary = Self.summary(from: workout)
        return Activity(
            id: summary.id,
            name: summary.name,
            distance: workout.distance ?? points.last?.trackPoint.distance ?? 0,
            movingTime: summary.movingTime,
            elapsedTime: summary.elapsedTime,
            elevationGain: workout.elevationAscended ?? Self.elevationGain(of: points),
            averageSpeed: nil,
            maximumSpeed: nil,
            averageHeartRate: nil,
            maximumHeartRate: nil,
            points: points
        )
    }

    static func summary(from workout: HealthWorkoutSample) -> ActivitySummary {
        ActivitySummary(
            id: workout.id,
            name: "\(workout.sportType) · \(workout.startDate.formatted(date: .abbreviated, time: .shortened))",
            distance: workout.distance ?? 0,
            movingTime: workout.duration,
            elapsedTime: workout.elapsedTime,
            elevationGain: workout.elevationAscended ?? 0,
            sportType: workout.sportType
        )
    }

    /// Converts GPS fixes into track points with cumulative distance along the route.
    static func points(from locations: [HealthLocationSample]) -> [ActivityPoint] {
        guard let start = locations.first?.timestamp else {
            return []
        }
        var distance = 0.0
        var previous: HealthLocationSample?
        return locations.map { location in
            if let previous {
                distance += haversineDistance(from: previous, to: location)
            }
            previous = location
            return ActivityPoint(
                trackPoint: TrackPoint(
                    latitude: location.latitude,
                    longitude: location.longitude,
                    altitude: location.altitude,
                    distance: distance
                ),
                time: location.timestamp.timeIntervalSince(start),
                speed: nil,
                heartRate: nil,
                cadence: nil,
                grade: nil
            )
        }
    }

    static func haversineDistance(
        from start: HealthLocationSample,
        to end: HealthLocationSample
    ) -> Double {
        let earthRadius = 6_371_000.0
        let lat1 = start.latitude * .pi / 180
        let lat2 = end.latitude * .pi / 180
        let deltaLat = lat2 - lat1
        let deltaLon = (end.longitude - start.longitude) * .pi / 180
        let chord = sin(deltaLat / 2) * sin(deltaLat / 2)
            + cos(lat1) * cos(lat2) * sin(deltaLon / 2) * sin(deltaLon / 2)
        return 2 * earthRadius * atan2(sqrt(chord), sqrt(1 - chord))
    }

    private static func elevationGain(of points: [ActivityPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { gain, pair in
            gain + max(0, pair.1.trackPoint.altitude - pair.0.trackPoint.altitude)
        }
    }
}
