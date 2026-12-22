import Foundation

public struct APIError: Codable {
    public let type: String
    public let message: String
    public let errors: DynamicErrors?
}

public enum DynamicErrors: Codable {
    case empty
    case string(String)
    case invalid([String])
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        
        if let stringResult = try? container.decode(String.self) {
            self = .string(stringResult)
        } else if let invalidErrs = try? container.decode(InvalidParametersError.self) {
            self = .invalid(invalidErrs.invalid)
        } else {
            self = .empty
        }
    }
    
}

public struct InvalidParametersError: Codable {
    public let invalid: [String]
}

public struct OAuthError: Codable {
    public let error: String
}

public struct VeritransError: Codable {
    public let status: String
    public let code: String
    public let message: String
}

func serverErrorDescription(message: String, statusCode: Int?) -> String {
    guard message.isEmpty else { return message }
    // bleScanToken passes 0 for errors that arrive in a JWT instead of as an HTTP error.
    guard let statusCode = statusCode, statusCode != 0 else { return "The server returned an error." }
    return "The server returned an error (HTTP \(statusCode))."
}
