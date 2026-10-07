import Foundation

final class AppSettings: ObservableObject {
    private enum Keys {
        static let endpoint = "llm.endpoint"
        static let model = "llm.model"
        static let prompt = "llm.prompt"
        static let promptOne = "llm.prompt.one"
        static let promptTwo = "llm.prompt.two"
        static let selectionHelperEnabled = "selectionHelper.enabled"
    }

    static let defaultPromptOne = """
    You improve English writing. Preserve the user's meaning, fix spelling and grammar, and make the sentence natural.
    """

    static let defaultPromptTwo = """
    Rewrite the selected English to sound more fluent, clear, and professional while keeping the original meaning.
    """

    private let defaults: UserDefaults

    @Published var endpoint: String
    @Published var model: String
    @Published var promptOne: String
    @Published var promptTwo: String
    @Published var apiKey: String
    @Published var isSelectionHelperEnabled: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        endpoint = defaults.string(forKey: Keys.endpoint)
            ?? "https://api.openai.com/v1/chat/completions"
        model = defaults.string(forKey: Keys.model)
            ?? "gpt-4.1-mini"
        promptOne = defaults.string(forKey: Keys.promptOne)
            ?? defaults.string(forKey: Keys.prompt)
            ?? Self.defaultPromptOne
        promptTwo = defaults.string(forKey: Keys.promptTwo)
            ?? Self.defaultPromptTwo
        if let devKey = ProcessInfo.processInfo.environment["WRITING_POLISH_API_KEY"], !devKey.isEmpty {
            apiKey = devKey
        } else {
            apiKey = KeychainStore.loadAPIKey()
        }

        if defaults.object(forKey: Keys.selectionHelperEnabled) == nil {
            isSelectionHelperEnabled = true
        } else {
            isSelectionHelperEnabled = defaults.bool(forKey: Keys.selectionHelperEnabled)
        }
    }

    var hasAPIKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func save() throws {
        try validate()
        defaults.set(endpoint.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.endpoint)
        defaults.set(model.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.model)
        defaults.set(resolvedPromptOne, forKey: Keys.promptOne)
        defaults.set(resolvedPromptTwo, forKey: Keys.promptTwo)
        defaults.set(resolvedPromptOne, forKey: Keys.prompt)
        defaults.set(isSelectionHelperEnabled, forKey: Keys.selectionHelperEnabled)
        KeychainStore.saveAPIKey(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func validate() throws {
        let trimmedEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAPIKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedEndpoint.isEmpty else {
            throw SettingsValidationError.missingEndpoint
        }

        guard let url = URL(string: trimmedEndpoint),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil else {
            throw SettingsValidationError.invalidEndpoint
        }

        guard !trimmedModel.isEmpty else {
            throw SettingsValidationError.missingModel
        }

        guard !trimmedAPIKey.isEmpty else {
            throw SettingsValidationError.missingAPIKey
        }
    }

    var resolvedPromptOne: String {
        let trimmed = promptOne.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultPromptOne : trimmed
    }

    var resolvedPromptTwo: String {
        let trimmed = promptTwo.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultPromptTwo : trimmed
    }

    func resetPromptOne() {
        promptOne = Self.defaultPromptOne
    }

    func resetPromptTwo() {
        promptTwo = Self.defaultPromptTwo
    }

    func setSelectionHelperEnabled(_ enabled: Bool) {
        isSelectionHelperEnabled = enabled
        defaults.set(enabled, forKey: Keys.selectionHelperEnabled)
    }
}

enum SettingsValidationError: LocalizedError {
    case missingEndpoint
    case invalidEndpoint
    case missingModel
    case missingAPIKey

    var errorDescription: String? {
        switch self {
        case .missingEndpoint:
            return "Add an API endpoint before saving."
        case .invalidEndpoint:
            return "Use a valid http or https API endpoint."
        case .missingModel:
            return "Add a model name before saving."
        case .missingAPIKey:
            return "Add an API key before saving."
        }
    }
}
