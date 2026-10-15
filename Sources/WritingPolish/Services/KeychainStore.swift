import Foundation

// API key is stored in UserDefaults (no Keychain prompt on every rebuild).
// This is a personal-use local app, so UserDefaults is sufficient.
enum KeychainStore {
    private static func key(_ index: Int) -> String {
        index == 0 ? "llm.apiKey" : "llm.apiKey.\(index + 1)"
    }

    static func loadAPIKey(index: Int = 0) -> String {
        UserDefaults.standard.string(forKey: key(index)) ?? ""
    }

    static func saveAPIKey(_ apiKey: String, index: Int = 0) {
        if apiKey.isEmpty {
            UserDefaults.standard.removeObject(forKey: key(index))
        } else {
            UserDefaults.standard.set(apiKey, forKey: key(index))
        }
    }
}
