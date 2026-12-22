import Foundation

public enum OAuthAPIError: Error {
    case invalidJSON(Swift.Error)
    case unknownError(Int?, OAuthError)
    case clientError(Int, OAuthError)
    case serverError(Int, OAuthError)

    init(statusCode: Int? = nil, object: Data) {
        do {
            let error = try JSONDecoder().decode(OAuthError.self, from: object)
            guard let code = statusCode else {
                self = .unknownError(statusCode, error)
                return
            }
            if ((400..<500).contains(code)) {
                 self = .clientError(code, error)
            }else if ((500..<600).contains(code)) {
                  self = .serverError(code, error)
            }else {
                  self = .unknownError(code, error)
            }
        } catch let decodeError {
             self = .invalidJSON(decodeError)
             return
        }
    }
}

extension OAuthAPIError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidJSON(let error):
            return error.localizedDescription
        case .unknownError(let statusCode, let error):
            return serverErrorDescription(message: error.error, statusCode: statusCode)
        case .clientError(let statusCode, let error), .serverError(let statusCode, let error):
            return serverErrorDescription(message: error.error, statusCode: statusCode)
        }
    }
}
