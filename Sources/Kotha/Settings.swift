import AppKit
import AVFoundation
import SwiftUI

final class SettingsModel: ObservableObject {
    @Published var cfg = Config.load()
    @Published var status = ""
    @Published var busy = false
    @Published var capturing = 0          // 0 = none, 1 = dictation hotkey, 2 = English hotkey
    @Published var micOK = false
    @Published var axOK = false
    var onSave: ((Config) -> Void)?

    func refreshPermissions() {
        micOK = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        axOK = Paster.trusted
    }

    func save() {
        cfg.save()
        onSave?(cfg)
        status = "সেভ হয়েছে ✓"
    }

    func testFix() {
        save()
        busy = true; status = "পরীক্ষা চলছে…"
        let c = cfg
        Task { @MainActor in
            do {
                let out = try await API.rewrite(cfg: c, system: Prompts.fix, text: "আমি কালকে ক্লায়েন্টকে ভিডিওটা পাঠাই দিব মানে হচ্ছে যে সকালে")
                status = "ঠিক করার ধাপ কাজ করছে ✓\n\(out)"
            } catch { status = "সমস্যা: \(error.localizedDescription)" }
            busy = false
        }
    }

    func testMic() {
        save()
        busy = true; status = "🎙 ৫ সেকেন্ড বাংলায় কিছু বলুন…"
        let c = cfg
        AVCaptureDevice.requestAccess(for: .audio) { ok in
            Task { @MainActor in
                self.refreshPermissions()
                guard ok else { self.status = "মাইক্রোফোনের অনুমতি নেই।"; self.busy = false; return }
                let rec = Recorder()
                do {
                    try rec.start()
                    try await Task.sleep(nanoseconds: 5_000_000_000)
                    _ = rec.stop()
                    self.status = "⏳ লেখা হচ্ছে…"
                    let t0 = Date()
                    let text = try await API.transcribe(cfg: c, audio: rec.wav)
                    self.status = String(format: "কথা থেকে লেখা কাজ করছে ✓ (%.1f সেকেন্ড)\n%@", Date().timeIntervalSince(t0), text)
                } catch { self.status = "সমস্যা: \(error.localizedDescription)" }
                self.busy = false
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var m: SettingsModel
    let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("১. অনুমতি") {
                permissionRow("মাইক্রোফোন", ok: m.micOK, pane: "Privacy_Microphone")
                permissionRow("Accessibility (লেখা বসানোর জন্য)", ok: m.axOK, pane: "Privacy_Accessibility")
            }
            Section("২. কথা থেকে লেখা (Speech-to-Text)") {
                Picker("প্রোভাইডার", selection: $m.cfg.sttProvider) {
                    Text("Google Gemini").tag("gemini")
                    Text("OpenAI-compatible (Groq, OpenAI…)").tag("openai")
                }
                if m.cfg.sttProvider == "openai" {
                    TextField("Base URL", text: $m.cfg.sttBaseURL)
                }
                SecureField("API কি", text: $m.cfg.sttKey)
                TextField("মডেল", text: $m.cfg.sttModel)
                Toggle("লাইভ মোড: বলার সময়ই লেখা তৈরি হয় (দ্রুত)", isOn: $m.cfg.liveMode)
                Picker("ভাষা", selection: $m.cfg.language) {
                    Text("বাংলা (বাংলাদেশ)").tag("bn-BD")
                    Text("English").tag("en-US")
                    Text("অটো-ডিটেক্ট").tag("")
                }
            }
            Section("নিজস্ব শব্দ (নাম, ব্র্যান্ড, যে শব্দ ভুল আসে; কমা দিয়ে বা আলাদা লাইনে)") {
                TextEditor(text: $m.cfg.vocabulary).frame(height: 54).font(.body)
            }
            Section("৩. ঠিক করা ও ইংরেজি (LLM)") {
                Picker("প্রোভাইডার", selection: $m.cfg.llmProvider) {
                    Text("Google Gemini").tag("gemini")
                    Text("OpenAI-compatible (River, Groq…)").tag("openai")
                }
                if m.cfg.llmProvider == "openai" {
                    TextField("Base URL", text: $m.cfg.llmBaseURL)
                }
                SecureField(m.cfg.llmProvider == "gemini" ? "API কি (খালি রাখলে উপরের কি চলবে)" : "API কি", text: $m.cfg.llmKey)
                TextField("মডেল", text: $m.cfg.llmModel)
            }
            Section("৪. মোড ও হটকি") {
                Picker("মোড", selection: $m.cfg.mode) {
                    Text("ম্যানুয়াল (যা বলি তাই)").tag("manual")
                    Text("অটো (নিজে ঠিক হবে)").tag("auto")
                }
                Toggle("ম্যানুয়াল মোডে দাঁড়ি-কমা বসানো (শব্দ বদলায় না, ২–৪ সেকেন্ড বেশি লাগে)", isOn: $m.cfg.punctuate)
                hotkeyRow("বাংলা ডিক্টেশন", slot: 1,
                          text: HotKeys.describe(keyCode: m.cfg.dictateKeyCode, mods: m.cfg.dictateMods))
                hotkeyRow("ক্লায়েন্ট ইংলিশ", slot: 2,
                          text: HotKeys.describe(keyCode: m.cfg.englishKeyCode, mods: m.cfg.englishMods))
                Toggle("এক কি চেপে ধরে বলা: ডান Option = বাংলা, ডান Command = ইংরেজি", isOn: $m.cfg.holdKeys)
                Text("চেপে ধরে বলুন, ছাড়লে লেখা বসবে। উপরের হটকিগুলো একবার চেপে শুরু, আবার চেপে শেষও করা যায়।")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("৫. অন্যান্য") {
                Toggle("Mac চালু হলে Kotha Likho নিজে খুলবে", isOn: $m.cfg.startAtLogin)
                Toggle("শেষ ২০টা রেকর্ডিং এই Mac-এ রেখে দাও (মান যাচাইয়ের জন্য)", isOn: $m.cfg.keepAudio)
                HStack {
                    Button("রেকর্ডিং ফোল্ডার খুলুন") { NSWorkspace.shared.open(Store.recordingsDir) }
                    Button("সব রেকর্ডিং মুছুন") { Store.deleteRecordings(); m.status = "রেকর্ডিং মুছে ফেলা হয়েছে।" }
                }
            }
            Section {
                HStack {
                    Button("সেভ") { m.save() }.keyboardShortcut(.defaultAction)
                    Button("মাইক দিয়ে পরীক্ষা") { m.testMic() }.disabled(m.busy)
                    Button("ঠিক করা পরীক্ষা") { m.testFix() }.disabled(m.busy)
                }
                if !m.status.isEmpty {
                    Text(m.status).font(.callout).textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 760)
        .onAppear { m.refreshPermissions() }
        .onReceive(timer) { _ in m.refreshPermissions() }
    }

    func permissionRow(_ title: String, ok: Bool, pane: String) -> some View {
        HStack {
            Text(ok ? "✅" : "⚠️")
            Text(title)
            Spacer()
            if !ok {
                Button("Settings খুলুন") {
                    if pane == "Privacy_Microphone" { AVCaptureDevice.requestAccess(for: .audio) { _ in } }
                    else { Paster.askAccessibility() }
                    if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                        NSWorkspace.shared.open(u)
                    }
                }
            }
        }
    }

    func hotkeyRow(_ title: String, slot: Int, text: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(m.capturing == slot ? "নতুন কি চাপুন…" : text).monospaced()
            Button(m.capturing == slot ? "বাতিল" : "বদলান") {
                m.capturing = m.capturing == slot ? 0 : slot
            }
        }
    }
}

final class SettingsWindow: NSObject, NSWindowDelegate {
    let model = SettingsModel()
    private var window: NSWindow?
    private var monitor: Any?

    func show() {
        model.cfg = Config.load()
        model.refreshPermissions()
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(m: model)))
            w.title = "Kotha Likho (কথা লিখো) — Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                guard let self, self.model.capturing != 0 else { return e }
                if e.keyCode == 53 { self.model.capturing = 0; return nil }   // Esc cancels
                let mods = HotKeys.carbonMods(e.modifierFlags)
                guard mods & UInt32(0x1000 | 0x0800 | 0x0100) != 0 else {
                    self.model.status = "হটকিতে Control, Option বা Command এর অন্তত একটা থাকতে হবে।"
                    return nil
                }
                if self.model.capturing == 1 {
                    self.model.cfg.dictateKeyCode = UInt32(e.keyCode); self.model.cfg.dictateMods = mods
                } else {
                    self.model.cfg.englishKeyCode = UInt32(e.keyCode); self.model.cfg.englishMods = mods
                }
                self.model.capturing = 0
                self.model.save()
                return nil
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
