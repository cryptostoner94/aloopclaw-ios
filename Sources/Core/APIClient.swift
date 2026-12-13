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

// MARK: - Streaming

enum StreamEvent: Equatable {
    case hello(runId: String, cursor: Int, state: String)
    case runEvent(RunEvent)
    case runState(state: String, actualMicro: Int)
    case done
    case error(String)
}

// MARK: - API Client

final class APIClient {
    static let shared = APIClient()

    let baseURL: URL
    private let session: URLSession

    let streamingSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 300
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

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

    // MARK: - Task / Run (chat-backed)

    struct TaskRequest: Encodable {
        let agentId: String
        let title: String
        let instructions: String
        let bulkContext: String
        let requireApproval: Bool
        let templateId: String?
        let model: String?
    }

    struct TaskResponse: Decodable {
        let run: Run
        let replayed: Bool
        let idempotencyKey: String
    }

    func createTask(_ body: TaskRequest, timeout: TimeInterval = 30) async throws -> TaskResponse {
        try await self.post("/api/tasks", body: body, timeout: timeout)
    }

    func cancelRun(_ runId: String, timeout: TimeInterval = 30) async throws -> Run {
        struct CancelResponse: Decodable { let run: Run }
        return try await self.post("/api/runs/\(runId)/cancel", body: Data("{}".utf8), timeout: timeout)
    }

    func retryRun(_ runId: String, timeout: TimeInterval = 30) async throws -> Run {
        struct RetryResponse: Decodable { let run: Run }
        return try await self.post("/api/runs/\(runId)/retry", body: Data("{}".utf8), timeout: timeout)
    }

    // MARK: - Teammates CRUD

    struct PatchTeammateRequest: Encodable {
        let name: String?
        let category: String?
        let permission: String?
        let instructions: String?
        let monthlyCapUsd: Double?
        let browserTool: Bool?
        let sshTool: Bool?
        let skills: [String]?
    }

    func patchTeammate(_ id: String, body: PatchTeammateRequest, timeout: TimeInterval = 30) async throws -> Teammate {
        return try await self.post("/api/teammates/\(id)", body: body, timeout: timeout)
    }

    func deleteTeammate(_ id: String, timeout: TimeInterval = 30) async throws {
        _ = try await self.send("DELETE", "/api/teammates/\(id)", timeout: timeout)
    }

    // MARK: - Memory

    struct MemoryWriteRequest: Encodable {
        let text: String
        let kind: String
        let agentId: String?
    }

    func getMemory(agentId: String? = nil, limit: Int = 100) async throws -> [MemoryItem] {
        var path = "/api/memory?limit=\(limit)"
        if let agentId { path += "&agentId=\(agentId)" }
        struct MemoryEnvelopeResp: Decodable { let memories: [MemoryItem] }
        let envelope: MemoryEnvelopeResp = try await self.get(path)
        return envelope.memories
    }

    func postMemory(text: String, kind: String = "note", agentId: String? = nil) async throws -> MemoryItem {
        struct MemoryItemResp: Decodable { let item: MemoryItem }
        let envelope: MemoryItemResp = try await self.post("/api/memory", body: MemoryWriteRequest(text: text, kind: kind, agentId: agentId))
        return envelope.item
    }

    func deleteMemory(id: String, timeout: TimeInterval = 30) async throws {
        _ = try await self.send("DELETE", "/api/memory?id=\(id)", timeout: timeout)
    }

    // MARK: - Connectors

    struct ConnectorActionRequest: Encodable {
        let provider: String
        let secret: String
        let meta: [String: String]?
        let action: String
    }

    struct ConnectorActionResp: Decodable {
        let provider: String
        let connected: Bool
    }

    func getConnectors() async throws -> [Connector] {
        struct ConnectorsResp: Decodable { let connectors: [Connector] }
        let envelope: ConnectorsResp = try await self.get("/api/connectors")
        return envelope.connectors
    }

    func postConnectors(provider: String, secret: String, meta: [String: String]? = nil, action: String = "connect") async throws -> ConnectorActionResp {
        return try await self.post("/api/connectors", body: ConnectorActionRequest(provider: provider, secret: secret, meta: meta, action: action))
    }

    // MARK: - Templates

    func getTemplates() async throws -> [Template] {
        struct TemplatesResp: Decodable { let templates: [Template] }
        let envelope: TemplatesResp = try await self.get("/api/templates")
        return envelope.templates
    }

    // MARK: - Plans

    func getPlans() async throws -> [Plan] {
        struct PlansResp: Decodable { let plans: [Plan] }
        let envelope: PlansResp = try await self.get("/api/plans")
        return envelope.plans
    }

    // MARK: - Terminal

    func postTerminal(command: String, cwd: String? = nil, timeoutMs: Int? = nil) async throws -> TerminalResult {
        return try await self.post("/api/terminal", body: TerminalRequest(command: command, cwd: cwd, timeoutMs: timeoutMs))
    }

    func getTerminal() async throws -> TerminalResult {
        struct TerminalResp: Decodable { let cwd: String; let bins: [String]; let files: [String] }
        let _: TerminalResp = try await self.get("/api/terminal")
        return TerminalResult(command: "", cwd: "", stdout: "", stderr: "", exitCode: 0, durationMs: 0)
    }

    // MARK: - Health

    func getHealth() async throws -> HealthResponse {
        return try await self.get("/api/health")
    }

    // MARK: - File upload

    struct UploadedFile: Decodable {
        let url: String
        let name: String
        let size: Int
        let kind: String
    }

    func uploadFile(url: URL, fieldName: String = "file", fileName: String, mimeType: String, timeout: TimeInterval = 120) async throws -> UploadedFile {
        let boundary = "AloopClawBoundary-\(UUID().uuidString)"
        var request = URLRequest(url: URL(string: baseURL.absoluteString + "/api/upload")!)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = timeout

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(fileName)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(try Data(contentsOf: url))
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        if http.statusCode == 401 { throw APIError.unauthorized }
        if !(200..<300).contains(http.statusCode) {
            if let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data) {
                throw APIError.server(envelope.error.message)
            }
            throw APIError.server("HTTP \(http.statusCode)")
        }
        return try JSONCoding.decoder.decode(UploadedFile.self, from: data)
    }

    // MARK: - Private

    @discardableResult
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

private struct APIErrorEnvelope: Codable {
    struct Body: Codable {
        let code: String?
        let message: String
    }
    let error: Body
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