import Foundation

struct WindowUsage: Codable, Equatable, Identifiable {
    let title: String
    let percent: Double
    let reset: Date?
    var id: String { title }

    init?(_ value: Any?, title: String, key: String) {
        guard let data = value as? [String:Any], let percent = data[key] as? Double,
              percent.isFinite, percent >= 0 else { return nil }
        self.percent = percent
        self.reset = (data["resets_at"] as? Double).map(Date.init(timeIntervalSince1970:))
        if let minutes = data["window_minutes"] as? Int, minutes > 0 {
            self.title = minutes % 1440 == 0 ? "\(minutes / 1440)d" :
                minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes)m"
        } else {
            self.title = title
        }
    }
}

struct Reading: Codable, Equatable {
    let time: Date
    let windows: [WindowUsage]

    static func parse(_ data: Data, isClaude: Bool) -> Reading? {
        guard let record = try? JSONSerialization.jsonObject(with: data) as? [String:Any] else { return nil }
        let source = isClaude ? record : record["payload"] as? [String:Any]
        guard let limits = source?["rate_limits"] as? [String:Any] else { return nil }
        if let id = limits["limit_id"] as? String, id != "codex" { return nil }
        let windows: [WindowUsage]
        let time: Date
        if isClaude {
            windows = [WindowUsage(limits["five_hour"], title: "5h", key: "used_percentage"),
                       WindowUsage(limits["seven_day"], title: "7d", key: "used_percentage"),
                       WindowUsage(limits["spend_limit"], title: "Spend", key: "used_percentage")].compactMap { $0 }
            time = Date()
        } else {
            guard let stamp = record["timestamp"] as? String else { return nil }
            let format = ISO8601DateFormatter()
            format.formatOptions.insert(.withFractionalSeconds)
            guard let date = format.date(from: stamp) ?? ISO8601DateFormatter().date(from: stamp) else { return nil }
            time = date
            windows = [WindowUsage(limits["primary"], title: "Short", key: "used_percent"),
                       WindowUsage(limits["secondary"], title: "Long", key: "used_percent")].compactMap { $0 }
        }
        return windows.isEmpty ? nil : Reading(time: time, windows: windows)
    }

    static var claudeURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ProjectExplorer/claude-usage.json")
    }

    // Only the normalized limit windows and timestamp leave the status line process.
    static func recordClaude(_ data: Data, at file: URL = claudeURL) throws {
        guard let reading = parse(data, isClaude: true) else { return }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(reading).write(to: file, options: .atomic)
    }

    static func loadClaude() -> Reading? {
        guard let data = try? Data(contentsOf: claudeURL) else { return nil }
        return try? JSONDecoder().decode(Reading.self, from: data)
    }
}

final class CodexUsage {
    private let sessions: URL
    private var modified: [URL: Date] = [:]
    private var latest: Reading?

    init(sessions: URL? = nil) {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        self.sessions = sessions ?? home.appendingPathComponent("sessions")
    }

    // A resumed thread can live under an older date. Sort by modification time.
    func load() -> Reading? {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        guard let files = FileManager.default.enumerator(at: sessions, includingPropertiesForKeys: Array(keys),
                                                        options: [.skipsHiddenFiles]) else { return nil }
        var dates: [(URL, Date)] = []
        for case let file as URL in files where file.pathExtension == "jsonl" {
            guard let info = try? file.resourceValues(forKeys: keys), info.isRegularFile == true,
                  info.isSymbolicLink != true, let date = info.contentModificationDate else { continue }
            dates.append((file, date))
        }
        for (file, date) in dates.sorted(by: { $0.1 > $1.1 }).prefix(12) {
            if let latest, date < latest.time { break }
            if modified[file] == date { continue }
            modified[file] = date
            if let reading = Self.readTail(file), reading.time > (latest?.time ?? .distantPast) {
                latest = reading
            }
        }
        return latest
    }

    private static func readTail(_ url: URL) -> Reading? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let length = try? handle.seekToEnd() else { return nil }
        let count = min(length, 1024 * 1024)
        do {
            try handle.seek(toOffset: length - count)
            guard let data = try handle.read(upToCount: Int(count)) else { return nil }
            let marker = Data("\"rate_limits\":{".utf8)
            for line in data.split(separator: 10).reversed() where line.range(of: marker) != nil {
                if let result = Reading.parse(Data(line), isClaude: false) { return result }
            }
        } catch { return nil }
        return nil
    }
}
