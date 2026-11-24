import Foundation

struct APIProfile: Equatable {
    var name: String
    var endpoint: String
    var model: String
    var apiKey: String
}

final class AppSettings: ObservableObject {
    static let profileCount = 2

    private enum Keys {
        static let activeProfile = "llm.activeProfile"
        static let name = "llm.name"
        static let endpoint = "llm.endpoint"
        static let model = "llm.model"
        static let prompt = "llm.prompt"
        static let promptOne = "llm.prompt.one"
        static let promptTwo = "llm.prompt.two"
        static let customPrompt = "llm.prompt.custom"
        static let quickActionName = "llm.quickAction.name"
        static let quickActionPrompt = "llm.quickAction.prompt"
        static let selectionHelperEnabled = "selectionHelper.enabled"
        static let usageLoggingEnabled = "usageLogging.enabled"
    }

    static let defaultPromptOne = """
    You improve English writing. Preserve the user's meaning, fix spelling and grammar, and make the sentence natural.
    """

    static let defaultPromptTwo = """
    Rewrite the selected English to sound more fluent, clear, and professional while keeping the original meaning.
    """

    static let defaultCustomPrompt = "Follow the user's instruction for the supplied text, preserving its meaning unless instructed otherwise."

    static let defaultQuickActionName = "Translate & Explain"

    static let defaultQuickActionPrompt = """
    Translate the selected text into clear, natural Chinese (or English if it is already in Chinese) and briefly explain any key nuances, idioms, or terms.
    """

    private let defaults: UserDefaults

    @Published var profiles: [APIProfile]
    @Published var activeProfileIndex: Int {
        didSet { defaults.set(activeProfileIndex, forKey: Keys.activeProfile) }
    }
    @Published var promptOne: String
    @Published var promptTwo: String
    @Published var customPrompt: String
    @Published var quickActionName: String
    @Published var quickActionPrompt: String
    @Published var isSelectionHelperEnabled: Bool
    @Published var isUsageLoggingEnabled: Bool {
        didSet { defaults.set(isUsageLoggingEnabled, forKey: Keys.usageLoggingEnabled) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var first = APIProfile(
            name: defaults.string(forKey: Self.key(Keys.name, 0)) ?? "API 1",
            endpoint: defaults.string(forKey: Keys.endpoint)
                ?? "https://api.openai.com/v1/chat/completions",
            model: defaults.string(forKey: Keys.model) ?? "gpt-4.1-mini",
            apiKey: KeychainStore.loadAPIKey(index: 0)
        )
        if let devKey = ProcessInfo.processInfo.environment["WRITING_POLISH_API_KEY"], !devKey.isEmpty {
            first.apiKey = devKey
        }
        let second = APIProfile(
            name: defaults.string(forKey: Self.key(Keys.name, 1)) ?? "API 2",
            endpoint: defaults.string(forKey: Self.key(Keys.endpoint, 1))
                ?? "https://api.deepseek.com/v1/chat/completions",
            model: defaults.string(forKey: Self.key(Keys.model, 1)) ?? "deepseek-chat",
            apiKey: KeychainStore.loadAPIKey(index: 1)
        )
        profiles = [first, second]
        let storedIndex = defaults.integer(forKey: Keys.activeProfile)
        activeProfileIndex = (0..<Self.profileCount).contains(storedIndex) ? storedIndex : 0
        promptOne = defaults.string(forKey: Keys.promptOne)
            ?? defaults.string(forKey: Keys.prompt)
            ?? Self.defaultPromptOne
        promptTwo = defaults.string(forKey: Keys.promptTwo)
            ?? Self.defaultPromptTwo
        customPrompt = defaults.string(forKey: Keys.customPrompt) ?? Self.defaultCustomPrompt
        quickActionName = defaults.string(forKey: Keys.quickActionName) ?? Self.defaultQuickActionName
        quickActionPrompt = defaults.string(forKey: Keys.quickActionPrompt) ?? Self.defaultQuickActionPrompt
        if defaults.object(forKey: Keys.selectionHelperEnabled) == nil {
            isSelectionHelperEnabled = true
        } else {
            isSelectionHelperEnabled = defaults.bool(forKey: Keys.selectionHelperEnabled)
        }
        if defaults.object(forKey: Keys.usageLoggingEnabled) == nil {
            isUsageLoggingEnabled = true
        } else {
            isUsageLoggingEnabled = defaults.bool(forKey: Keys.usageLoggingEnabled)
        }
    }

    private static func key(_ base: String, _ index: Int) -> String {
        index == 0 ? base : "\(base).\(index + 1)"
    }

    var activeProfile: APIProfile {
        get { profiles[activeProfileIndex] }
        set { profiles[activeProfileIndex] = newValue }
    }

    var endpoint: String {
        get { activeProfile.endpoint }
        set { activeProfile.endpoint = newValue }
    }

    var model: String {
        get { activeProfile.model }
        set { activeProfile.model = newValue }
    }

    var apiKey: String {
        get { activeProfile.apiKey }
        set { activeProfile.apiKey = newValue }
    }

    var activeProfileName: String {
        let trimmed = activeProfile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "API \(activeProfileIndex + 1)" : trimmed
    }

    func switchToNextProfile() {
        activeProfileIndex = (activeProfileIndex + 1) % Self.profileCount
    }

    var hasAPIKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func save() throws {
        try validate()
        for (index, profile) in profiles.enumerated() {
            defaults.set(profile.name.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.key(Keys.name, index))
            defaults.set(profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.key(Keys.endpoint, index))
            defaults.set(profile.model.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.key(Keys.model, index))
            KeychainStore.saveAPIKey(profile.apiKey.trimmingCharacters(in: .whitespacesAndNewlines), index: index)
        }
        defaults.set(activeProfileIndex, forKey: Keys.activeProfile)
        defaults.set(resolvedPromptOne, forKey: Keys.promptOne)
        defaults.set(resolvedPromptTwo, forKey: Keys.promptTwo)
        defaults.set(customPrompt.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.customPrompt)
        defaults.set(resolvedQuickActionName, forKey: Keys.quickActionName)
        defaults.set(resolvedQuickActionPrompt, forKey: Keys.quickActionPrompt)
        defaults.set(resolvedPromptOne, forKey: Keys.prompt)
        defaults.set(isSelectionHelperEnabled, forKey: Keys.selectionHelperEnabled)
        defaults.set(isUsageLoggingEnabled, forKey: Keys.usageLoggingEnabled)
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

    var resolvedQuickActionName: String {
        let trimmed = quickActionName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultQuickActionName : trimmed
    }

    var resolvedQuickActionPrompt: String {
        let trimmed = quickActionPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultQuickActionPrompt : trimmed
    }

    func resetPromptOne() {
        promptOne = Self.defaultPromptOne
    }

    func resetPromptTwo() {
        promptTwo = Self.defaultPromptTwo
    }

    func resetCustomPrompt() { customPrompt = Self.defaultCustomPrompt }

    func resetQuickActionPrompt() {
        quickActionPrompt = Self.defaultQuickActionPrompt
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
