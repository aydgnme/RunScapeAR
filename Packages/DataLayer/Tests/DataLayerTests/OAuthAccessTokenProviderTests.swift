@testable import DataLayer
import Foundation
import Testing

private final class MemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: StravaToken?

    init(token: StravaToken) {
        self.token = token
    }

    func load() throws -> StravaToken? {
        lock.withLock { token }
    }

    func save(_ token: StravaToken) throws {
        lock.withLock { self.token = token }
    }

    func delete() throws {
        lock.withLock { token = nil }
    }
}

private actor RefreshHTTPClient: HTTPClient {
    private(set) var calls = 0
    private var responseContinuation: CheckedContinuation<HTTPResponse, Never>?
    private var startedContinuation: CheckedContinuation<Void, Never>?
    let holdsResponse: Bool

    init(holdsResponse: Bool = false) {
        self.holdsResponse = holdsResponse
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        calls += 1
        if holdsResponse {
            return await withCheckedContinuation { continuation in
                responseContinuation = continuation
                startedContinuation?.resume()
                startedContinuation = nil
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        return response()
    }

    func waitUntilStarted() async {
        if responseContinuation != nil {
            return
        }
        await withCheckedContinuation { startedContinuation = $0 }
    }

    /// Intentionally ignores cancellation, like a transport that finishes after logout.
    func finish() {
        responseContinuation?.resume(returning: response())
        responseContinuation = nil
    }

    private func response() -> HTTPResponse {
        HTTPResponse(
            data: Data("""
            {"access_token":"refreshed","refresh_token":"rotated","expires_at":4102444800}
            """.utf8),
            statusCode: 200
        )
    }
}

private func expiredToken() -> StravaToken {
    StravaToken(
        accessToken: "expired", refreshToken: "old-refresh",
        expiresAt: .distantPast, athleteID: 42
    )
}

private func makeProvider(
    store: MemoryTokenStore,
    http: RefreshHTTPClient
) -> OAuthAccessTokenProvider {
    OAuthAccessTokenProvider(
        tokenStore: store,
        oauthClient: StravaOAuthClient(
            httpClient: http,
            config: StravaOAuthConfig(
                clientID: "test",
                brokerURL: URL(string: "https://example.invalid")!
            )
        )
    )
}

@Test
func concurrentRequestsShareRefreshAndPreserveAthlete() async throws {
    let store = MemoryTokenStore(token: expiredToken())
    let http = RefreshHTTPClient()
    let provider = makeProvider(store: store, http: http)
    try await withThrowingTaskGroup(of: String.self) { group in
        for _ in 0 ..< 20 {
            group.addTask { try await provider.accessToken() }
        }
        for try await token in group {
            #expect(token == "refreshed")
        }
    }
    #expect(await http.calls == 1)
    #expect(try store.load()?.athleteID == 42)
}

@Test
func signOutPreventsLateRefreshFromRestoringToken() async throws {
    let store = MemoryTokenStore(token: expiredToken())
    let http = RefreshHTTPClient(holdsResponse: true)
    let provider = makeProvider(store: store, http: http)
    let pending = Task { try await provider.accessToken() }
    await http.waitUntilStarted()
    try await provider.signOut()
    await http.finish()
    await #expect(throws: CancellationError.self) { try await pending.value }
    #expect(try store.load() == nil)
    await #expect(throws: StravaOAuthError.self) { try await provider.accessToken() }
}

@Test
func newSessionCannotBeOverwrittenByOldRefresh() async throws {
    let store = MemoryTokenStore(token: expiredToken())
    let http = RefreshHTTPClient(holdsResponse: true)
    let provider = makeProvider(store: store, http: http)
    let pending = Task { try await provider.accessToken() }
    await http.waitUntilStarted()
    try await provider.saveSession(StravaToken(
        accessToken: "new-account", refreshToken: "new-account-refresh",
        expiresAt: .distantFuture, athleteID: 99
    ))
    await http.finish()
    await #expect(throws: CancellationError.self) { try await pending.value }
    #expect(try await provider.accessToken() == "new-account")
    #expect(try store.load()?.athleteID == 99)
}
