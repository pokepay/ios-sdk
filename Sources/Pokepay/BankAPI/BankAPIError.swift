import Foundation

public enum BankAPIError: Error {
    case invalidJSON(Swift.Error)
    case unknownError(Int?, APIError)
    case clientError(Int, APIError)
    case serverError(Int, APIError)

    init(statusCode: Int? = nil, object: Data) {
        do {
            let error = try JSONDecoder().decode(APIError.self, from: object)
            guard let code = statusCode else {
                self = .unknownError(statusCode, error)
                return
            }
            if ((400..<500).contains(code)) {
                self = .clientError(code, error)
            }
            else if ((500..<600).contains(code)) {
                self = .serverError(code, error)
            }
            else {
                self = .unknownError(code, error)
            }
        } catch let decodeError {
            self = .invalidJSON(decodeError)
            return
        }
    }
}

extension BankAPIError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidJSON(let error):
            return error.localizedDescription
        case .unknownError(let statusCode, let error):
            return serverErrorDescription(message: error.message, statusCode: statusCode)
        case .clientError(let statusCode, let error), .serverError(let statusCode, let error):
            return serverErrorDescription(message: error.message, statusCode: statusCode)
        }
    }
}
