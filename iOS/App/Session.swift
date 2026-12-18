import AVFoundation
import Foundation

/// Keeps the microphone open in the background so the keyboard can dictate,
/// and does the speech-to-text work for it (same engine as the Mac app).
final class Session: ObservableObject {
    static let shared = Session()

    @Published var running = false
    @Published var status = "বন্ধ"
    @Published var lastText = ""

    /// The session closes itself after this long without a dictation, to save battery.
    var idleLimit: TimeInterval = 5 * 60
    /// …and this long after the Kotha Likho keyboard is closed or switched away from.
    var awayLimit: TimeInterval = 2 * 60
    private var keyboardAway: Date?

    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    private let lock = NSLock()
    private var capturing = false
    private var pcm = Data()
    private var live: LiveTranscriber?
    private var heartbeat: Timer?
    private var lastUse = Date()

    private init() {
        Bridge.observe(Bridge.startNote) { [weak self] in self?.startCapture() }
        Bridge.observe(Bridge.stopNote) { [weak self] in self?.finishCapture() }
        Bridge.observe(Bridge.cancelNote) { [weak self] in self?.cancelCapture() }
        Bridge.observe(Bridge.fixNote) { [weak self] in self?.fixText() }
        Bridge.observe(Bridge.shownNote) { [weak self] in self?.keyboardAway = nil; self?.lastUse = Date() }
        Bridge.observe(Bridge.hiddenNote) { [weak self] in self?.keyboardAway = Date() }
    }

    /// The keyboard's ✨ button: rewrite its last text cleanly and send it back.
    private func fixText() {
        let text = Bridge.defaults.string(forKey: Bridge.fixTextKey) ?? ""
        guard !text.isEmpty else { return }
        lastUse = Date()
        let mode = Bridge.defaults.string(forKey: Bridge.fixModeKey) ?? "fix"
        let prompt = mode == "english" ? Prompts.english : mode == "rewrite" ? Prompts.rewrite : Prompts.fix
        Bridge.setState("working", mode == "english" ? "ইংরেজি করছি…" : mode == "rewrite" ? "নতুন করে লিখছি…" : "ঠিক করছি…")
        let cfg = Config.load()
        Task {
            do {
                let out = try await API.rewrite(cfg: cfg, system: prompt, text: text)
                klog("ios: fix ok, \(text.count) -> \(out.count) chars")
                Bridge.sendResult(out, kind: "fix")
            } catch {
                klog("ios: fix failed: \(error.localizedDescription)")
                Bridge.setState("error", "ঠিক করা গেল না: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Session

    func start() {
        if running { lastUse = Date(); return }
        switch AVAudioApplication.shared.recordPermission {
        case .granted: break
        case .undetermined:
            AVAudioApplication.requestRecordPermission { ok in
                DispatchQueue.main.async { ok ? self.start() : (self.status = "মাইক্রোফোনের অনুমতি নেই") }
            }
            return
        default:
            status = "মাইক্রোফোনের অনুমতি নেই। iPhone Settings → Kotha Likho → Microphone চালু করুন।"
            return
        }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
            // Without this iOS mutes all haptics and key clicks (also the keyboard's) while the mic is open.
            try? s.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try s.setActive(true)
            let input = engine.inputNode
            let inFormat = input.outputFormat(forBus: 0)
            converter = AVAudioConverter(from: inFormat, to: outFormat)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 4096, format: inFormat) { [weak self] buf, _ in self?.process(buf) }
            engine.prepare()
            try engine.start()
            running = true
            lastUse = Date()
            keyboardAway = nil
            status = "চালু। এখন যেকোনো অ্যাপে Kotha Likho কিবোর্ডের মাইক চাপুন।"
            beat()
            heartbeat?.invalidate()
            heartbeat = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.beat() }
            klog("ios: session started")
        } catch {
            status = "সমস্যা: \(error.localizedDescription)"
            klog("ios: session start failed: \(error.localizedDescription)")
        }
    }

    func stop() {
        cancelCapture()
        heartbeat?.invalidate()
        heartbeat = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        Bridge.defaults.set(0, forKey: Bridge.aliveKey)
        running = false
        status = "বন্ধ"
        klog("ios: session stopped")
    }

    private func beat() {
        Bridge.defaults.set(Date().timeIntervalSince1970, forKey: Bridge.aliveKey)
        let busy = lock.withLock { capturing }
        guard !busy else { return }
        if Date().timeIntervalSince(lastUse) > idleLimit {
            klog("ios: closing session, idle"); stop()
        } else if let away = keyboardAway, Date().timeIntervalSince(away) > awayLimit {
            klog("ios: closing session, keyboard closed"); stop()
        }
    }

    // MARK: - Audio

    private func process(_ buf: AVAudioPCMBuffer) {
        guard lock.withLock({ capturing }), let converter else { return }
        let ratio = outFormat.sampleRate / buf.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buf.frameLength) * ratio) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
        var given = false
        var err: NSError?
        converter.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return buf
        }
        guard err == nil, out.frameLength > 0, let ch = out.int16ChannelData else { return }
        let data = Data(bytes: ch[0], count: Int(out.frameLength) * 2)
        let l = lock.withLock { () -> LiveTranscriber? in pcm.append(data); return live }
        l?.sendAudio(data)
    }

    private func wav(_ body: Data) -> Data {
        var h = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; h.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; h.append(Data(bytes: &x, count: 2)) }
        h.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + body.count)); h.append("WAVE".data(using: .ascii)!)
        h.append("fmt ".data(using: .ascii)!); u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
        h.append("data".data(using: .ascii)!); u32(UInt32(body.count))
        return h + body
    }

    // MARK: - Dictation requested by the keyboard

    private func startCapture() {
        guard running else { Bridge.setState("error", "অ্যাপের সেশন বন্ধ"); return }
        lastUse = Date()
        let cfg = Config.load()
        var l: LiveTranscriber?
        if cfg.liveMode, cfg.sttProvider == "gemini", !cfg.sttKey.isEmpty {
            l = LiveTranscriber()
            // Show the words on the keyboard while they are being spoken, like the Mac HUD.
            l?.onUpdate = { [weak self] text in
                guard let self, self.lock.withLock({ self.capturing }), !text.isEmpty else { return }
                Bridge.setState("recording", "🎙 " + text)
            }
            l?.start(cfg: cfg, model: cfg.liveModel)
        }
        lock.withLock { pcm = Data(); live = l; capturing = true }
        Bridge.setState("recording", "শুনছি…")
        klog("ios: recording started\(l != nil ? " (live)" : "")")
    }

    private func cancelCapture() {
        let l = lock.withLock { () -> LiveTranscriber? in capturing = false; let x = live; live = nil; return x }
        l?.cancel()
        Bridge.setState("idle")
    }

    private func finishCapture() {
        let (audio, session) = lock.withLock { () -> (Data, LiveTranscriber?) in
            capturing = false; let x = live; live = nil; return (pcm, x)
        }
        lastUse = Date()
        let seconds = Double(audio.count) / 32000
        guard seconds >= 0.5 else { session?.cancel(); Bridge.sendResult(""); return }
        Bridge.setState("working", "লিখছি…")
        let cfg = Config.load()
        let kind = Bridge.defaults.string(forKey: Bridge.kindKey) ?? "bangla"
        let wavData = wav(audio)
        let t0 = Date()
        Task {
            do {
                var raw = ""
                if let session, let t = await session.finish() { raw = t }
                else { raw = try await API.transcribe(cfg: cfg, audio: wavData) }
                var out = raw
                if !raw.isEmpty {
                    if kind == "english" {
                        Bridge.setState("working", "ইংরেজিতে লিখছি…")
                        out = try await API.rewrite(cfg: cfg, system: Prompts.english, text: raw)
                    } else if cfg.mode == "auto" {
                        out = (try? await API.rewrite(cfg: cfg, system: Prompts.fix, text: raw)) ?? raw
                    } else if cfg.punctuate {
                        out = await API.punctuate(cfg: cfg, text: raw)
                    }
                }
                klog(String(format: "ios: dictation ok: %.1fs audio, %.1fs total, %d chars", seconds, Date().timeIntervalSince(t0), out.count))
                Bridge.sendResult(out)
                await MainActor.run { self.lastText = out }
            } catch {
                klog("ios: dictation failed: \(error.localizedDescription)")
                Bridge.setState("error", "সমস্যা: \(error.localizedDescription)")
            }
        }
    }
}
