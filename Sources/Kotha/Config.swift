import Foundation

struct AppError: LocalizedError {
    let msg: String
    init(_ m: String) { msg = m }
    var errorDescription: String? { msg }
}

/// All settings. Saved as JSON in ~/Library/Application Support/Kotha/config.json (owner-only).
struct Config: Codable {
    var mode = "manual"                 // "manual" = exactly what I say, "auto" = auto-correct
    var language = "bn-BD"              // "" = auto detect

    var sttProvider = "gemini"          // "gemini" | "openai" (any OpenAI-compatible)
    var sttKey = ""
    var sttModel = "gemini-transcribe-1"
    var sttBaseURL = "https://api.groq.com/openai/v1"

    var llmProvider = "gemini"          // "gemini" | "openai" (any OpenAI-compatible)
    var llmKey = ""                     // empty + gemini => reuse sttKey
    var llmModel = "gemini-3.5-flash-lite"
    var llmBaseURL = "https://api.groq.com/openai/v1"

    // Hotkeys: macOS virtual key code + Carbon modifier mask
    var dictateKeyCode: UInt32 = 49     // Space
    var dictateMods: UInt32 = 0x1000 | 0x0800   // control | option
    var englishKeyCode: UInt32 = 14     // E
    var englishMods: UInt32 = 0x1000 | 0x0800

    // Hold right Option = Bangla, hold right Command = client English
    var holdKeys = true
    // Manual mode: add ।  ,  ? without changing any word
    var punctuate = true
    // Names and words the transcription should get right (one per line or comma separated)
    var vocabulary = ""
    // Live streaming transcription (faster). Falls back to the normal model if it fails.
    var liveMode = true
    var liveModel = "gemini-transcribe-live-1"
    // Keep the last 20 recordings on this Mac for quality checks
    var keepAudio = false
    var startAtLogin = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        mode = (try? c.decode(String.self, forKey: .mode)) ?? d.mode
        language = (try? c.decode(String.self, forKey: .language)) ?? d.language
        sttProvider = (try? c.decode(String.self, forKey: .sttProvider)) ?? d.sttProvider
        sttKey = (try? c.decode(String.self, forKey: .sttKey)) ?? d.sttKey
        sttModel = (try? c.decode(String.self, forKey: .sttModel)) ?? d.sttModel
        sttBaseURL = (try? c.decode(String.self, forKey: .sttBaseURL)) ?? d.sttBaseURL
        llmProvider = (try? c.decode(String.self, forKey: .llmProvider)) ?? d.llmProvider
        llmKey = (try? c.decode(String.self, forKey: .llmKey)) ?? d.llmKey
        llmModel = (try? c.decode(String.self, forKey: .llmModel)) ?? d.llmModel
        llmBaseURL = (try? c.decode(String.self, forKey: .llmBaseURL)) ?? d.llmBaseURL
        dictateKeyCode = (try? c.decode(UInt32.self, forKey: .dictateKeyCode)) ?? d.dictateKeyCode
        dictateMods = (try? c.decode(UInt32.self, forKey: .dictateMods)) ?? d.dictateMods
        englishKeyCode = (try? c.decode(UInt32.self, forKey: .englishKeyCode)) ?? d.englishKeyCode
        englishMods = (try? c.decode(UInt32.self, forKey: .englishMods)) ?? d.englishMods
        holdKeys = (try? c.decode(Bool.self, forKey: .holdKeys)) ?? d.holdKeys
        punctuate = (try? c.decode(Bool.self, forKey: .punctuate)) ?? d.punctuate
        vocabulary = (try? c.decode(String.self, forKey: .vocabulary)) ?? d.vocabulary
        liveMode = (try? c.decode(Bool.self, forKey: .liveMode)) ?? d.liveMode
        liveModel = (try? c.decode(String.self, forKey: .liveModel)) ?? d.liveModel
        keepAudio = (try? c.decode(Bool.self, forKey: .keepAudio)) ?? d.keepAudio
        startAtLogin = (try? c.decode(Bool.self, forKey: .startAtLogin)) ?? d.startAtLogin
        // Simplified (Dec 2026): Gemini only, live transcription always on, recordings not kept.
        sttProvider = "gemini"; llmProvider = "gemini"; liveMode = true; keepAudio = false
    }

    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kotha", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }

    static func load() -> Config {
        guard let data = try? Data(contentsOf: fileURL),
              let cfg = try? JSONDecoder().decode(Config.self, from: data) else { return Config() }
        return cfg
    }

    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(self) else { return }
        try? data.write(to: Config.fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Config.fileURL.path)
    }

    var vocabularyList: [String] {
        vocabulary.split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static var supportDir: URL { fileURL.deletingLastPathComponent() }

    /// Key used for the correction / translation step.
    var effectiveLLMKey: String {
        llmKey.isEmpty ? sttKey : llmKey
    }
}

func klog(_ s: String) {
    let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logs", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent("Kotha.log")
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(s)\n"
    if let h = try? FileHandle(forWritingTo: url) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
    } else {
        try? line.data(using: .utf8)!.write(to: url)
    }
}
