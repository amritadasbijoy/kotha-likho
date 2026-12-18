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
            Section("২. Google Gemini") {
                SecureField("API কি", text: $m.cfg.sttKey)
                Picker("ভাষা", selection: $m.cfg.language) {
                    Text("বাংলা (বাংলাদেশ)").tag("bn-BD")
                    Text("English").tag("en-US")
                    Text("অটো-ডিটেক্ট").tag("")
                }
            }
            Section("নিজস্ব শব্দ (নাম, ব্র্যান্ড, যে শব্দ ভুল আসে; কমা দিয়ে বা আলাদা লাইনে)") {
                TextEditor(text: $m.cfg.vocabulary).frame(height: 54).font(.body)
            }
            Section("৩. মোড ও হটকি") {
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
            Section("৪. অন্যান্য") {
                Toggle("Mac চালু হলে Kotha Likho নিজে খুলবে", isOn: $m.cfg.startAtLogin)
                if Store.hasRecordings {
                    Button("আগে রেখে দেওয়া রেকর্ডিং মুছুন") { Store.deleteRecordings(); m.status = "রেকর্ডিং মুছে ফেলা হয়েছে।" }
                }
            }
            Section {
                HStack {
                    Button("সেভ") { m.save() }.keyboardShortcut(.defaultAction)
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
