import Domain
import Foundation
@testable import LibraryState
import Testing

private actor ResponseGate<Value: Sendable> {
    private var continuation: CheckedContinuation<Value, Error>?
    private var observer: CheckedContinuation<Void, Never>?

    func value() async throws -> Value {
        try await withCheckedThrowingContinuation {
            continuation = $0
            observer?.resume()
            observer = nil
        }
    }

    func waitUntilStarted() async {
        if continuation != nil {
            return
        }
        await withCheckedContinuation { observer = $0 }
    }

    func finish(_ value: Value) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}

private actor RouteStub: RouteRepository {
    let response: ResponseGate<[RouteSummary]>
    init(_ response: ResponseGate<[RouteSummary]>) {
        self.response = response
    }

    func fetchRoutes() async throws -> [RouteSummary] {
        try await response.value()
    }

    func fetchRoute(id: String) async throws -> Route {
        throw StubError.unused
    }
}

private actor ActivityStub: ActivityRepository {
    private var responses: [ResponseGate<[ActivitySummary]>]
    init(_ responses: [ResponseGate<[ActivitySummary]>]) {
        self.responses = responses
    }

    func fetchActivities() async throws -> [ActivitySummary] {
        guard !responses.isEmpty else { throw StubError.unused }
        return try await responses.removeFirst().value()
    }

    func fetchActivity(id: String) async throws -> Activity {
        throw StubError.unused
    }
}

private enum StubError: Error { case unused }

private func activity(_ id: String) -> ActivitySummary {
    ActivitySummary(
        id: id, name: id, distance: 1000, movingTime: 300,
        elapsedTime: 300, elevationGain: 10, sportType: "Run"
    )
}

private let route = RouteSummary(id: "route", name: "Route", distance: 1000, elevationGain: 10)

@MainActor
private func makeModel(
    connected: Bool,
    routes: ResponseGate<[RouteSummary]>,
    strava: ResponseGate<[ActivitySummary]>,
    health: [ResponseGate<[ActivitySummary]>]
) -> RoutesViewModel {
    RoutesViewModel(
        getRoutes: GetRoutesUseCase(repository: RouteStub(routes)),
        getStravaActivities: GetActivitiesUseCase(repository: ActivityStub([strava])),
        getHealthActivities: GetActivitiesUseCase(repository: ActivityStub(health)),
        isStravaConnected: connected
    )
}

@MainActor
@Test(arguments: [true, false])
func disconnectRejectsOldResultsRegardlessOfCompletionOrder(oldFinishesFirst: Bool) async {
    let routes = ResponseGate<[RouteSummary]>()
    let strava = ResponseGate<[ActivitySummary]>()
    let oldHealth = ResponseGate<[ActivitySummary]>()
    let newHealth = ResponseGate<[ActivitySummary]>()
    let model = makeModel(connected: true, routes: routes, strava: strava, health: [oldHealth, newHealth])
    let oldLoad = Task { await model.load() }
    await routes.waitUntilStarted()
    await strava.waitUntilStarted()
    await oldHealth.waitUntilStarted()

    model.setStravaConnected(false)
    let newLoad = Task { await model.load() }
    await newHealth.waitUntilStarted()
    if oldFinishesFirst {
        await routes.finish([route])
        await strava.finish([activity("old-strava")])
        await oldHealth.finish([activity("old-health")])
        await oldLoad.value
        #expect(model.isLoading) // The old request must not stop the new spinner.
        #expect(model.activities.isEmpty)
    }
    await newHealth.finish([activity("current-health")])
    await newLoad.value
    if !oldFinishesFirst {
        await routes.finish([route])
        await strava.finish([activity("old-strava")])
        await oldHealth.finish([activity("old-health")])
        await oldLoad.value
    }
    #expect(model.routes.isEmpty)
    #expect(model.activities.map(\.summary.id) == ["current-health"])
    #expect(model.activities.allSatisfy { $0.source == .appleFitness })
    #expect(!model.isLoading)
}

@MainActor
@Test
func reconnectStartsNewLoadWhileOfflineLoadIsStillPending() async {
    let routes = ResponseGate<[RouteSummary]>()
    let strava = ResponseGate<[ActivitySummary]>()
    let oldHealth = ResponseGate<[ActivitySummary]>()
    let newHealth = ResponseGate<[ActivitySummary]>()
    let model = makeModel(connected: false, routes: routes, strava: strava, health: [oldHealth, newHealth])
    let oldLoad = Task { await model.load() }
    await oldHealth.waitUntilStarted()
    model.setStravaConnected(true)
    let newLoad = Task { await model.load() }
    await routes.waitUntilStarted()
    await strava.waitUntilStarted()
    await newHealth.waitUntilStarted()
    await routes.finish([route])
    await strava.finish([activity("strava")])
    await newHealth.finish([activity("health")])
    await newLoad.value
    await oldHealth.finish([activity("outdated")])
    await oldLoad.value
    #expect(model.routes == [route])
    #expect(model.activities.map(\.summary.id) == ["health", "strava"])
    #expect(!model.isLoading)
}

@MainActor
@Test
func cancelledLoadDoesNotPublishLateResponses() async {
    let routes = ResponseGate<[RouteSummary]>()
    let strava = ResponseGate<[ActivitySummary]>()
    let health = ResponseGate<[ActivitySummary]>()
    let model = makeModel(connected: true, routes: routes, strava: strava, health: [health])
    let pending = Task { await model.load() }
    await routes.waitUntilStarted()
    await strava.waitUntilStarted()
    await health.waitUntilStarted()
    pending.cancel()
    await routes.finish([route])
    await strava.finish([activity("strava")])
    await health.finish([activity("health")])
    await pending.value
    #expect(model.routes.isEmpty)
    #expect(model.activities.isEmpty)
    #expect(model.errorMessage == nil)
    #expect(!model.isLoading)
}
