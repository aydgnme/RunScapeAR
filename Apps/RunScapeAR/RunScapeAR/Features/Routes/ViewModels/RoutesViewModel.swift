import Domain
import Foundation
import Observation

@MainActor
@Observable
final class RoutesViewModel {
    private let getRoutes: GetRoutesUseCase
    private let getStravaActivities: GetActivitiesUseCase
    private let getHealthActivities: GetActivitiesUseCase
    private var loadID = UUID()
    private let prepareHealth: @MainActor () async -> Void

    private(set) var routes: [RouteSummary] = []
    private(set) var activities: [LibraryActivity] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var activitiesErrorMessage: String?
    private(set) var isStravaConnected: Bool

    init(
        getRoutes: GetRoutesUseCase,
        getStravaActivities: GetActivitiesUseCase,
        getHealthActivities: GetActivitiesUseCase,
        isStravaConnected: Bool,
        prepareHealth: @escaping @MainActor () async -> Void = {}
    ) {
        self.getRoutes = getRoutes
        self.getStravaActivities = getStravaActivities
        self.getHealthActivities = getHealthActivities
        self.isStravaConnected = isStravaConnected
        self.prepareHealth = prepareHealth
    }

    /// Updates the Strava connection; the caller reloads afterwards.
    func setStravaConnected(_ connected: Bool) {
        guard connected != isStravaConnected else { return }
        // Let the new connection state load immediately; older work may still finish.
        loadID = UUID()
        isLoading = false
        errorMessage = nil
        activitiesErrorMessage = nil
        isStravaConnected = connected
        if !connected {
            routes = []
            activities.removeAll { $0.source == .strava }
        }
    }

    func load() async {
        guard !isLoading else {
            return
        }

        let requestID = UUID()
        loadID = requestID
        isLoading = true
        errorMessage = nil
        activitiesErrorMessage = nil

        defer {
            if loadID == requestID {
                isLoading = false
            }
        }

        await prepareHealth()
        guard loadID == requestID, !Task.isCancelled else { return }

        let getRoutes = getRoutes
        let getStravaActivities = getStravaActivities
        let getHealthActivities = getHealthActivities
        let includeStrava = isStravaConnected

        async let healthResult = Self.capture { try await getHealthActivities.execute() }
        async let stravaResult = Self.capture { () async throws -> [ActivitySummary] in
            guard includeStrava else { return [] }
            return try await getStravaActivities.execute()
        }
        async let routesResult = Self.capture { () async throws -> [RouteSummary] in
            guard includeStrava else { return [] }
            return try await getRoutes.execute()
        }

        // Await all sources before committing so a connection change cannot leave
        // activities from one request mixed with routes from another.
        let (health, strava, loadedRoutes) = await (healthResult, stravaResult, routesResult)
        guard loadID == requestID, !Task.isCancelled else { return }

        applyResults(health: health, strava: strava, loadedRoutes: loadedRoutes)
    }

    private func applyResults(
        health: Result<[ActivitySummary], Error>,
        strava: Result<[ActivitySummary], Error>,
        loadedRoutes: Result<[RouteSummary], Error>
    ) {
        var messages: [String] = []
        var merged: [LibraryActivity] = []
        switch health {
        case let .success(loaded):
            merged += loaded.map { LibraryActivity(summary: $0, source: .appleFitness) }
        case let .failure(error):
            messages.append("Apple Fitness: \(StravaDisplayError(error).userMessage)")
        }
        switch strava {
        case let .success(loaded):
            merged += loaded.map { LibraryActivity(summary: $0, source: .strava) }
        case let .failure(error):
            messages.append("Strava: \(StravaDisplayError(error).userMessage)")
        }
        activities = merged
        activitiesErrorMessage = messages.isEmpty ? nil : messages.joined(separator: "\n")

        switch loadedRoutes {
        case let .success(loaded):
            routes = loaded
        case let .failure(error):
            errorMessage = StravaDisplayError(error).userMessage
        }
    }

    func retry() async {
        routes = []
        activities = []
        errorMessage = nil
        activitiesErrorMessage = nil
        await load()
    }

    private nonisolated static func capture<Value: Sendable>(
        _ operation: @Sendable () async throws -> Value
    ) async -> Result<Value, Error> {
        do {
            return try await .success(operation())
        } catch {
            return .failure(error)
        }
    }
}
