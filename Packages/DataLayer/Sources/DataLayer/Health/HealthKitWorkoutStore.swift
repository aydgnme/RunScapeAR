//
//  HealthKitWorkoutStore.swift
//  DataLayer
//

#if os(iOS)
    import CoreLocation
    import Foundation
    import HealthKit

    /// Read-only access to Apple Fitness workouts and their GPS routes.
    public final class HealthKitWorkoutStore: HealthWorkoutStore, @unchecked Sendable {
        private let healthStore = HKHealthStore()

        private var readTypes: Set<HKObjectType> {
            [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
        }

        public init() {}

        public func authorizationState() async -> HealthAuthorizationState {
            guard HKHealthStore.isHealthDataAvailable() else {
                return .unavailable
            }
            let status = try? await healthStore.statusForAuthorizationRequest(toShare: [], read: readTypes)
            return status == .unnecessary ? .requested : .notDetermined
        }

        public func requestAuthorization() async throws {
            guard HKHealthStore.isHealthDataAvailable() else {
                throw HealthWorkoutStoreError.unavailable
            }
            try await healthStore.requestAuthorization(toShare: [], read: readTypes)
        }

        public func workouts(limit: Int) async throws -> [HealthWorkoutSample] {
            guard HKHealthStore.isHealthDataAvailable() else {
                return []
            }
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.workout()],
                sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
                limit: limit
            )
            return try await descriptor.result(for: healthStore)
                .filter { ($0.metadata?[HKMetadataKeyIndoorWorkout] as? Bool) != true }
                .map(Self.sample(from:))
        }

        public func workout(id: String) async throws -> HealthWorkoutSample {
            try await Self.sample(from: hkWorkout(id: id))
        }

        public func routeLocations(workoutID: String) async throws -> [HealthLocationSample] {
            let workout = try await hkWorkout(id: workoutID)
            let routeDescriptor = HKSampleQueryDescriptor(
                predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))],
                sortDescriptors: [SortDescriptor(\.startDate)]
            )
            var locations: [HealthLocationSample] = []
            for route in try await routeDescriptor.result(for: healthStore) {
                for try await location in HKWorkoutRouteQueryDescriptor(route).results(for: healthStore) {
                    locations.append(
                        HealthLocationSample(
                            latitude: location.coordinate.latitude,
                            longitude: location.coordinate.longitude,
                            altitude: location.altitude,
                            timestamp: location.timestamp
                        )
                    )
                }
            }
            return locations
        }

        private func hkWorkout(id: String) async throws -> HKWorkout {
            guard let uuid = UUID(uuidString: id) else {
                throw HealthWorkoutStoreError.workoutNotFound
            }
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.workout(HKQuery.predicateForObject(with: uuid))],
                sortDescriptors: [],
                limit: 1
            )
            guard let workout = try await descriptor.result(for: healthStore).first else {
                throw HealthWorkoutStoreError.workoutNotFound
            }
            return workout
        }

        private static func sample(from workout: HKWorkout) -> HealthWorkoutSample {
            let elevation = (workout.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?
                .doubleValue(for: .meter())
            return HealthWorkoutSample(
                id: workout.uuid.uuidString,
                sportType: sportType(for: workout.workoutActivityType),
                startDate: workout.startDate,
                duration: workout.duration,
                elapsedTime: workout.endDate.timeIntervalSince(workout.startDate),
                distance: distance(of: workout),
                elevationAscended: elevation
            )
        }

        private static func distance(of workout: HKWorkout) -> Double? {
            let types: [HKQuantityTypeIdentifier] = [
                .distanceWalkingRunning, .distanceCycling, .distanceSwimming, .distanceDownhillSnowSports
            ]
            for identifier in types {
                if let sum = workout.statistics(for: HKQuantityType(identifier))?.sumQuantity() {
                    return sum.doubleValue(for: .meter())
                }
            }
            return nil
        }

        private static func sportType(for type: HKWorkoutActivityType) -> String {
            switch type {
            case .running: "Run"
            case .cycling: "Ride"
            case .walking: "Walk"
            case .hiking: "Hike"
            case .swimming: "Swim"
            case .crossCountrySkiing, .downhillSkiing, .snowboarding: "Snow"
            case .paddleSports, .rowing: "Paddle"
            default: "Workout"
            }
        }
    }
#endif
