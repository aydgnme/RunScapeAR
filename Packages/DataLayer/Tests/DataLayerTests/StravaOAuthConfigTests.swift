@testable import DataLayer
import Foundation
import Testing

@Test(arguments: ["", " ", "preview", "$(STRAVA_CLIENT_ID)", "123abc", "0", "-1", "１２３"])
func invalidClientIDDoesNotOpenAuthorization(id: String) throws {
    let config = try StravaOAuthConfig(clientID: id, brokerURL: #require(URL(string: "https://example.invalid")))
    #expect(config.authorizationURL == nil)
}

@Test
func authorizationUsesNormalizedNumericClientID() throws {
    let config = try StravaOAuthConfig(
        clientID: " 12345\n",
        brokerURL: #require(URL(string: "https://example.invalid"))
    )
    let url = try #require(config.authorizationURL)
    let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    #expect(query.first { $0.name == "client_id" }?.value == "12345")
    #expect(query.first { $0.name == "redirect_uri" }?.value == "runscapear://localhost/callback")
}
