import Foundation
import CryptoKit
import Security

public enum PKCECallbackError: Error, Equatable {
    case accessDenied
    case authorizationError(String)
    case stateMismatch
    case missingCode
}

/**
 What has to survive the trip through the browser in the PKCE flow: keep it until the callback arrives.
 The SDK keeps no state, so this is plain strings and Codable for the app to persist across process death.
 */
public struct PKCEAuthorizationRequest: Codable, Equatable {
    public let url: String
    public let state: String
    public let codeVerifier: String
    public let redirectUri: String?

    public init(url: String, state: String, codeVerifier: String, redirectUri: String?) {
        self.url = url
        self.state = state
        self.codeVerifier = codeVerifier
        self.redirectUri = redirectUri
    }

    public func authorizationCode(from callbackUrl: URL) throws -> String {
        let components = URLComponents(url: callbackUrl, resolvingAgainstBaseURL: false)
        let fragment = PKCE.parameters(components?.percentEncodedFragment)
        let query = PKCE.parameters(components?.percentEncodedQuery)

        // Errors are checked before state because the server omits state when it reports one.
        if let error = fragment["error"] ?? query["error"] {
            throw error == "access_denied" ? PKCECallbackError.accessDenied : PKCECallbackError.authorizationError(error)
        }
        guard query["state"] == state else {
            throw PKCECallbackError.stateMismatch
        }
        guard let code = query["code"], !code.isEmpty else {
            throw PKCECallbackError.missingCode
        }
        return code
    }
}

enum PKCE {
    /// 32 random bytes as base64url, which is also URL-safe as the server appends `state` to the redirect without encoding it.
    static func randomURLSafeString() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        // A guessable verifier or state defeats PKCE, so there is no weaker fallback.
        precondition(status == errSecSuccess, "SecRandomCopyBytes failed: \(status)")
        return base64URLEncodedWithoutPadding(Data(bytes))
    }

    static func codeChallenge(for codeVerifier: String) -> String {
        return base64URLEncodedWithoutPadding(Data(SHA256.hash(data: Data(codeVerifier.utf8))))
    }

    static func base64URLEncodedWithoutPadding(_ data: Data) -> String {
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Not `URLComponents.queryItems`, because the server reports validation errors in the fragment.
    static func parameters(_ percentEncoded: String?) -> [String: String] {
        var result: [String: String] = [:]
        for pair in (percentEncoded ?? "").split(separator: "&") {
            let nameAndValue = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let name = nameAndValue[0].removingPercentEncoding ?? nameAndValue[0]
            let value = nameAndValue.count > 1 ? (nameAndValue[1].removingPercentEncoding ?? nameAndValue[1]) : ""
            if result[name] == nil {
                result[name] = value
            }
        }
        return result
    }
}
