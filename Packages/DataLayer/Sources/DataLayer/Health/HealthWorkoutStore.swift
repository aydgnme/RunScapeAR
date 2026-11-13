//
//  HealthWorkoutStore.swift
//  DataLayer
//

import Foundation

/// A workout as read from Apple Health, free of HealthKit types so it can be faked in tests.
public struct HealthWorkoutSample: Equatable, Sendable {
    public let id: String
    public let sportType: String
    public let startDate: Date
    public let duration: TimeInterval
    public let elapsedTime: TimeInterval
    public let distance: Double?
    public let elevationAscended: Double?

    public init(
        id: String,
        sportType: String,
        startDate: Date,
        duration: TimeInterval,
        elapsedTime: TimeInterval,
        distance: Double?,
        elevationAscended: Double?
    ) {
        self.id = id
        self.sportType = sportType
        self.startDate = startDate
        self.duration = duration
        self.elapsedTime = elapsedTime
        self.distance = distance
        self.elevationAscended = elevationAscended
    }
}

/// One GPS fix from a workout route.
public struct HealthLocationSample: Equatable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public let altitude: Double
    public let timestamp: Date

    public init(
        latitude: Double,
        longitude: Double,
        altitude: Double,
        timestamp: Date
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.timestamp = timestamp
    }
}

public enum HealthAuthorizationState: Equatable, Sendable {
    /// Health data isn't available on this device (iPad, Mac, previews).
    case unavailable
    /// The user hasn't been asked yet.
    case notDetermined
    /// The permission sheet has been shown. HealthKit never reveals whether read access was granted.
    case requested
}

public protocol HealthWorkoutStore: Sendable {
    func authorizationState() async -> HealthAuthorizationState
    func requestAuthorization() async throws
    func workouts(limit: Int) async throws -> [HealthWorkoutSample]
    func workout(id: String) async throws -> HealthWorkoutSample
    func routeLocations(workoutID: String) async throws -> [HealthLocationSample]
}

public enum HealthWorkoutStoreError: Error, Equatable, Sendable {
    case unavailable
    case workoutNotFound
}
