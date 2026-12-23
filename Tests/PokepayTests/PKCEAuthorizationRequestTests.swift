import XCTest
@testable import Pokepay

final class PKCEAuthorizationRequestTests: XCTestCase {
    private let request = PKCEAuthorizationRequest(url: "https://www-dev.pokepay.jp/oauth/authorize?client_id=client",
                                                   state: "expected-state",
                                                   codeVerifier: "verifier",
                                                   redirectUri: "myapp://oauth/callback")

    private func callbackError(_ callbackUrl: String, file: StaticString = #filePath, line: UInt = #line) -> PKCECallbackError? {
        do {
            let code = try request.authorizationCode(from: URL(string: callbackUrl)!)
            XCTFail("Expected an error, got code \(code)", file: file, line: line)
            return nil
        } catch let error as PKCECallbackError {
            return error
        } catch {
            XCTFail("Unexpected error \(error)", file: file, line: line)
            return nil
        }
    }

    // MARK: - Callback parsing, in the order the checks run

    func testFragmentErrorComesFirst() {
        XCTAssertEqual(callbackError("myapp://oauth/callback#error=invalid_request"),
                       .authorizationError("invalid_request"))
        XCTAssertEqual(callbackError("myapp://oauth/callback#error=access_denied"), .accessDenied)
        XCTAssertEqual(callbackError("myapp://oauth/callback?code=abc&state=expected-state#error=invalid_request"),
                       .authorizationError("invalid_request"))
        XCTAssertEqual(callbackError("myapp://oauth/callback?error=server_error#error=invalid_request"),
                       .authorizationError("invalid_request"))
    }

    func testQueryErrorIsReportedWithoutStateCheck() {
        XCTAssertEqual(callbackError("myapp://oauth/callback?error=access_denied"), .accessDenied)
        XCTAssertEqual(callbackError("myapp://oauth/callback?error=server_error"), .authorizationError("server_error"))
        XCTAssertEqual(callbackError("myapp://oauth/callback?error=server_error&state=other-state"),
                       .authorizationError("server_error"))
    }

    func testStateMismatch() {
        XCTAssertEqual(callbackError("myapp://oauth/callback?code=abc&state=other-state"), .stateMismatch)
        XCTAssertEqual(callbackError("myapp://oauth/callback?code=abc"), .stateMismatch)
        XCTAssertEqual(callbackError("myapp://oauth/callback?code=abc&state="), .stateMismatch)
        XCTAssertEqual(callbackError("myapp://oauth/callback"), .stateMismatch)
    }

    func testMissingCode() {
        XCTAssertEqual(callbackError("myapp://oauth/callback?state=expected-state"), .missingCode)
        XCTAssertEqual(callbackError("myapp://oauth/callback?code=&state=expected-state"), .missingCode)
        XCTAssertEqual(callbackError("myapp://oauth/callback?code&state=expected-state"), .missingCode)
    }

    func testReturnsDecodedCode() throws {
        XCTAssertEqual(try request.authorizationCode(from: URL(string: "myapp://oauth/callback?code=abc&state=expected-state")!),
                       "abc")
        XCTAssertEqual(try request.authorizationCode(from: URL(string: "myapp://oauth/callback?state=expected-state&code=a%2Fb%3Dc")!),
                       "a/b=c")
    }

    // MARK: - Persistence

    func testCodableRoundTrip() throws {
        let withoutRedirect = PKCEAuthorizationRequest(url: "https://www.pokepay.jp/oauth/authorize?client_id=client",
                                                       state: "state", codeVerifier: "verifier", redirectUri: nil)
        for original in [request, withoutRedirect] {
            let decoded = try JSONDecoder().decode(PKCEAuthorizationRequest.self, from: JSONEncoder().encode(original))
            XCTAssertEqual(decoded, original)
        }
    }

    func testDecodesFromPlainStrings() throws {
        let json = #"{"url":"https://www.pokepay.jp/oauth/authorize","state":"s","codeVerifier":"v","redirectUri":"myapp://cb"}"#
        XCTAssertEqual(try JSONDecoder().decode(PKCEAuthorizationRequest.self, from: Data(json.utf8)),
                       PKCEAuthorizationRequest(url: "https://www.pokepay.jp/oauth/authorize", state: "s",
                                                codeVerifier: "v", redirectUri: "myapp://cb"))
    }
}
