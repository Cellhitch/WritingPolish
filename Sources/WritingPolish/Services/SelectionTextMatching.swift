import Foundation

enum SelectionTextMatching {
    static func selectionTextsMatch(_ lhs: String, _ rhs: String) -> Bool {
        if lhs == rhs {
            return true
        }
        return normalizeSelectionText(lhs) == normalizeSelectionText(rhs)
    }

    static func normalizeSelectionText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{201D}", with: "\"")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func findOriginalRange(in value: String, original: String) -> NSRange? {
        let nsValue = value as NSString
        var candidates = [original, original.trimmingCharacters(in: .whitespacesAndNewlines)]
        candidates = Array(Set(candidates)).filter { !$0.isEmpty }

        for candidate in candidates {
            let range = nsValue.range(of: candidate)
            if range.location != NSNotFound {
                return range
            }
        }

        let trimmedOriginal = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedOriginal.isEmpty else {
            return nil
        }

        let escaped = NSRegularExpression.escapedPattern(for: trimmedOriginal)
            .replacingOccurrences(of: " ", with: "\\s+")
        guard let regex = try? NSRegularExpression(pattern: escaped, options: []) else {
            return nil
        }

        let fullRange = NSRange(location: 0, length: nsValue.length)
        return regex.firstMatch(in: value, options: [], range: fullRange)?.range
    }

    static func valueContainsReplacement(_ value: String, replacement: String) -> Bool {
        if value.contains(replacement) {
            return true
        }
        return normalizeSelectionText(value).contains(normalizeSelectionText(replacement))
    }
}
