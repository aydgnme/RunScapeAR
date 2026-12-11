import AuthenticationServices
import DataLayer
import Foundation
import Observation
import Platform
import SwiftUI

/// Where courses come from besides files: Apple Health (on the phone) and Strava (through the
/// token function that keeps the client secret off the phone). Both optional.
@Observable
final class CourseSources {
    enum StravaState: Equatable {
        /// This build has no token function URL (or client ID): Strava is hidden.
        case unavailable
        case signedOut
        case connecting
        case connected
        case failed(String)
    }

    private(set) var strava: StravaState
    private(set) var healthAvailable: Bool

    let stravaConfig: StravaOAuthConfig?
    private let oauthClient: StravaOAuthClient?
    private let tokens: OAuthAccessTokenProvider?
    private let tokenStore: KeychainTokenStore
    private let stravaSource: StravaCourseSource?
    private let health: HealthCourseSource?

    init(bundle: Bundle = .main, testing: Bool = false) {
        let http = URLSessionHTTPClient()
        tokenStore = KeychainTokenStore()
        let clientID = (bundle.object(forInfoDictionaryKey: "StravaClientID") as? String) ?? ""
        let tokenURL = (bundle.object(forInfoDictionaryKey: "StravaTokenURL") as? String)
            .flatMap { $0.hasPrefix("https://") ? URL(string: $0) : nil }
        if !testing, let tokenURL, !clientID.isEmpty {
            let config = StravaOAuthConfig(clientID: clientID, brokerURL: tokenURL)
            let oauth = StravaOAuthClient(httpClient: http, config: config)
            let provider = OAuthAccessTokenProvider(tokenStore: tokenStore, oauthClient: oauth)
            stravaConfig = config.authorizationURL == nil ? nil : config
            oauthClient = oauth
            tokens = provider
            stravaSource = StravaCourseSource(client: StravaClient(httpClient: http, tokenProvider: provider))
            strava = (try? tokenStore.load()) != nil ? .connected : .signedOut
        } else {
            stravaConfig = nil
            oauthClient = nil
            tokens = nil
            stravaSource = nil
            strava = .unavailable
        }
        #if os(iOS)
            health = testing ? nil : HealthCourseSource(store: HealthKitWorkoutStore())
        #else
            health = nil
        #endif
        healthAvailable = health != nil
    }

    // MARK: Strava

    /// Sign in with Strava in a private browser sheet. `state` guards against a forged callback.
    func connectStrava(using session: WebAuthenticationSession) async {
        guard let config = stravaConfig, let oauthClient, let tokens,
              var components = config.authorizationURL
                  .flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        else { return }
        let state = UUID().uuidString
        components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: "state", value: state)]
        guard let url = components.url else { return }
        strava = .connecting
        do {
            let callback = try await session.authenticate(
                using: url, callbackURLScheme: "runscapear", preferredBrowserSession: .ephemeral
            )
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard items.first(where: { $0.name == "state" })?.value == state else {
                strava = .failed("Sign-in was interrupted. Try again.")
                return
            }
            guard let code = items.first(where: { $0.name == "code" })?.value else {
                // Declined on Strava's page ("error=access_denied").
                strava = .signedOut
                return
            }
            let scope = items.first(where: { $0.name == "scope" })?.value ?? ""
            guard scope.contains("read_all") || scope.contains("activity:read") else {
                strava = .failed("RunScape needs access to your routes and activities.")
                return
            }
            try await tokens.saveSession(oauthClient.exchangeCode(code))
            strava = .connected
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            strava = .signedOut
        } catch {
            strava = .failed("Couldn't connect to Strava. Check your connection and try again.")
        }
    }

    func disconnectStrava() async {
        try? await tokens?.signOut()
        strava = stravaConfig == nil ? .unavailable : .signedOut
    }

    func stravaRoutes() async throws -> [StravaCourseItem] {
        try await withStrava { try await $0.routes() }
    }

    func stravaActivities() async throws -> [StravaCourseItem] {
        try await withStrava { try await $0.activities() }
    }

    func gpx(for item: StravaCourseItem) async throws -> Data {
        try await withStrava { try await $0.gpx(for: item) }
    }

    /// A revoked or expired session signs out instead of failing over and over.
    private func withStrava<T>(_ work: (StravaCourseSource) async throws -> T) async throws -> T {
        guard let stravaSource else { throw StravaOAuthError.noToken }
        do {
            return try await work(stravaSource)
        } catch StravaError.unauthorized, StravaOAuthError.noToken, StravaOAuthError.tokenExchangeFailed {
            await disconnectStrava()
            throw StravaOAuthError.noToken
        }
    }

    // MARK: Apple Health

    func healthWorkouts() async throws -> [HealthCourseItem] {
        guard let health else { return [] }
        try await health.requestAccess()
        return try await health.workouts()
    }

    func gpx(for item: HealthCourseItem, name: String) async throws -> Data? {
        try await health?.gpx(for: item, name: name)
    }

    /// Pace per effort-km from recent runs; nil with fewer than three usable runs.
    func learnedPace() async throws -> (pace: TimeInterval, runs: Int)? {
        guard let health else { return nil }
        try await health.requestAccess()
        let runs = try await health.recentRuns().map {
            PastRun(distance: $0.distance, ascent: $0.ascent, duration: $0.duration)
        }
        return TimeEstimator.learnedPace(from: runs).map { ($0, runs.count) }
    }
}
