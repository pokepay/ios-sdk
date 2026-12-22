import XCTest
import APIKit
@testable import Pokepay

final class ErrorDescriptionTests: XCTestCase {
    private struct CustomRequest: VeritransAPIRequest {
        typealias Response = VeritransToken
        let baseURL: URL
        let method = HTTPMethod.get
        let path = ""
    }

    private let connectionLost = NSError(domain: "CBErrorDomain", code: 7, userInfo: [
        NSLocalizedDescriptionKey: "The specified device has disconnected from us.",
    ])

    // Typed as Error because apps read the description through the existential, which only
    // finds errorDescription when the LocalizedError conformance is really there.
    private func assertDescription(_ error: Error, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(error.localizedDescription, expected, file: file, line: line)
    }

    private func assertDescription(responseError error: Error, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        assertDescription(error, expected, file: file, line: line)
        assertDescription(PokepayError.responseError(error), expected, file: file, line: line)
    }

    private func assertDescription(bleError error: BLEError, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        assertDescription(error, expected, file: file, line: line)
        assertDescription(PokepayError.bleError(error), expected, file: file, line: line)
    }

    /// Runs a response through the same parsing as `send`, to get the error the SDK really produces.
    private func errorFromResponse<T: APIKit.Request>(to request: T, statusCode: Int, body: String) throws -> Error {
        let response = try XCTUnwrap(HTTPURLResponse(url: request.baseURL, statusCode: statusCode, httpVersion: nil, headerFields: nil))
        var thrown: Error?
        XCTAssertThrowsError(try request.parse(data: Data(body.utf8), urlResponse: response)) { thrown = $0 }
        return try XCTUnwrap(thrown)
    }

    // MARK: - Bank API

    func testBankAPIErrorsReturnServerMessage() throws {
        let body = #"{"type":"account_not_found","message":"口座が見つかりません"}"#
        let request = BankAPI.Terminal.Get()
        for statusCode in [404, 503, 302] {
            let error = try errorFromResponse(to: request, statusCode: statusCode, body: body)
            assertDescription(responseError: error, "口座が見つかりません")
        }
        assertDescription(responseError: BankAPIError(object: Data(body.utf8)), "口座が見つかりません")
    }

    func testBankAPIErrorsWithEmptyMessage() throws {
        let body = #"{"type":"unknown","message":""}"#
        let error = try errorFromResponse(to: BankAPI.Terminal.Get(), statusCode: 400, body: body)
        assertDescription(responseError: error, "The server returned an error (HTTP 400).")

        let apiError = try JSONDecoder().decode(APIError.self, from: Data(body.utf8))
        assertDescription(responseError: BankAPIError.unknownError(nil, apiError), "The server returned an error.")
        assertDescription(responseError: BankAPIError.unknownError(0, apiError), "The server returned an error.")
    }

    // MARK: - OAuth

    func testOAuthAPIErrorsReturnServerError() throws {
        let body = #"{"error":"invalid_grant"}"#
        let request = OAuthAPI.Token.RefreshAccessToken(refreshToken: "", clientId: "", clientSecret: "")
        for statusCode in [400, 500, 302] {
            let error = try errorFromResponse(to: request, statusCode: statusCode, body: body)
            assertDescription(responseError: error, "invalid_grant")
        }
        let empty = try errorFromResponse(to: request, statusCode: 401, body: #"{"error":""}"#)
        assertDescription(responseError: empty, "The server returned an error (HTTP 401).")
    }

    // MARK: - Veritrans

    func testVeritransAPIErrorsReturnServerMessage() throws {
        let request = VeritransAPI.Token.GetVeritransToken(cardNumber: "", cardExpiryDate: "", securityCode: "", tokenApiKey: "", cardholderName: "")
        let body = #"{"status":"failure","code":"some_code","message":"Card expire is invalid."}"#
        for statusCode in [400, 500, 302] {
            let error = try errorFromResponse(to: request, statusCode: statusCode, body: body)
            assertDescription(responseError: error, "Card expire is invalid.")
        }
        let empty = try errorFromResponse(to: request, statusCode: 400, body: #"{"status":"failure","code":"some_code","message":""}"#)
        assertDescription(responseError: empty, "The server returned an error (HTTP 400).")
    }

    // MARK: - Unreadable responses

    func testUnreadableResponsesUseDecodingErrorDescription() throws {
        let html = "<html>502 Bad Gateway</html>"
        let bank = BankAPI.Terminal.Get()
        let errors = [
            try errorFromResponse(to: bank, statusCode: 502, body: html),
            try errorFromResponse(to: OAuthAPI.Token.RefreshAccessToken(refreshToken: "", clientId: "", clientSecret: ""), statusCode: 502, body: html),
            try errorFromResponse(to: CustomRequest(baseURL: URL(string: "https://example.com")!), statusCode: 502, body: html),
            try errorFromResponse(to: bank, statusCode: 200, body: html),
        ]
        guard case BankAPIError.invalidJSON = errors[0], case OAuthAPIError.invalidJSON = errors[1],
              case VeritransAPIError.invalidJSON = errors[2], errors[3] is DecodingError else {
            return XCTFail("Unexpected errors: \(errors)")
        }
        // Foundation localizes this text, so compare with its own instead of an English literal.
        let expected = CocoaError(.coderReadCorrupt).localizedDescription
        for error in errors {
            assertDescription(responseError: error, expected)
        }
    }

    func testInvalidJwtResult() {
        let result = JwtResult(data: "not a jwt", error: nil)
        XCTAssertThrowsError(try result.parseAsUserTransaction()) { error in
            assertDescription(responseError: error, "The server's response could not be read: invalid jwt token.")
        }
    }

    // MARK: - Connection and request errors

    func testConnectionErrorKeepsURLSessionText() {
        let expectation = self.expectation(description: "connection refused")
        // Nothing listens on port 1, so URLSession fails for real without leaving the machine.
        Pokepay.VeritransClient().send(CustomRequest(baseURL: URL(string: "https://127.0.0.1:1")!)) { result in
            defer { expectation.fulfill() }
            guard case .failure(let error) = result, case .connectionError(let inner as NSError) = error else {
                return XCTFail("Unexpected result: \(result)")
            }
            XCTAssertEqual(inner.domain, NSURLErrorDomain)
            XCTAssertNotNil(inner.userInfo[NSLocalizedDescriptionKey])
            self.assertDescription(error, inner.localizedDescription)
        }
        waitForExpectations(timeout: 10)
    }

    func testAPIKitErrors() {
        let url = URL(string: "https://example.com")!
        assertDescription(PokepayError.requestError(RequestError.invalidBaseURL(url)), "The request could not be created.")
        assertDescription(PokepayError.responseError(ResponseError.unacceptableStatusCode(404)), "The server returned an error (HTTP 404).")
        assertDescription(PokepayError.responseError(ResponseError.nonHTTPURLResponse(nil)), "The server returned an unexpected response.")
    }

    func testOtherRequestErrorKeepsItsOwnText() {
        XCTAssertThrowsError(try BankAPI.Bill.Create(amount: .nan).buildURLRequest()) { error in
            assertDescription(PokepayError.requestError(error), error.localizedDescription)
            XCTAssertFalse(error.localizedDescription.contains("3840"))
        }
    }

    // MARK: - Token and Bluetooth

    func testInvalidToken() {
        Pokepay.Client(accessToken: "").getTokenInfo("not a token") { result in
            guard case .failure(let error) = result else {
                return XCTFail("Unexpected result: \(result)")
            }
            self.assertDescription(error, "The token is not in a recognized Pokepay format.")
        }
    }

    func testBLEErrors() {
        assertDescription(bleError: .peripheralIsGone, "The Bluetooth connection to the device was lost.")
        assertDescription(bleError: .poweredOff, "Bluetooth is turned off.")
        assertDescription(bleError: .notSupported, "This device does not support Bluetooth Low Energy.")
        assertDescription(bleError: .discoveringError(connectionLost),
                          "Could not connect to the Bluetooth device. The specified device has disconnected from us.")
        assertDescription(bleError: .readingError(connectionLost),
                          "Could not read from the Bluetooth device. The specified device has disconnected from us.")
        assertDescription(bleError: .writingError(connectionLost),
                          "Could not write to the Bluetooth device. The specified device has disconnected from us.")
    }

    func testBLECypherErrorsDoNotExposeKey() {
        let error = Cypher.AESError.otherFailed("Encrypt sharedkey failed", "0123456789ABCDEF")
        assertDescription(bleError: .dataEncryptionError(error), "The data to send over Bluetooth could not be encrypted.")
        assertDescription(bleError: .dataDecryptionError(error), "The data received over Bluetooth could not be decrypted.")
    }
}
