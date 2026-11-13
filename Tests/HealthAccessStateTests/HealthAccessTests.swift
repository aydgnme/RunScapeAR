import DataLayer
@testable import HealthAccessState
import Testing

private actor HealthStoreStub: HealthWorkoutStore {
    private var state: HealthAuthorizationState
    private var fails: Bool
    private(set) var requests = 0

    init(state: HealthAuthorizationState = .notDetermined, fails: Bool = false) {
        self.state = state
        self.fails = fails
    }

    func authorizationState() async -> HealthAuthorizationState {
        state
    }

    func requestAuthorization() async throws {
        requests += 1
        if fails {
            throw HealthWorkoutStoreError.unavailable
        }
        state = .requested
    }

    func allowRetry() {
        fails = false
    }

    func workouts(limit: Int) async throws -> [HealthWorkoutSample] {
        []
    }

    func workout(id: String) async throws -> HealthWorkoutSample {
        throw HealthWorkoutStoreError.workoutNotFound
    }

    func routeLocations(workoutID: String) async throws -> [HealthLocationSample] {
        []
    }
}

@MainActor
@Test
func checkingHealthStatusDoesNotRequestPermission() async {
    let store = HealthStoreStub()
    let model = HealthAccessViewModel(store: store)
    await model.refresh()
    #expect(await store.requests == 0)
    #expect(model.state == .notDetermined)
}

@MainActor
@Test
func alreadyRequestedHealthPermissionIsNotPromptedAgain() async {
    let store = HealthStoreStub()
    let model = HealthAccessViewModel(store: store)
    await model.requestIfNeeded()
    await model.requestIfNeeded()
    #expect(await store.requests == 1)
    #expect(model.state == .requested)
    #expect(!model.isLoading)
}

@MainActor
@Test
func failedHealthRequestCanBeRetried() async {
    let store = HealthStoreStub(fails: true)
    let model = HealthAccessViewModel(store: store)
    await model.requestIfNeeded()
    #expect(model.errorMessage != nil)
    #expect(!model.isLoading)
    await store.allowRetry()
    await model.requestIfNeeded()
    #expect(model.errorMessage == nil)
    #expect(model.state == .requested)
    #expect(await store.requests == 2)
}

@MainActor
@Test
func unavailableHealthDoesNotRequestAccess() async {
    let store = HealthStoreStub(state: .unavailable)
    let model = HealthAccessViewModel(store: store)
    await model.requestIfNeeded()
    #expect(await store.requests == 0)
    #expect(model.state == .unavailable)
    #expect(!model.isLoading)
}
