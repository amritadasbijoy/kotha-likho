import Foundation

/// Streams microphone audio to Gemini's live transcription model while the user is still speaking,
/// so the text is (almost) ready the moment they stop.
final class LiveTranscriber {
    static let endpoint = "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"

    private var task: URLSessionWebSocketTask?
    private let lock = NSLock()
    private var finals: [String] = []
    private var interim = ""
    private var lastMessageAt = Date()
    private var turnComplete = false
    private var endSent = false
    private var failure: String?
    private var frames = 0
    var debug = false                       // print every server frame (command-line tests)
    var onUpdate: ((String) -> Void)?       // called with the text so far

    func start(cfg: Config, model: String) {
        var comps = URLComponents(string: LiveTranscriber.endpoint)!
        comps.queryItems = [URLQueryItem(name: "key", value: cfg.sttKey)]
        let t = URLSession.shared.webSocketTask(with: comps.url!)
        task = t
        t.resume()
        var tc: [String: Any] = ["languageCodes": cfg.language.isEmpty ? [String]() : [cfg.language]]
        let vocab = cfg.vocabularyList
        if !vocab.isEmpty { tc["customVocabulary"] = vocab }
        send(["setup": [
            "model": "models/\(model)",
            "generationConfig": ["responseModalities": ["TEXT"]],
            "inputAudioTranscription": tc,
        ]])
        receive()
    }

    private func send(_ obj: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: obj), let s = String(data: d, encoding: .utf8) else { return }
        task?.send(.string(s)) { [weak self] err in
            if let err { self?.fail("send: \(err.localizedDescription)") }
        }
    }

    private func fail(_ m: String) {
        lock.lock(); if failure == nil { failure = m }; lock.unlock()
    }

    /// 16 kHz, 16-bit, mono, little-endian PCM.
    func sendAudio(_ pcm: Data) {
        send(["realtimeInput": ["audio": ["data": pcm.base64EncodedString(), "mimeType": "audio/pcm;rate=16000"]]])
    }

    private func receive() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let e):
                let reason = self.task?.closeReason.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                self.fail("\(e.localizedDescription) \(reason)")
            case .success(let msg):
                var data: Data?
                switch msg {
                case .data(let d): data = d
                case .string(let s): data = s.data(using: .utf8)
                @unknown default: break
                }
                if let data { self.handle(data) }
                self.receive()
            }
        }
    }

    private func handle(_ data: Data) {
        if debug { print("FRAME:", String(data: data, encoding: .utf8)?.prefix(400) ?? "") }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        lock.lock()
        lastMessageAt = Date()
        frames += 1
        if let sc = obj["serverContent"] as? [String: Any] {
            if let t = (sc["inputTranscription"] as? [String: Any])?["text"] as? String { finals.append(t); interim = "" }
            if let t = (sc["interimInputTranscription"] as? [String: Any])?["text"] as? String { interim = t }
            if sc["turnComplete"] != nil || (endSent && sc["generationComplete"] != nil) { turnComplete = true }
        }
        let text = finals.joined() + interim
        lock.unlock()
        onUpdate?(text)
    }

    /// Tells the server the audio is over and waits for the last piece of text.
    /// Returns nil if the live session failed and nothing usable came back.
    func finish(timeout: TimeInterval = 6) async -> String? {
        lock.withLock { endSent = true }
        send(["realtimeInput": ["audioStreamEnd": true]])
        let t0 = Date()
        while Date().timeIntervalSince(t0) < timeout {
            try? await Task.sleep(nanoseconds: 80_000_000)
            let done = lock.withLock {
                failure != nil || turnComplete
                    || (!finals.isEmpty && interim.isEmpty && Date().timeIntervalSince(lastMessageAt) > 0.9)
            }
            if done { break }
        }
        task?.cancel(with: .normalClosure, reason: nil)
        let (text, f) = lock.withLock {
            ((finals.joined() + interim).trimmingCharacters(in: .whitespacesAndNewlines), failure)
        }
        if let f { klog("live: \(f)") }
        return text.isEmpty ? nil : text
    }

    func cancel() { task?.cancel(with: .goingAway, reason: nil) }

    /// Raw PCM bytes of a WAV file (skips the header and any padding chunks).
    static func pcm(fromWAV data: Data) -> Data {
        var i = 12
        while i + 8 <= data.count {
            let id = String(data: data[i..<i + 4], encoding: .ascii) ?? ""
            let size = Int(data[i + 4]) | Int(data[i + 5]) << 8 | Int(data[i + 6]) << 16 | Int(data[i + 7]) << 24
            if id == "data" { return data.subdata(in: (i + 8)..<min(i + 8 + size, data.count)) }
            i += 8 + size + (size & 1)
        }
        return data
    }
}
