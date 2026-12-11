import Foundation

public actor OAuthAccessTokenProvider: AccessTokenProvider {
    private let tokenStore: any TokenStore
    private let oauthClient: StravaOAuthClient
    private var sessionGeneration = 0
    private var refreshTask: Task<StravaToken, Error>?

    public init(
        tokenStore: any TokenStore,
        oauthClient: StravaOAuthClient
    ) {
        self.tokenStore = tokenStore
        self.oauthClient = oauthClient
    }

    public func saveSession(_ token: StravaToken) throws {
        invalidateRefresh()
        try tokenStore.save(token)
    }

    public func signOut() throws {
        invalidateRefresh()
        try tokenStore.delete()
    }

    public func accessToken() async throws -> String {
        guard let token = try tokenStore.load() else {
            throw StravaOAuthError.noToken
        }
        guard token.isExpired else { return token.accessToken }

        let task: Task<StravaToken, Error>
        if let refreshTask {
            task = refreshTask
        } else {
            let generation = sessionGeneration
            task = Task {
                try await self.refresh(token, generation: generation)
            }
            refreshTask = task
        }
        let refreshed = try await task.value
        try Task.checkCancellation()
        return refreshed.accessToken
    }

    private func refresh(
        _ token: StravaToken,
        generation: Int
    ) async throws -> StravaToken {
        defer {
            if generation == sessionGeneration {
                refreshTask = nil
            }
        }
        let response = try await oauthClient.refreshToken(token.refreshToken)
        try Task.checkCancellation()
        guard generation == sessionGeneration else {
            throw StravaOAuthError.noToken
        }
        let refreshed = StravaToken(
            accessToken: response.accessToken,
            refreshToken: response.refreshToken,
            expiresAt: response.expiresAt,
            athleteID: token.athleteID
        )
        try tokenStore.save(refreshed)
        return refreshed
    }

    private func invalidateRefresh() {
        sessionGeneration += 1
        refreshTask?.cancel()
        refreshTask = nil
    }
}
