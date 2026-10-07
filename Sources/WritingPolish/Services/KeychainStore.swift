import Foundation

// API key is stored in UserDefaults (no Keychain prompt on every rebuild).
// This is a personal-use local app, so UserDefaults is sufficient.
enum KeychainStore {
    private static let key = "llm.apiKey"

    static func loadAPIKey() -> String {
        UserDefaults.standard.string(forKey: key) ?? ""
    }

    static func saveAPIKey(_ apiKey: String) {
        if apiKey.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(apiKey, forKey: key)
        }
    }
}
