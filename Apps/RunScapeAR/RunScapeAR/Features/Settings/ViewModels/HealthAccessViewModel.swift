import DataLayer
import Observation

@MainActor
@Observable
final class HealthAccessViewModel {
    private let store: any HealthWorkoutStore

    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var state: HealthAuthorizationState = .notDetermined

    init(store: any HealthWorkoutStore) {
        self.store = store
    }

    func refresh() async {
        state = await store.authorizationState()
    }

    /// Shows the Health permission sheet once; later calls are no-ops.
    func requestIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        await refresh()
        guard state == .notDetermined else {
            return
        }
        do {
            try await store.requestAuthorization()
        } catch {
            errorMessage = "Couldn't request Health access. Please try again."
        }
        await refresh()
    }
}
