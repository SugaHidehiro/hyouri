import Foundation

public protocol GeminiTransport: Sendable {
    func send(_ request: URLRequest) async throws -> GeminiHTTPResponse
}

public struct GeminiHTTPResponse: Sendable {
    public let data: Data
    public let statusCode: Int

    public init(data: Data, statusCode: Int) {
        self.data = data
        self.statusCode = statusCode
    }
}

public struct URLSessionGeminiTransport: GeminiTransport {
    private let session: URLSession

    public init() {
        session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    }

    public func send(_ request: URLRequest) async throws -> GeminiHTTPResponse {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw GeminiError.invalidResponse }
        return GeminiHTTPResponse(data: data, statusCode: response.statusCode)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? { nil }
    }
}

public struct GeminiModel: Identifiable, Equatable, Sendable {
    public let name: String
    public let displayName: String
    public var id: String { name }

    public init(name: String, displayName: String) {
        self.name = name
        self.displayName = displayName
    }
}

public enum GeminiError: LocalizedError, Equatable, Sendable {
    case missingAPIKey, invalidModel, noModels, invalidResponse, connection
    case http(Int)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey: "設定で Gemini APIキーを入力してください。"
        case .invalidModel: "設定でモデルを選んでください。"
        case .noModels: "文章を生成できるモデルが見つかりませんでした。"
        case .invalidResponse: "Gemini API の応答を読み取れませんでした。"
        case .connection: "Gemini API に接続できませんでした。"
        case let .http(status):
            "Gemini API エラー（\(status)）。\(Self.suggestion(for: status))"
        }
    }

    private static func suggestion(for status: Int) -> String {
        switch status {
        case 400: "APIキーとモデルを確認してください。"
        case 401: "APIキーを確認してください。"
        case 403: "APIキーと利用権限を確認してください。"
        case 404: "設定でモデルを再取得してください。"
        case 429: "時間をおいてからもう一度お試しください。"
        default: "もう一度お試しください。"
        }
    }
}

public struct GeminiClient: Sendable {
    private let transport: any GeminiTransport
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(
        transport: any GeminiTransport = URLSessionGeminiTransport(),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.transport = transport
        self.sleep = sleep
    }

    public func loadModels(apiKey: String) async throws -> [GeminiModel] {
        var models: [GeminiModel] = []
        var indexes: [String: Int] = [:]
        var tokens: Set<String> = []
        var pageToken: String?

        repeat {
            try Task.checkCancellation()
            var request = try request(path: "/models", apiKey: apiKey, pageToken: pageToken)
            request.httpMethod = "GET"
            let page = try await decode(ModelPage.self, from: request)
            for model in page.models ?? [] {
                guard let name = model.name, Self.isValidModelName(name),
                      model.supportedGenerationMethods?.contains("generateContent") == true else { continue }
                let displayName = model.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? name
                let available = GeminiModel(name: name, displayName: displayName)
                if let index = indexes[name] {
                    models[index] = available
                } else {
                    indexes[name] = models.count
                    models.append(available)
                }
            }
            pageToken = page.nextPageToken.flatMap { $0.isEmpty ? nil : $0 }
            if let pageToken, !tokens.insert(pageToken).inserted { throw GeminiError.invalidResponse }
        } while pageToken != nil
        guard !models.isEmpty else { throw GeminiError.noModels }
        return models
    }

    public static func preferredModel(in models: [GeminiModel], saved: String?) -> GeminiModel? {
        models.first { $0.name == saved }
            ?? models.first { $0.name.contains("flash-lite") }
            ?? models.first { $0.name.contains("flash") }
            ?? models.first
    }

    public func generateWithFallback(
        original: String, level: Level, primary: String, models: [GeminiModel], apiKey: String, recent: [String] = []
    ) async throws -> ReplyPayload {
        guard Self.isValidModelName(primary) else { throw GeminiError.invalidModel }
        let body = try JSONEncoder().encode(GenerationRequest(prompt: DiaryLogic.buildPrompt(original, level: level, recent: recent)))
        let fallback = models.map(\.name).filter {
            let name = $0.lowercased()
            return $0 != primary && Self.isValidModelName($0) && name.contains("flash")
                && !["image", "tts", "audio", "live", "embed", "thinking"].contains(where: name.contains)
        }
        var lastError: GeminiError = .invalidModel
        for model in [primary] + fallback.prefix(3) {
            var request = try request(path: "/\(model):generateContent", apiKey: apiKey)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
            for delay in [Duration.seconds(1), .milliseconds(2500)] {
                try Task.checkCancellation()
                do {
                    let response = try await decode(GenerationResponse.self, from: request)
                    let parts = response.candidates?.first?.content?.parts ?? []
                    let text = parts.filter { $0.thought != true }.compactMap(\.text).joined()
                    return try DiaryLogic.parseResponse(text)
                } catch let GeminiError.http(status) {
                    lastError = .http(status)
                    if status == 404 && model != primary { break }
                    guard [429, 500, 503, 504].contains(status) else { throw lastError }
                    try await sleep(delay)
                }
            }
        }
        throw lastError
    }

    private func request(path: String, apiKey: String, pageToken: String? = nil) throws -> URLRequest {
        guard !apiKey.isEmpty else { throw GeminiError.missingAPIKey }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "generativelanguage.googleapis.com"
        components.path = "/v1beta" + path
        if let pageToken {
            // URLSearchParams のフォーム解釈で + が空白になるのを避ける。
            components.queryItems = [URLQueryItem(name: "pageToken", value: pageToken)]
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components.url else { throw GeminiError.invalidModel }
        var request = URLRequest(url: url)
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        return request
    }

    private func decode<T: Decodable>(_ type: T.Type, from request: URLRequest) async throws -> T {
        let response: GeminiHTTPResponse
        do {
            response = try await transport.send(request)
        } catch {
            try Task.checkCancellation()
            throw GeminiError.connection
        }
        guard (200..<300).contains(response.statusCode) else { throw GeminiError.http(response.statusCode) }
        guard let value = try? JSONDecoder().decode(type, from: response.data) else {
            throw GeminiError.invalidResponse
        }
        return value
    }

    private static func isValidModelName(_ name: String) -> Bool {
        name.range(of: #"\Amodels/[A-Za-z0-9_.-]+\z"#, options: .regularExpression) != nil
    }
}

private struct ModelPage: Decodable {
    struct Model: Decodable {
        let name: String?
        let displayName: String?
        let supportedGenerationMethods: [String]?
    }

    let models: [Model]?
    let nextPageToken: String?
}

private struct GenerationRequest: Encodable {
    struct Content: Encodable {
        struct Part: Encodable { let text: String }
        let parts: [Part]
    }

    struct Config: Encodable { let responseMimeType = "application/json" }

    let contents: [Content]
    let generationConfig = Config()

    init(prompt: String) {
        contents = [Content(parts: [.init(text: prompt)])]
    }
}

private struct GenerationResponse: Decodable {
    struct Candidate: Decodable {
        struct Content: Decodable {
            struct Part: Decodable {
                let text: String?
                let thought: Bool?
            }
            let parts: [Part]?
        }
        let content: Content?
    }

    let candidates: [Candidate]?
}
