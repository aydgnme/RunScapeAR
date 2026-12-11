import Foundation

public struct StravaOAuthConfig: Sendable {
    public let clientID: String
    public let brokerURL: URL
    public let redirectURI: String
    public let scopes: String

    public init(
        clientID: String,
        brokerURL: URL,
        // Strava matches the redirect host against the app's
        // Authorization Callback Domain; `localhost` is always allowed.
        redirectURI: String = "runscapear://localhost/callback",
        scopes: String = "read,read_all,activity:read_all"
    ) {
        self.clientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.brokerURL = brokerURL
        self.redirectURI = redirectURI
        self.scopes = scopes
    }

    public var authorizationURL: URL? {
        guard !clientID.isEmpty,
              clientID.utf8.allSatisfy({ (48 ... 57).contains($0) }),
              let numericID = Int64(clientID), numericID > 0
        else { return nil }

        // The web endpoint keeps the flow inside ASWebAuthenticationSession;
        // `/oauth/mobile/authorize` hands off to the Strava app, whose
        // redirect the session cannot capture.
        var components = URLComponents(
            string: "https://www.strava.com/oauth/authorize"
        )

        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "approval_prompt", value: "auto"),
            URLQueryItem(name: "scope", value: scopes)
        ]

        return components?.url
    }
}
