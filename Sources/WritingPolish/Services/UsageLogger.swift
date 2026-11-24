import Foundation

struct UsageEntry: Codable {
    let timestamp: Date
    let profile: String
    let model: String
    let action: String
    let inputChars: Int
    let promptTokens: Int
    let completionTokens: Int
    let totalTokens: Int
}

struct UsageSummary {
    var todayCalls: Int = 0
    var todayTokens: Int = 0
    var yesterdayCalls: Int = 0
    var yesterdayTokens: Int = 0
    var totalCalls: Int = 0
    var totalTokens: Int = 0
}

enum UsageLogger {
    private static let queue = DispatchQueue(
        label: "com.hitch.WritingPolish.usage-logger",
        qos: .utility
    )

    static var logFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base
            .appendingPathComponent("WritingPolish", isDirectory: true)
            .appendingPathComponent("usage.jsonl")
    }

    static func record(
        profile: String,
        model: String,
        action: String,
        inputChars: Int,
        promptTokens: Int?,
        completionTokens: Int?,
        totalTokens: Int?
    ) {
        let prompt = promptTokens ?? 0
        let completion = completionTokens ?? 0
        let total = totalTokens ?? (prompt + completion)

        let entry = UsageEntry(
            timestamp: Date(),
            profile: profile,
            model: model,
            action: action,
            inputChars: inputChars,
            promptTokens: prompt,
            completionTokens: completion,
            totalTokens: total
        )

        queue.async {
            let url = logFileURL
            let dir = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard var data = try? encoder.encode(entry) else { return }
            data.append(0x0A) // newline

            if FileManager.default.fileExists(atPath: url.path),
               let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func summary() -> UsageSummary {
        queue.sync {
            let url = logFileURL
            guard let content = try? String(contentsOf: url, encoding: .utf8),
                  !content.isEmpty else {
                return UsageSummary()
            }

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let calendar = Calendar.current
            let now = Date()
            let startOfToday = calendar.startOfDay(for: now)
            let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday

            var result = UsageSummary()
            for line in content.split(separator: "\n") {
                guard let data = line.data(using: .utf8),
                      let entry = try? decoder.decode(UsageEntry.self, from: data) else {
                    continue
                }
                result.totalCalls += 1
                result.totalTokens += entry.totalTokens
                if entry.timestamp >= startOfToday {
                    result.todayCalls += 1
                    result.todayTokens += entry.totalTokens
                } else if entry.timestamp >= startOfYesterday {
                    result.yesterdayCalls += 1
                    result.yesterdayTokens += entry.totalTokens
                }
            }
            return result
        }
    }

    static func clear() {
        queue.sync {
            try? FileManager.default.removeItem(at: logFileURL)
        }
    }
}
