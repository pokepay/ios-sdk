import APIKit

public extension OAuthAPI.Token {
    struct ExchangeAuthCodeWithPKCE: OAuthAPIRequest {
        public let code: String
        public let grantType: String = "authorization_code"
        public let clientId: String
        public let codeVerifier: String
        public let redirectUri: String?

        public typealias Response = AccessToken

        public init(code: String, clientId: String, codeVerifier: String, redirectUri: String? = nil) {
            self.code = code
            self.clientId = clientId
            self.codeVerifier = codeVerifier
            self.redirectUri = redirectUri
        }

        public var method: HTTPMethod {
            return .post
        }

        public var path: String {
            return "/oauth/token"
        }

        // No client_secret key at all, not even empty: the server rejects it on the PKCE path.
        public var parameters: Any? {
            var parameters = [
              "code": code,
              "grant_type": grantType,
              "client_id": clientId,
              "code_verifier": codeVerifier
            ]
            if let redirectUri = redirectUri {
                parameters["redirect_uri"] = redirectUri
            }
            return parameters
        }
    }
}
