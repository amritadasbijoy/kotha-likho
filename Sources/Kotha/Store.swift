import AppKit
import ServiceManagement

/// Things kept on this Mac only: the last 20 dictations (text) and, if enabled, their recordings.
enum Store {
    static let limit = 20

    struct Entry: Codable {
        var date: Date
        var text: String        // what was typed
        var raw: String         // what the speech model heard
        var mode: String
    }

    static var historyURL: URL { Config.supportDir.appendingPathComponent("history.json") }
    static var recordingsDir: URL {
        let d = Config.supportDir.appendingPathComponent("Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func history() -> [Entry] {
        guard let data = try? Data(contentsOf: historyURL) else { return [] }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([Entry].self, from: data)) ?? []
    }

    static func add(text: String, raw: String, mode: String, audio: Data?) {
        var all = history()
        all.insert(Entry(date: Date(), text: text, raw: raw, mode: mode), at: 0)
        if all.count > limit { all = Array(all.prefix(limit)) }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted]
        if let data = try? enc.encode(all) {
            try? data.write(to: historyURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyURL.path)
        }
        guard let audio else { return }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"
        let base = recordingsDir.appendingPathComponent(f.string(from: Date()))
        try? audio.write(to: base.appendingPathExtension("wav"))
        try? raw.data(using: .utf8)?.write(to: base.appendingPathExtension("txt"))
        // keep only the newest recordings
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: recordingsDir.path)) ?? [])
            .filter { $0.hasSuffix(".wav") }.sorted(by: >)
        for old in files.dropFirst(limit) {
            let stem = (old as NSString).deletingPathExtension
            for ext in ["wav", "txt"] {
                try? FileManager.default.removeItem(at: recordingsDir.appendingPathComponent(stem).appendingPathExtension(ext))
            }
        }
    }

    static var hasRecordings: Bool {
        !((try? FileManager.default.contentsOfDirectory(atPath: recordingsDir.path)) ?? []).isEmpty
    }

    static func deleteRecordings() {
        try? FileManager.default.removeItem(at: recordingsDir)
    }

    // MARK: - Start at login

    static var startsAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    static func setStartAtLogin(_ on: Bool) {
        do {
            if on { if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() } }
            else { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } }
        } catch { klog("start at login: \(error.localizedDescription)") }
    }
}
