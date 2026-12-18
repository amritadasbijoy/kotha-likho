import AppKit
import AVFoundation
import Carbon.HIToolbox

// MARK: - Microphone recording (16 kHz mono, 16-bit), delivered in small chunks while recording

final class Recorder {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    private let queue = DispatchQueue(label: "bd.amrita.kotha.recorder")
    private var pcm = Data()
    /// Called on the audio thread with each new piece of 16 kHz PCM (used for live streaming).
    var onChunk: ((Data) -> Void)?

    func start() throws {
        queue.sync { pcm = Data() }
        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0, inFormat.channelCount > 0 else { throw AppError("মাইক্রোফোন পাওয়া যায়নি।") }
        converter = AVAudioConverter(from: inFormat, to: outFormat)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: inFormat) { [weak self] buf, _ in self?.process(buf) }
        engine.prepare()
        try engine.start()
    }

    private func process(_ buf: AVAudioPCMBuffer) {
        guard let converter else { return }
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
        queue.sync { pcm.append(data) }
        onChunk?(data)
    }

    /// Stops and returns the recorded length in seconds.
    func stop() -> TimeInterval {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        onChunk = nil
        return Double(queue.sync { pcm.count }) / 32000
    }

    /// The whole recording as a WAV file.
    var wav: Data {
        let body = queue.sync { pcm }
        var h = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; h.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; h.append(Data(bytes: &x, count: 2)) }
        h.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + body.count)); h.append("WAVE".data(using: .ascii)!)
        h.append("fmt ".data(using: .ascii)!); u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
        h.append("data".data(using: .ascii)!); u32(UInt32(body.count))
        return h + body
    }
}

// MARK: - Global hotkeys (press + release), no Accessibility permission needed

enum HotKeys {
    private static var handlers: [UInt32: (Bool) -> Void] = [:]
    private static var refs: [UInt32: EventHotKeyRef] = [:]
    private static var installed = false

    static func register(id: UInt32, keyCode: UInt32, mods: UInt32, handler: @escaping (Bool) -> Void) {
        if !installed {
            installed = true
            var types = [
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
            ]
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hk = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                HotKeys.fire(hk.id, pressed)
                return noErr
            }, 2, &types, nil, nil)
        }
        if let old = refs[id] { UnregisterEventHotKey(old); refs[id] = nil }
        handlers[id] = handler
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x4B4F5448), id: id)   // 'KOTH'
        let status = RegisterEventHotKey(keyCode, mods, hkID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref { refs[id] = ref } else { klog("hotkey \(id) register failed: \(status)") }
    }

    static func fire(_ id: UInt32, _ pressed: Bool) { handlers[id]?(pressed) }

    static func carbonMods(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    static func describe(keyCode: UInt32, mods: UInt32) -> String {
        var s = ""
        if mods & UInt32(controlKey) != 0 { s += "⌃" }
        if mods & UInt32(optionKey) != 0 { s += "⌥" }
        if mods & UInt32(shiftKey) != 0 { s += "⇧" }
        if mods & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + " " + keyName(keyCode)
    }

    static func keyName(_ code: UInt32) -> String {
        let special: [UInt32: String] = [
            49: "Space", 36: "Return", 48: "Tab", 53: "Esc", 51: "Delete",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12", 123: "←", 124: "→", 125: "↓", 126: "↑",
        ]
        if let n = special[code] { return n }
        let letters: [UInt32: String] = [
            0: "A", 11: "B", 8: "C", 2: "D", 14: "E", 3: "F", 5: "G", 4: "H", 34: "I", 38: "J", 40: "K",
            37: "L", 46: "M", 45: "N", 31: "O", 35: "P", 12: "Q", 15: "R", 1: "S", 17: "T", 32: "U",
            9: "V", 13: "W", 7: "X", 16: "Y", 6: "Z", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5",
            22: "6", 26: "7", 28: "8", 25: "9", 29: "0", 50: "`", 27: "-", 24: "=", 33: "[", 30: "]",
            41: ";", 39: "'", 43: ",", 47: ".", 44: "/", 42: "\\",
        ]
        return letters[code] ?? "Key \(code)"
    }
}

// MARK: - Typing into the focused app (clipboard + ⌘V)

enum Paster {
    static var trusted: Bool { AXIsProcessTrusted() }

    static func askAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    private static func key(_ code: CGKeyCode, command: Bool) {
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            e?.flags = command ? .maskCommand : []
            e?.post(tap: .cghidEventTap)
        }
    }

    /// Puts `text` at the cursor of the frontmost app. Returns false if it could only be copied.
    @discardableResult
    static func paste(_ text: String) -> Bool {
        let pb = NSPasteboard.general
        let old = pb.string(forType: .string)
        pb.clearContents()
        pb.setString(text, forType: .string)
        guard trusted else { return false }
        key(9, command: true)   // ⌘V
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if pb.string(forType: .string) == text, let old {
                pb.clearContents()
                pb.setString(old, forType: .string)
            }
        }
        return true
    }

    static func undo() { key(6, command: true) }   // ⌘Z
}
