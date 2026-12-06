import Foundation
import NaturalLanguage

enum TextDiff {
    enum Piece: Equatable {
        case same(String)
        case change(removed: String, inserted: String)
    }

    static func pieces(from original: String, to suggestion: String) -> [Piece] {
        let old = tokens(in: original)
        let new = tokens(in: suggestion)
        let difference = new.difference(from: old)

        var removedOffsets = Set<Int>()
        var insertedOffsets = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removedOffsets.insert(offset)
            case .insert(let offset, _, _): insertedOffsets.insert(offset)
            }
        }

        enum Op { case same(String), removed(String), inserted(String) }
        var ops: [Op] = []
        var i = 0
        var j = 0
        while i < old.count || j < new.count {
            if i < old.count, removedOffsets.contains(i) {
                ops.append(.removed(old[i]))
                i += 1
            } else if j < new.count, insertedOffsets.contains(j) {
                ops.append(.inserted(new[j]))
                j += 1
            } else if j < new.count {
                ops.append(.same(new[j]))
                i += 1
                j += 1
            } else {
                i += 1
            }
        }

        var pieces: [Piece] = []
        for (index, op) in ops.enumerated() {
            switch op {
            case .removed(let text):
                if case .change(let removed, let inserted)? = pieces.last {
                    pieces[pieces.count - 1] = .change(removed: removed + text, inserted: inserted)
                } else {
                    pieces.append(.change(removed: text, inserted: ""))
                }
            case .inserted(let text):
                if case .change(let removed, let inserted)? = pieces.last {
                    pieces[pieces.count - 1] = .change(removed: removed, inserted: inserted + text)
                } else {
                    pieces.append(.change(removed: "", inserted: text))
                }
            case .same(let text):
                let isLoneSpace = text.allSatisfy(\.isWhitespace)
                let nextIsChange: Bool = {
                    guard index + 1 < ops.count else { return false }
                    if case .same = ops[index + 1] { return false }
                    return true
                }()
                if isLoneSpace, nextIsChange, case .change(let removed, let inserted)? = pieces.last {
                    // A bare space between two edits reads better as one combined edit.
                    pieces[pieces.count - 1] = .change(removed: removed + text, inserted: inserted + text)
                } else if case .same(let previous)? = pieces.last {
                    pieces[pieces.count - 1] = .same(previous + text)
                } else {
                    pieces.append(.same(text))
                }
            }
        }
        return coalesced(pieces)
    }

    // Edits split by a tiny unchanged stretch ("you", "me") read as noise; show them as one edit.
    private static func coalesced(_ pieces: [Piece]) -> [Piece] {
        let maxBridge = 4
        var result: [Piece] = []
        var index = 0
        while index < pieces.count {
            let piece = pieces[index]
            if case .same(let text) = piece,
               case .change(let removed, let inserted)? = result.last,
               index + 1 < pieces.count,
               case .change(let nextRemoved, let nextInserted) = pieces[index + 1],
               isShortBridge(text, limit: maxBridge) {
                result[result.count - 1] = .change(
                    removed: removed + text + nextRemoved,
                    inserted: inserted + text + nextInserted
                )
                index += 2
                continue
            }
            result.append(piece)
            index += 1
        }
        return result
    }

    private static func isShortBridge(_ text: String, limit: Int) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= limit else { return false }
        return !trimmed.contains(where: { $0.isPunctuation })
    }

    static func changeCount(_ pieces: [Piece]) -> Int {
        pieces.reduce(0) { count, piece in
            if case .change = piece { return count + 1 }
            return count
        }
    }

    private static func tokens(in text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text

        var result: [String] = []
        var cursor = text.startIndex
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            if cursor < range.lowerBound {
                result.append(contentsOf: separatorTokens(String(text[cursor..<range.lowerBound])))
            }
            result.append(String(text[range]))
            cursor = range.upperBound
            return true
        }
        if cursor < text.endIndex {
            result.append(contentsOf: separatorTokens(String(text[cursor..<text.endIndex])))
        }
        return result
    }

    // Keep each punctuation mark and each whitespace run as its own token so a changed comma
    // doesn't drag the neighbouring words into the edit.
    private static func separatorTokens(_ text: String) -> [String] {
        var result: [String] = []
        var run = ""
        for character in text {
            if character.isWhitespace {
                run.append(character)
            } else {
                if !run.isEmpty {
                    result.append(run)
                    run = ""
                }
                result.append(String(character))
            }
        }
        if !run.isEmpty { result.append(run) }
        return result
    }
}
