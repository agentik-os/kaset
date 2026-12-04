import Foundation

public enum OllamaClientError: Error, LocalizedError, Equatable {
    case badURL
    case http(status: Int, message: String?)
    case unreachable(String)

    public var errorDescription: String? {
        switch self {
        case .badURL:
            "Invalid Ollama address."
        case let .http(status, message):
            message.map { "Ollama: \($0)" } ?? "Ollama answered with HTTP \(status)."
        case let .unreachable(reason):
            "Ollama isn't reachable: \(reason)"
        }
    }
}

public final class OllamaClient: Sendable {
    public static let defaultBaseURL = "http://127.0.0.1:11434"
    public static let requestTimeout: TimeInterval = 300

    private let baseURL: String
    private let session: URLSession

    var baseURLString: String {
        self.baseURL
    }

    var urlSession: URLSession {
        self.session
    }

    public init(baseURL: String = OllamaClient.defaultBaseURL, session: URLSession = .shared) {
        self.baseURL = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        self.session = session
    }

    public func version() async throws -> String {
        let data = try await self.send(path: "/api/version", body: nil, timeout: 5)
        return try JSONDecoder().decode(OllamaVersion.self, from: data).version
    }

    public func tags() async throws -> OllamaTags {
        let data = try await self.send(path: "/api/tags", body: nil, timeout: 10)
        return try JSONDecoder().decode(OllamaTags.self, from: data)
    }

    public func chat(_ request: OllamaChatRequest) async throws -> OllamaChatResponse {
        let body = try JSONEncoder().encode(request)
        let data = try await self.send(path: "/api/chat", body: body, timeout: Self.requestTimeout)
        return try JSONDecoder().decode(OllamaChatResponse.self, from: data)
    }

    private func send(path: String, body: Data?, timeout: TimeInterval) async throws -> Data {
        guard let url = URL(string: self.baseURL + path) else { throw OllamaClientError.badURL }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await self.session.data(for: request)
        } catch let error as URLError where error.code != .cancelled {
            throw OllamaClientError.unreachable(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { return data }
        guard (200 ..< 300).contains(http.statusCode) else {
            let message = try? JSONDecoder().decode(OllamaErrorBody.self, from: data).error
            throw OllamaClientError.http(status: http.statusCode, message: message)
        }
        return data
    }
}
