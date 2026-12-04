import Foundation

public enum OllamaSetupState: Equatable, Sendable {
    case ollamaMissing
    case ollamaStopped
    case qwenMissing(otherModel: String?)
    case ready(model: String)

    public static let qwenInstallModel = "qwen3.8:27b"
    public static let downloadURL = "https://ollama.com/download"

    public static func resolve(reachable: Bool, appInstalled: Bool, tags: OllamaTags?, selectedModel: String?) -> Self {
        guard reachable, let tags else {
            return appInstalled ? .ollamaStopped : .ollamaMissing
        }
        let names = Self.chatModels(in: tags)
        if let selectedModel, !selectedModel.isEmpty, names.contains(selectedModel) {
            let hasQwen = Self.isQwen(selectedModel) || Self.qwenModel(in: tags) != nil
            return hasQwen ? .ready(model: selectedModel) : .qwenMissing(otherModel: selectedModel)
        }
        return Self.qwenOrOther(tags)
    }

    public static func qwenModel(in tags: OllamaTags) -> String? {
        if let model = OllamaWire.defaultModel(from: tags), Self.isQwen(model) {
            return model
        }
        return Self.chatModels(in: tags).sorted(by: >).first(where: Self.isQwen)
    }

    public static func isChatModel(_ model: OllamaTags.Model) -> Bool {
        if let capabilities = model.capabilities {
            return capabilities.contains("completion")
        }
        return !model.name.lowercased().contains("embed")
    }

    static func chatModels(in tags: OllamaTags) -> [String] {
        tags.models.filter(Self.isChatModel).map(\.name)
    }

    public static func isQwen(_ name: String) -> Bool {
        name.lowercased().contains("qwen")
    }

    public var featureModel: String? {
        switch self {
        case let .ready(model): model
        case let .qwenMissing(otherModel): otherModel
        case .ollamaMissing, .ollamaStopped: nil
        }
    }

    public var offersQwenInstall: Bool {
        if case .qwenMissing = self {
            return true
        }
        return false
    }

    private static func qwenOrOther(_ tags: OllamaTags) -> Self {
        if let qwen = Self.qwenModel(in: tags) {
            return .ready(model: qwen)
        }
        return .qwenMissing(otherModel: OllamaWire.defaultModel(from: tags) ?? Self.chatModels(in: tags).first)
    }
}

public struct OllamaPullProgress: Codable, Hashable, Sendable {
    public var status: String
    public var digest: String?
    public var total: Int64?
    public var completed: Int64?
    public var error: String?

    public init(status: String, digest: String? = nil, total: Int64? = nil, completed: Int64? = nil, error: String? = nil) {
        self.status = status
        self.digest = digest
        self.total = total
        self.completed = completed
        self.error = error
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(String.self, forKey: .status) ?? ""
        self.digest = try container.decodeIfPresent(String.self, forKey: .digest)
        self.total = try container.decodeIfPresent(Int64.self, forKey: .total)
        self.completed = try container.decodeIfPresent(Int64.self, forKey: .completed)
        self.error = try container.decodeIfPresent(String.self, forKey: .error)
    }

    public static func parse(line: String) -> Self? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try? JSONDecoder().decode(Self.self, from: Data(trimmed.utf8))
    }

    public var fraction: Double? {
        guard let total, total > 0, let completed else { return nil }
        return min(max(Double(completed) / Double(total), 0), 1)
    }

    public var isSuccess: Bool {
        self.status == "success"
    }

    private enum CodingKeys: String, CodingKey {
        case status
        case digest
        case total
        case completed
        case error
    }
}

struct OllamaPullRequest: Codable, Hashable, Sendable {
    var model: String
    var stream: Bool
}

extension OllamaClient {
    public func generateJSON(model: String, system: String, prompt: String) async throws -> String {
        let request = OllamaChatRequest(
            model: model,
            messages: [.system(system), .user(prompt)],
            tools: [],
            format: "json"
        )
        return try await self.chat(request).message.content
    }

    public func pull(model: String) -> AsyncThrowingStream<OllamaPullProgress, any Error> {
        let (stream, continuation) = AsyncThrowingStream<OllamaPullProgress, any Error>.makeStream()
        let task = Task {
            do {
                for try await progress in try await self.pullLines(model: model) {
                    if let error = progress.error {
                        throw OllamaClientError.http(status: 500, message: error)
                    }
                    continuation.yield(progress)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in
            task.cancel()
        }
        return stream
    }

    private func pullLines(model: String) async throws -> AsyncCompactMapSequence<AsyncLineSequence<URLSession.AsyncBytes>, OllamaPullProgress> {
        guard let url = URL(string: self.baseURLString + "/api/pull") else { throw OllamaClientError.badURL }
        var request = URLRequest(url: url, timeoutInterval: 3600)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(OllamaPullRequest(model: model, stream: true))
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await self.urlSession.bytes(for: request)
        } catch let error as URLError where error.code != .cancelled {
            throw OllamaClientError.unreachable(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            throw OllamaClientError.http(status: http.statusCode, message: nil)
        }
        return bytes.lines.compactMap { OllamaPullProgress.parse(line: $0) }
    }
}
