import AuthenticationServices
import DataLayer
import Observation
import UIKit

@MainActor
@Observable
final class AuthViewModel {
    private let config: StravaOAuthConfig
    private let oauthClient: StravaOAuthClient
    private let session: OAuthAccessTokenProvider
    private var webSession: ASWebAuthenticationSession?
    private var presentationProvider: AuthenticationPresentationProvider?

    private(set) var isAuthenticated = false
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    init(
        config: StravaOAuthConfig,
        oauthClient: StravaOAuthClient,
        tokenStore: any TokenStore,
        session: OAuthAccessTokenProvider
    ) {
        self.config = config
        self.oauthClient = oauthClient
        self.session = session

        isAuthenticated = (try? tokenStore.load()) != nil
    }

    func signIn() async {
        guard !isLoading else { return }
        guard !config.clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let authURL = config.authorizationURL
        else {
            errorMessage = "Strava sign-in isn't available yet. Please try again later."
            return
        }

        isLoading = true
        errorMessage = nil

        defer {
            isLoading = false
        }

        do {
            let callbackURL = try await authenticate(
                url: authURL,
                callbackScheme: "runscapear"
            )

            guard let code = extractCode(from: callbackURL) else {
                errorMessage = "Authentication was cancelled."
                return
            }

            let token = try await oauthClient.exchangeCode(code)
            try await session.saveSession(token)
            isAuthenticated = true
        } catch ASWebAuthenticationSessionError.canceledLogin {
            errorMessage = nil
        } catch {
            errorMessage = "Sign in failed. Please try again."
        }
    }

    func signOut() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            try await session.signOut()
            isAuthenticated = false
        } catch {
            errorMessage = "Could not sign out. Please try again."
        }
    }

    private func authenticate(
        url: URL,
        callbackScheme: String
    ) async throws -> URL {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?
            .windows.first(where: \.isKeyWindow)
        else {
            throw ASWebAuthenticationSessionError(.presentationContextNotProvided)
        }
        let provider = AuthenticationPresentationProvider(window: window)
        presentationProvider = provider
        defer {
            webSession = nil
            presentationProvider = nil
        }
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: callbackScheme
            ) { callbackURL, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(
                        throwing: ASWebAuthenticationSessionError(
                            .canceledLogin
                        )
                    )
                }
            }

            webSession = session
            session.presentationContextProvider = provider
            session.prefersEphemeralWebBrowserSession = false
            guard session.canStart else {
                continuation.resume(throwing: ASWebAuthenticationSessionError(.presentationContextInvalid))
                return
            }
            session.start()
        }
    }

    private func extractCode(from url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "code" })?
            .value
    }
}

@MainActor
private final class AuthenticationPresentationProvider: NSObject,
    ASWebAuthenticationPresentationContextProviding
{
    private let window: UIWindow

    init(window: UIWindow) {
        self.window = window
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        window
    }
}
