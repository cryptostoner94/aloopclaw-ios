import Foundation

enum APIError: LocalizedError, Equatable {
    case unauthorized
    case offline
    case timedOut
    case cancelled
    case server(String)
    case badResponse
    case decoding

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "Your session expired. Sign in again to continue."
        case .offline: return "You're offline. Check your connection and try again."
        case .timedOut: return "The request took too long. Check your connection and try again."
        case .cancelled: return "The request was cancelled."
        case .server(let message): return message
        case .badResponse: return "AloopClaw returned an unexpected response. Please try again."
        case .decoding: return "AloopClaw sent data the app couldn't read. Please try again."
        }
    }

    static func describe(_ error: Error) -> String {
        if let api = error as? APIError { return api.errorDescription ?? "Something went wrong." }
        if let localized = error as? LocalizedError, let message = localized.errorDescription { return message }
        return error.localizedDescription
    }
}

private struct APIErrorEnvelope: Codable {
    struct Body: Codable {
        let code: String?
        let message: String
    }
    let error: Body
}

final class APIClient {
    static let shared = APIClient()

    let baseURL: URL
    private let session: URLSession

    init() {
        let configured = Bundle.main.object(forInfoDictionaryKey: "ALOOP_BACKEND_URL") as? String
        let raw = (configured?.isEmpty == false ? configured! : "https://aloopclaw-api.vercel.app")
        baseURL = URL(string: raw) ?? URL(string: "https://aloopclaw-api.vercel.app")!

        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
    }

    func get<T: Decodable>(_ path: String, timeout: TimeInterval = 30) async throws -> T {
        try await decoded("GET", path, body: nil, timeout: timeout)
    }

    func post<T: Decodable, B: Encodable>(_ path: String, body: B, timeout: TimeInterval = 30) async throws -> T {
        let data: Data
        do { data = try JSONEncoder().encode(body) }
        catch { throw APIError.decoding }
        return try await decoded("POST", path, body: data, timeout: timeout)
    }

    func post<T: Decodable>(_ path: String, timeout: TimeInterval = 30) async throws -> T {
        try await decoded("POST", path, body: Data("{}".utf8), timeout: timeout)
    }

    @discardableResult
    func send(_ method: String, _ path: String, timeout: TimeInterval = 30) async throws -> Data {
        try await raw(method, path, body: nil, timeout: timeout)
    }

    private func decoded<T: Decodable>(_ method: String, _ path: String, body: Data?, timeout: TimeInterval) async throws -> T {
        let data = try await raw(method, path, body: body, timeout: timeout)
        do { return try JSONCoding.decoder.decode(T.self, from: data) }
        catch { throw APIError.decoding }
    }

    @discardableResult
    private func raw(_ method: String, _ path: String, body: Data?, timeout: TimeInterval) async throws -> Data {
        guard let url = URL(string: baseURL.absoluteString + path) else { throw APIError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
                 .cannotFindHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff:
                throw APIError.offline
            case .timedOut:
                throw APIError.timedOut
            case .cancelled:
                throw APIError.cancelled
            default:
                throw APIError.server(urlError.localizedDescription)
            }
        } catch is CancellationError {
            throw APIError.cancelled
        }

        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }

        if (200..<300).contains(http.statusCode) { return data }
        if http.statusCode == 401 { throw APIError.unauthorized }

        if let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data) {
            throw APIError.server(envelope.error.message)
        }
        if http.statusCode == 404 {
            throw APIError.server("That item no longer exists. Refresh and try again.")
        }
        throw APIError.server("AloopClaw is having trouble (HTTP \(http.statusCode)). Please try again.")
    }
}

enum JSONCoding {
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = fractional.date(from: value) ?? plain.date(from: value) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported date: \(value)")
        }
        return decoder
    }()

    private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}

enum Formatters {
    static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    static func ago(_ date: Date?) -> String {
        guard let date else { return "—" }
        return relative.localizedString(for: date, relativeTo: Date())
    }

    static func clock(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }

    static func countdown(_ seconds: Int) -> String {
        if seconds <= 0 { return "Expired" }
        let minutes = seconds / 60
        let remainder = seconds % 60
        if minutes >= 60 {
            return "\(minutes / 60)h \(minutes % 60)m left"
        }
        return "\(minutes)m \(remainder)s left"
    }
}
