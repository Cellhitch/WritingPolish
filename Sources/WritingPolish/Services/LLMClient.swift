import Foundation
import OSLog

struct LLMClient {
    private static let logger = Logger(subsystem: "com.hitch.WritingPolish", category: "llm")

    private let endpoint: URL
    private let model: String
    private let apiKey: String
    private let profileName: String
    private let isUsageLoggingEnabled: Bool
    private let promptOne: String
    private let promptTwo: String
    private let defaultCustomPrompt: String

    init(settings: AppSettings) {
        endpoint = Self.normalizedChatCompletionsURL(
            from: settings.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        )
            ?? URL(string: "https://api.openai.com/v1/chat/completions")!
        model = settings.model.trimmingCharacters(in: .whitespacesAndNewlines)
        apiKey = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        profileName = settings.activeProfileName
        isUsageLoggingEnabled = settings.isUsageLoggingEnabled
        promptOne = settings.resolvedPromptOne
        promptTwo = settings.resolvedPromptTwo
        defaultCustomPrompt = settings.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func improve(text: String, customPrompt: String? = nil) async throws -> [String] {
        guard !apiKey.isEmpty else {
            throw LLMError.missingAPIKey
        }

        guard !model.isEmpty else {
            throw LLMError.missingModel
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let isDeepSeek = endpoint.host?.contains("deepseek.com") == true
        let maxTokens = Self.maxCompletionTokens(forInputCharacterCount: text.count)

        let body = ChatCompletionRequest(
            model: model,
            temperature: 0.35,
            maxTokens: maxTokens,
            responseFormat: .init(type: "json_object"),
            thinking: isDeepSeek ? .init(type: "disabled") : nil,
            messages: [
                .init(
                    role: "system",
                    content: customPrompt == nil ? systemPrompt : customSystemPrompt
                ),
                .init(
                    role: "user",
                    content: customPrompt.map { "Additional instruction:\n\($0)\n\nInput text:\n\(text)" } ?? "Selected text:\n\(text)"
                )
            ]
        )

        request.httpBody = try JSONEncoder().encode(body)

        Self.logger.info("LLM request start endpoint=\(self.endpoint.absoluteString, privacy: .public) model=\(self.model, privacy: .public) text_len=\(text.count) max_tokens=\(maxTokens)")

        let session = Self.urlSession()
        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            Self.logger.error("LLM invalid response (non-HTTP)")
            throw LLMError.invalidResponse
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "No response body."
            Self.logger.error("LLM HTTP error status=\(httpResponse.statusCode) body_len=\(data.count)")
            throw LLMError.httpStatus(httpResponse.statusCode, message.prefix(600).description)
        }

        Self.logger.info("LLM response ok status=\(httpResponse.statusCode) body_len=\(data.count)")

        let completion = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        if isUsageLoggingEnabled {
            UsageLogger.record(
                profile: profileName,
                model: model,
                action: customPrompt == nil ? "improve" : "custom",
                inputChars: text.count,
                promptTokens: completion.usage?.promptTokens,
                completionTokens: completion.usage?.completionTokens,
                totalTokens: completion.usage?.totalTokens
            )
        }
        guard let content = completion.choices.first?.message.content else {
            Self.logger.error("LLM empty content choices=\(completion.choices.count)")
            throw LLMError.emptyResponse
        }

        let suggestions = try parseSuggestions(from: content)
        guard suggestions.count >= 2 else {
            Self.logger.error("LLM parsed <2 suggestions parsed=\(suggestions.count)")
            throw LLMError.emptyResponse
        }

        return Array(suggestions.prefix(2))
    }

    func runPrompt(text: String, prompt: String) async throws -> String {
        guard !apiKey.isEmpty else {
            throw LLMError.missingAPIKey
        }

        guard !model.isEmpty else {
            throw LLMError.missingModel
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let isDeepSeek = endpoint.host?.contains("deepseek.com") == true
        let maxTokens = max(1_000, Self.maxCompletionTokens(forInputCharacterCount: text.count))

        let body = ChatCompletionRequest(
            model: model,
            temperature: 0.35,
            maxTokens: maxTokens,
            responseFormat: nil,
            thinking: isDeepSeek ? .init(type: "disabled") : nil,
            messages: [
                .init(
                    role: "system",
                    content: prompt
                ),
                .init(
                    role: "user",
                    content: "Selected text:\n\(text)"
                )
            ]
        )

        request.httpBody = try JSONEncoder().encode(body)

        Self.logger.info("LLM quick action start endpoint=\(self.endpoint.absoluteString, privacy: .public) model=\(self.model, privacy: .public) text_len=\(text.count) max_tokens=\(maxTokens)")

        let session = Self.urlSession()
        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            Self.logger.error("LLM invalid response (non-HTTP)")
            throw LLMError.invalidResponse
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "No response body."
            Self.logger.error("LLM HTTP error status=\(httpResponse.statusCode) body_len=\(data.count)")
            throw LLMError.httpStatus(httpResponse.statusCode, message.prefix(600).description)
        }

        Self.logger.info("LLM quick action ok status=\(httpResponse.statusCode) body_len=\(data.count)")

        let completion = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        if isUsageLoggingEnabled {
            UsageLogger.record(
                profile: profileName,
                model: model,
                action: "quick_action",
                inputChars: text.count,
                promptTokens: completion.usage?.promptTokens,
                completionTokens: completion.usage?.completionTokens,
                totalTokens: completion.usage?.totalTokens
            )
        }
        guard let content = completion.choices.first?.message.content
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            Self.logger.error("LLM quick action empty content choices=\(completion.choices.count)")
            throw LLMError.emptyResult
        }

        return content
    }

    func testConnection() async throws {
        _ = try await improve(text: "Please improve this short connection test sentence.")
    }

    private var systemPrompt: String {
        """
        You create exactly two improved English suggestions for selected text.

        Suggestion 1 must follow this prompt:
        \(promptOne)

        Suggestion 2 must follow this prompt:
        \(promptTwo)

        Return exactly JSON in this shape: {"suggestions":["first improved sentence","second improved sentence"]}. Return no markdown, no prose, and exactly two suggestions.
        """
    }

    private var customSystemPrompt: String {
        """
        Default instruction: \(defaultCustomPrompt)
        Apply the additional instruction to the supplied text. Produce two useful alternatives.
        Return exactly JSON in this shape: {"suggestions":["first result","second result"]}. Return no markdown or commentary.
        """
    }

    private static func normalizedChatCompletionsURL(from rawEndpoint: String) -> URL? {
        guard !rawEndpoint.isEmpty,
              var components = URLComponents(string: rawEndpoint) else {
            return nil
        }

        let path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let basePaths = ["", "v1", "beta"]

        if basePaths.contains(path) {
            let suffix = path.isEmpty ? "/chat/completions" : "/\(path)/chat/completions"
            components.path = suffix
        }

        return components.url
    }

    private static func maxCompletionTokens(forInputCharacterCount characterCount: Int) -> Int {
        min(3_000, max(700, (characterCount / 2) + 500))
    }

    private func parseSuggestions(from content: String) throws -> [String] {
        let cleaned = content
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let suggestions = decodeSuggestions(fromJSONString: cleaned) {
            return suggestions
        }

        if let jsonCandidate = extractFirstBalancedJSON(from: cleaned) {
            if let suggestions = decodeSuggestions(fromJSONString: jsonCandidate) {
                return suggestions
            }
            throw LLMError.invalidSuggestionFormat
        }

        if looksLikeJSON(cleaned) {
            throw LLMError.invalidSuggestionFormat
        }

        let lines = cleaned
            .components(separatedBy: .newlines)
            .map { line -> String in
                var value = line.trimmingCharacters(in: .whitespacesAndNewlines)
                value = value.replacingOccurrences(
                    of: #"^\s*[-*\d.)]+\s*"#,
                    with: "",
                    options: .regularExpression
                )
                return value.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            }
            .filter { value in
                !value.isEmpty && !looksLikeJSONFragment(value)
            }

        let suggestions = lines.cleaned()
        guard suggestions.count >= 2 else {
            throw LLMError.invalidSuggestionFormat
        }

        return suggestions
    }

    private func decodeSuggestions(fromJSONString jsonString: String) -> [String]? {
        guard let data = jsonString.data(using: .utf8) else {
            return nil
        }

        if let object = try? JSONDecoder().decode(SuggestionObject.self, from: data) {
            return object.suggestions.cleaned()
        }

        if let array = try? JSONDecoder().decode([String].self, from: data) {
            return array.cleaned()
        }

        if let stringValue = try? JSONDecoder().decode(String.self, from: data),
           stringValue != jsonString {
            return decodeSuggestions(fromJSONString: stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return nil
    }

    private func extractFirstBalancedJSON(from text: String) -> String? {
        let characters = Array(text)
        guard let startIndex = characters.firstIndex(where: { $0 == "{" || $0 == "[" }) else {
            return nil
        }

        let opening = characters[startIndex]
        let closing: Character = opening == "{" ? "}" : "]"
        var depth = 0
        var isInsideString = false
        var isEscaped = false

        for index in startIndex..<characters.count {
            let character = characters[index]

            if isInsideString {
                if isEscaped {
                    isEscaped = false
                } else if character == "\\" {
                    isEscaped = true
                } else if character == "\"" {
                    isInsideString = false
                }
                continue
            }

            if character == "\"" {
                isInsideString = true
            } else if character == opening {
                depth += 1
            } else if character == closing {
                depth -= 1
                if depth == 0 {
                    return String(characters[startIndex...index])
                }
            }
        }

        return nil
    }

    private func looksLikeJSON(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("{")
            || trimmed.hasPrefix("[")
            || trimmed.contains(#""suggestions""#)
            || trimmed.contains(#"\"suggestions\""#)
    }

    private func looksLikeJSONFragment(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ","))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return trimmed == "{"
            || trimmed == "}"
            || trimmed == "["
            || trimmed == "]"
            || trimmed == "},"
            || trimmed == "],"
            || trimmed.hasPrefix(#""suggestions""#)
            || trimmed.hasPrefix(#"\"suggestions\""#)
            || trimmed.hasPrefix("suggestions")
    }

    private static func urlSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config)
    }
}

private struct ChatCompletionRequest: Encodable {
    let model: String
    let temperature: Double
    let maxTokens: Int
    let responseFormat: ResponseFormat?
    let thinking: Thinking?
    let messages: [Message]

    enum CodingKeys: String, CodingKey {
        case model
        case temperature
        case maxTokens = "max_tokens"
        case responseFormat = "response_format"
        case thinking
        case messages
    }
}

private struct ResponseFormat: Encodable {
    let type: String
}

private struct Thinking: Encodable {
    let type: String
}

private struct Message: Codable {
    let role: String
    let content: String
}

private struct ChatCompletionResponse: Decodable {
    struct Choice: Decodable {
        let message: Message
    }

    struct Usage: Decodable {
        let promptTokens: Int?
        let completionTokens: Int?
        let totalTokens: Int?

        enum CodingKeys: String, CodingKey {
            case promptTokens = "prompt_tokens"
            case completionTokens = "completion_tokens"
            case totalTokens = "total_tokens"
        }
    }

    let choices: [Choice]
    let usage: Usage?
}

private struct SuggestionObject: Decodable {
    let suggestions: [String]
}

private extension Array where Element == String {
    func cleaned() -> [String] {
        map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

enum LLMError: LocalizedError {
    case missingAPIKey
    case missingModel
    case invalidResponse
    case httpStatus(Int, String)
    case emptyResponse
    case emptyResult
    case invalidSuggestionFormat

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Add an API key in Settings first."
        case .missingModel:
            return "Add a model name in Settings first."
        case .invalidResponse:
            return "The LLM service returned an invalid response."
        case .httpStatus(let status, let message):
            return "The LLM service returned HTTP \(status): \(message)"
        case .emptyResponse:
            return "The LLM response did not include two suggestions."
        case .emptyResult:
            return "The LLM returned an empty response."
        case .invalidSuggestionFormat:
            return "The LLM response was incomplete or not valid JSON. Try selecting less text, or try again."
        }
    }
}
