import XCTest
import APIKit
@testable import Pokepay

final class PKCEOAuthClientTests: XCTestCase {
    private let urlSafeCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

    private func queryItems(_ url: String) -> [String: String] {
        var items: [String: String] = [:]
        for item in URLComponents(string: url)?.queryItems ?? [] {
            items[item.name] = item.value
        }
        return items
    }

    private func body<R: APIKit.Request>(of request: OAuthEnvRequest<R>) throws -> [String: String] {
        let urlRequest = try request.buildURLRequest()
        let body = try XCTUnwrap(urlRequest.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
    }

    // MARK: - Generation

    func testCodeChallengeMatchesRFC7636AppendixB() {
        XCTAssertEqual(PKCE.codeChallenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
                       "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testVerifierAndStateAre43URLSafeCharactersAndFresh() {
        let client = Pokepay.PKCEOAuthClient(clientId: "client")
        let first = client.createAuthorizationRequest()
        let second = client.createAuthorizationRequest()

        for value in [first.codeVerifier, first.state, second.codeVerifier, second.state] {
            XCTAssertEqual(value.count, 43)
            XCTAssertTrue(value.unicodeScalars.allSatisfy { urlSafeCharacters.contains($0) }, value)
        }
        XCTAssertNotEqual(first.codeVerifier, first.state)
        XCTAssertNotEqual(first.codeVerifier, second.codeVerifier)
        XCTAssertNotEqual(first.state, second.state)
    }

    // MARK: - Authorization URL

    func testAuthorizationUrlWithoutRedirectUriOrContact() {
        let client = Pokepay.PKCEOAuthClient(clientId: "client", env: .production)
        let request = client.makeAuthorizationRequest(contact: nil,
                                                      codeVerifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk",
                                                      state: "state-123")

        XCTAssertEqual(request.url,
                       "https://www.pokepay.jp/oauth/authorize?client_id=client&response_type=code"
                       + "&code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&code_challenge_method=S256&state=state-123")
        XCTAssertEqual(request.state, "state-123")
        XCTAssertEqual(request.codeVerifier, "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        XCTAssertNil(request.redirectUri)
    }

    func testAuthorizationUrlWithRedirectUriAndContact() {
        let client = Pokepay.PKCEOAuthClient(clientId: "client", redirectUri: "myapp://oauth/callback", env: .sandbox)
        let request = client.makeAuthorizationRequest(contact: "山田 taro+1@example.com",
                                                      codeVerifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk",
                                                      state: "state-123")

        XCTAssertEqual(request.url,
                       "https://www-sandbox.pokepay.jp/oauth/authorize?client_id=client&response_type=code"
                       + "&code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&code_challenge_method=S256&state=state-123"
                       + "&redirect_uri=myapp%3A%2F%2Foauth%2Fcallback"
                       + "&contact=%E5%B1%B1%E7%94%B0%20taro%2B1%40example.com")
        XCTAssertEqual(request.redirectUri, "myapp://oauth/callback")
        XCTAssertEqual(queryItems(request.url)["redirect_uri"], "myapp://oauth/callback")
        XCTAssertEqual(queryItems(request.url)["contact"], "山田 taro+1@example.com")
    }

    func testCreateAuthorizationRequestPutsItsOwnVerifierAndStateInTheUrl() {
        let client = Pokepay.PKCEOAuthClient(clientId: "client", redirectUri: "myapp://oauth/callback")
        let request = client.createAuthorizationRequest(contact: "taro@example.com")
        let items = queryItems(request.url)

        XCTAssertTrue(request.url.hasPrefix("https://www-dev.pokepay.jp/oauth/authorize?client_id=client&response_type=code&"))
        XCTAssertEqual(items["code_challenge"], PKCE.codeChallenge(for: request.codeVerifier))
        XCTAssertEqual(items["code_challenge_method"], "S256")
        XCTAssertEqual(items["state"], request.state)
        XCTAssertEqual(items["redirect_uri"], "myapp://oauth/callback")
        XCTAssertEqual(items["contact"], "taro@example.com")
        XCTAssertNil(items["code_verifier"])
    }

    // MARK: - Token requests

    func testExchangeAuthCodeWithPKCEParameters() {
        let withoutRedirect = OAuthAPI.Token.ExchangeAuthCodeWithPKCE(code: "code", clientId: "client", codeVerifier: "verifier")
        XCTAssertEqual(withoutRedirect.parameters as? [String: String], [
            "grant_type": "authorization_code",
            "code": "code",
            "client_id": "client",
            "code_verifier": "verifier",
        ])

        let withRedirect = OAuthAPI.Token.ExchangeAuthCodeWithPKCE(code: "code", clientId: "client", codeVerifier: "verifier",
                                                                   redirectUri: "myapp://oauth/callback")
        XCTAssertEqual(withRedirect.parameters as? [String: String], [
            "grant_type": "authorization_code",
            "code": "code",
            "client_id": "client",
            "code_verifier": "verifier",
            "redirect_uri": "myapp://oauth/callback",
        ])
    }

    func testRefreshPKCEAccessTokenParameters() {
        let request = OAuthAPI.Token.RefreshPKCEAccessToken(refreshToken: "refresh", clientId: "client")
        XCTAssertEqual(request.parameters as? [String: String], [
            "grant_type": "refresh_token",
            "refresh_token": "refresh",
            "client_id": "client",
        ])
    }

    func testClientSendsRedirectUriOnlyWhenBuiltWithOne() {
        let withoutRedirect = Pokepay.PKCEOAuthClient(clientId: "client")
            .exchangeAuthCodeRequest(code: "code", codeVerifier: "verifier")
        let withRedirect = Pokepay.PKCEOAuthClient(clientId: "client", redirectUri: "myapp://oauth/callback")
            .exchangeAuthCodeRequest(code: "code", codeVerifier: "verifier")

        XCTAssertEqual(withoutRedirect.parameters as? [String: String], [
            "grant_type": "authorization_code",
            "code": "code",
            "client_id": "client",
            "code_verifier": "verifier",
        ])
        XCTAssertEqual((withRedirect.parameters as? [String: String])?["redirect_uri"], "myapp://oauth/callback")
    }

    func testTokenRequestsSendNoClientSecretOnTheWire() throws {
        let client = Pokepay.PKCEOAuthClient(clientId: "client", redirectUri: "myapp://oauth/callback", env: .production)

        let exchange = OAuthEnvRequest(request: client.exchangeAuthCodeRequest(code: "code", codeVerifier: "verifier"),
                                       endpoint: client.wwwBaseURL)
        XCTAssertEqual(try exchange.buildURLRequest().url?.absoluteString, "https://www.pokepay.jp/oauth/token")
        XCTAssertEqual(try exchange.buildURLRequest().httpMethod, "POST")
        XCTAssertEqual(try body(of: exchange), [
            "grant_type": "authorization_code",
            "code": "code",
            "client_id": "client",
            "code_verifier": "verifier",
            "redirect_uri": "myapp://oauth/callback",
        ])

        let refresh = OAuthEnvRequest(request: OAuthAPI.Token.RefreshPKCEAccessToken(refreshToken: "refresh", clientId: "client"),
                                      endpoint: client.wwwBaseURL)
        XCTAssertNil(try body(of: refresh)["client_secret"])
        XCTAssertEqual(try body(of: refresh).count, 3)
    }

    // MARK: - Existing secret flow

    func testOAuthClientAuthorizationUrlIsUnchanged() {
        let client = Pokepay.OAuthClient(clientId: "client", clientSecret: "secret", env: .production)
        XCTAssertEqual(client.getAuthorizationUrl(),
                       "https://www.pokepay.jp/oauth/authorize?client_id=client&response_type=code")
        XCTAssertEqual(client.getAuthorizationUrl(contact: "taro@example.com"),
                       "https://www.pokepay.jp/oauth/authorize?client_id=client&response_type=code&contact=taro%40example%2Ecom")
        XCTAssertEqual(Pokepay.OAuthClient(clientId: "client", clientSecret: "secret").getAuthorizationUrl(),
                       "https://www-dev.pokepay.jp/oauth/authorize?client_id=client&response_type=code")
    }
}
