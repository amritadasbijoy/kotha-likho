import AppKit

// Command-line checks (use the saved Settings, never print the key):
//   Kotha --transcribe /path/to/audio.wav
//   Kotha --fix "text"        Kotha --english "text"
let args = CommandLine.arguments
if args.count >= 3, ["--transcribe", "--fix", "--english"].contains(args[1]) {
    let cfg = Config.load()
    Task {
        do {
            let t0 = Date()
            let out: String
            switch args[1] {
            case "--transcribe":
                out = try await API.transcribe(cfg: cfg, audio: try Data(contentsOf: URL(fileURLWithPath: args[2])))
            case "--fix":
                out = try await API.rewrite(cfg: cfg, system: Prompts.fix, text: args[2])
            default:
                out = try await API.rewrite(cfg: cfg, system: Prompts.english, text: args[2])
            }
            print(out)
            FileHandle.standardError.write(String(format: "[%.1fs]\n", Date().timeIntervalSince(t0)).data(using: .utf8)!)
            exit(0)
        } catch {
            FileHandle.standardError.write("ERROR: \(error.localizedDescription)\n".data(using: .utf8)!)
            exit(1)
        }
    }
    RunLoop.main.run()
}

// Kotha --live audio.wav [model]   : stream a WAV file in real time through the live model
if args.count >= 3, args[1] == "--live" {
    let cfg = Config.load()
    let model = (args.count >= 4 && !args[3].hasPrefix("--")) ? args[3] : cfg.liveModel
    Task {
        guard let wav = try? Data(contentsOf: URL(fileURLWithPath: args[2])) else { print("cannot read file"); exit(1) }
        let pcm = LiveTranscriber.pcm(fromWAV: wav)
        let live = LiveTranscriber()
        live.debug = args.contains("--debug")
        live.start(cfg: cfg, model: model)
        let chunk = 3200                                   // 100 ms of 16 kHz 16-bit mono
        var i = 0
        let t0 = Date()
        while i < pcm.count {
            live.sendAudio(pcm.subdata(in: i..<min(i + chunk, pcm.count)))
            i += chunk
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let tEnd = Date()
        let text = await live.finish()
        print(text ?? "(no text)")
        print(String(format: "[audio %.1fs, wait after end %.2fs, model %@]", tEnd.timeIntervalSince(t0), Date().timeIntervalSince(tEnd), model))
        exit(text == nil ? 1 : 0)
    }
    RunLoop.main.run()
}

// Kotha --rectest 3 : record N seconds from the microphone and log what was captured (no typing)
if args.count >= 3, args[1] == "--rectest" {
    let rec = Recorder()
    let cfg = Config.load()
    Task {
        let live = LiveTranscriber()
        live.start(cfg: cfg, model: cfg.liveModel)
        rec.onChunk = { live.sendAudio($0) }
        do { try rec.start() } catch { klog("rectest: start failed: \(error.localizedDescription)"); exit(1) }
        try? await Task.sleep(nanoseconds: UInt64((Double(args[2]) ?? 3) * 1_000_000_000))
        let secs = rec.stop()
        let wav = rec.wav
        let pcm = LiveTranscriber.pcm(fromWAV: wav)
        var peak: Int16 = 0
        pcm.withUnsafeBytes { raw in
            for v in raw.bindMemory(to: Int16.self) { let a = v == Int16.min ? Int16.max : abs(v); if a > peak { peak = a } }
        }
        let text = await live.finish(timeout: 3)
        klog(String(format: "rectest: %.1fs recorded, %d bytes, peak %d of 32767, live text: %@", secs, pcm.count, Int(peak), text ?? "(none)"))
        exit(0)
    }
    RunLoop.main.run()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
