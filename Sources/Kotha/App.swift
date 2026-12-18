import AppKit
import AVFoundation

enum Kind { case bangla, english }

final class AppDelegate: NSObject, NSApplicationDelegate {
    var cfg = Config.load()
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let recorder = Recorder()
    let settings = SettingsWindow()

    var recording = false
    var working = false
    var kind: Kind = .bangla
    var pressedAt = Date()
    var stopOnRelease = false
    var modHeld: UInt16?        // modifier key currently held for hold-to-talk
    var monitors: [Any] = []
    var live: LiveTranscriber?   // live streaming session for the current recording
    var lastRaw = ""            // last text typed in manual mode (for the Fix button)

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMainMenu()
        setIcon("mic")
        rebuildMenu()
        registerHotkeys()
        installHoldKeys()
        Store.setStartAtLogin(cfg.startAtLogin)
        settings.model.onSave = { [weak self] c in
            self?.cfg = c
            Store.setStartAtLogin(c.startAtLogin)
            self?.registerHotkeys()
            self?.rebuildMenu()
        }
        HUD.shared.onFix = { [weak self] in self?.fixLast() }
        klog("Kotha started; accessibility trusted = \(Paster.trusted)")
        if !Paster.trusted { Paster.askAccessibility() }   // adds Kotha to the Accessibility list
        if cfg.sttKey.isEmpty || !Paster.trusted { settings.show() }
    }

    // An Edit menu is required for ⌘V / ⌘C to work inside the Settings text fields.
    func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Kotha Likho", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    /// Menu bar icon in Bangladesh flag colours: green with a red disc.
    /// While recording it turns red with a white disc, so it is obvious the mic is on.
    func setIcon(_ symbol: String) {
        let recordingNow = symbol == "mic.fill"
        let size = NSSize(width: 26, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            let green = NSColor(red: 0.00, green: 0.42, blue: 0.31, alpha: 1)
            let red = NSColor(red: 0.96, green: 0.16, blue: 0.25, alpha: 1)
            (recordingNow ? red : green).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4).fill()
            (recordingNow ? NSColor.white : red).setFill()
            let d: CGFloat = 14
            let disc = NSRect(x: rect.midX - d / 2, y: rect.midY - d / 2, width: d, height: d)
            NSBezierPath(ovalIn: disc).fill()
            // The letter ক in the middle of the disc.
            let font = NSFont(name: "Kohinoor Bangla Bold", size: 10) ?? NSFont(name: "Kohinoor Bangla Semibold", size: 10)
                ?? NSFont.boldSystemFont(ofSize: 10)
            let text = NSAttributedString(string: "ক", attributes: [
                .font: font, .foregroundColor: recordingNow ? red : NSColor.white,
            ])
            let ts = text.size()
            text.draw(at: NSPoint(x: disc.midX - ts.width / 2, y: disc.midY - ts.height / 2 + 0.5))
            return true
        }
        img.isTemplate = false
        img.accessibilityDescription = recordingNow ? "Kotha Likho (রেকর্ড হচ্ছে)" : "Kotha Likho"
        statusItem.button?.image = img
    }

    func rebuildMenu() {
        let menu = NSMenu()
        let manual = NSMenuItem(title: "ম্যানুয়াল — যা বলি তাই", action: #selector(setManual), keyEquivalent: "")
        manual.state = cfg.mode == "manual" ? .on : .off
        let auto = NSMenuItem(title: "অটো — নিজে ঠিক হবে", action: #selector(setAuto), keyEquivalent: "")
        auto.state = cfg.mode == "auto" ? .on : .off
        menu.addItem(manual); menu.addItem(auto)
        menu.addItem(.separator())
        let d = NSMenuItem(title: "বাংলা ডিক্টেশন:  \(HotKeys.describe(keyCode: cfg.dictateKeyCode, mods: cfg.dictateMods))", action: nil, keyEquivalent: "")
        let e = NSMenuItem(title: "ক্লায়েন্ট ইংলিশ:  \(HotKeys.describe(keyCode: cfg.englishKeyCode, mods: cfg.englishMods))", action: nil, keyEquivalent: "")
        d.isEnabled = false; e.isEnabled = false
        menu.addItem(d); menu.addItem(e)
        if cfg.holdKeys {
            let h = NSMenuItem(title: "চেপে ধরে বলুন:  ডান ⌥ = বাংলা,  ডান ⌘ = ইংরেজি", action: nil, keyEquivalent: "")
            h.isEnabled = false
            menu.addItem(h)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "✨ শেষ লেখাটা ঠিক করো", action: #selector(fixLastMenu), keyEquivalent: ""))
        let hist = Store.history()
        if !hist.isEmpty {
            let item = NSMenuItem(title: "হিস্ট্রি (ক্লিক করলে কপি হবে)", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for (i, e) in hist.enumerated() {
                let line = e.text.replacingOccurrences(of: "\n", with: " ")
                let m = NSMenuItem(title: line.count > 48 ? String(line.prefix(48)) + "…" : line, action: #selector(copyHistory(_:)), keyEquivalent: "")
                m.tag = i
                m.target = self
                sub.addItem(m)
            }
            item.submenu = sub
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Kotha Likho", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
        statusItem.menu = menu
    }

    @objc func setManual() { cfg.mode = "manual"; cfg.save(); rebuildMenu() }
    @objc func setAuto() { cfg.mode = "auto"; cfg.save(); rebuildMenu() }
    @objc func openSettings() { settings.show() }
    @objc func fixLastMenu() { fixLast() }
    @objc func copyHistory(_ sender: NSMenuItem) {
        let hist = Store.history()
        guard sender.tag < hist.count else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hist[sender.tag].text, forType: .string)
        HUD.shared.show("কপি হয়েছে, ⌘V চাপুন", hideAfter: 2)
    }

    func registerHotkeys() {
        HotKeys.register(id: 1, keyCode: cfg.dictateKeyCode, mods: cfg.dictateMods) { [weak self] p in self?.hotkey(.bangla, p) }
        HotKeys.register(id: 2, keyCode: cfg.englishKeyCode, mods: cfg.englishMods) { [weak self] p in self?.hotkey(.english, p) }
    }

    // MARK: - Hold a single key: right Option = Bangla, right Command = client English

    func installHoldKeys() {
        let handler: (NSEvent) -> Void = { [weak self] e in self?.holdEvent(e) }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: handler) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: { e in handler(e); return e }) { monitors.append(l) }
    }

    func holdEvent(_ e: NSEvent) {
        guard cfg.holdKeys else { return }
        if e.type == .keyDown {
            // The key is being used as a normal modifier (e.g. Option+letter): not dictation.
            if modHeld != nil { modHeld = nil; if recording { cancel() } }
            return
        }
        let flags = e.modifierFlags.intersection([.command, .option, .control, .shift])
        if modHeld == nil {
            guard !recording, !working else { return }
            if e.keyCode == 61, flags == [.option] { modHeld = 61; kind = .bangla; pressedAt = Date(); start() }
            else if e.keyCode == 54, flags == [.command] { modHeld = 54; kind = .english; pressedAt = Date(); start() }
        } else if e.keyCode == modHeld {
            modHeld = nil
            if recording { finish() }
        } else {
            modHeld = nil
            if recording { cancel() }
        }
    }

    func cancel() {
        live?.cancel()
        live = nil
        _ = recorder.stop()
        recording = false
        setIcon("mic")
        HUD.shared.hide()
    }

    // MARK: - Hold to talk, or tap to start / tap to stop

    func hotkey(_ k: Kind, _ pressed: Bool) {
        if pressed {
            if recording { stopOnRelease = true; return }
            if working { return }
            kind = k
            pressedAt = Date()
            stopOnRelease = false
            start()
        } else {
            guard recording else { return }
            if stopOnRelease || Date().timeIntervalSince(pressedAt) > 0.6 { finish() }
        }
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            HUD.shared.show("মাইক্রোফোনের অনুমতি দিন, তারপর আবার চেষ্টা করুন।", hideAfter: 5)
            return
        default:
            HUD.shared.show("মাইক্রোফোনের অনুমতি নেই। Settings খুলে অনুমতি দিন।", hideAfter: 5)
            settings.show()
            return
        }
        // Live mode: audio is sent while you speak, so the text is ready sooner.
        live = nil
        recorder.onChunk = nil
        if cfg.liveMode, cfg.sttProvider == "gemini", !cfg.sttKey.isEmpty {
            let l = LiveTranscriber()
            l.onUpdate = { text in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.recording, !text.isEmpty else { return }
                    HUD.shared.show("🎙 " + (text.count > 60 ? "…" + String(text.suffix(60)) : text))
                }
            }
            l.start(cfg: cfg, model: cfg.liveModel)
            live = l
            recorder.onChunk = { [weak l] data in l?.sendAudio(data) }
        }
        do {
            try recorder.start()
            recording = true
            klog("recording started\(live != nil ? " (live)" : "")")
            setIcon("mic.fill")
            HUD.shared.show(kind == .english ? "🎙 শুনছি… (ইংরেজিতে লিখব)" : "🎙 শুনছি…")
        } catch {
            HUD.shared.show("সমস্যা: \(error.localizedDescription)", hideAfter: 5)
        }
    }

    func finish() {
        let seconds = recorder.stop()
        recording = false
        setIcon("mic")
        let session = live
        live = nil
        guard seconds >= 0.5 else { session?.cancel(); HUD.shared.hide(); return }
        let audio = recorder.wav
        working = true
        HUD.shared.show("⏳ লিখছি…")
        let c = cfg, k = kind
        let t0 = Date()
        Task { @MainActor in
            defer { self.working = false }
            do {
                var raw = ""
                if let session, let t = await session.finish() {
                    raw = t
                    klog(String(format: "transcribe (live): %.1fs", Date().timeIntervalSince(t0)))
                } else {
                    if session != nil { klog("live gave nothing, using the normal model") }
                    raw = try await API.transcribe(cfg: c, audio: audio)
                    klog(String(format: "transcribe: %.1fs", Date().timeIntervalSince(t0)))
                }
                guard !raw.isEmpty else { HUD.shared.show("কোনো কথা ধরা পড়েনি।", hideAfter: 3); return }
                var out = raw
                var note = ""
                if k == .english {
                    HUD.shared.show("⏳ ইংরেজিতে লিখছি…")
                    out = try await API.rewrite(cfg: c, system: Prompts.english, text: raw)
                } else if c.mode == "manual" && c.punctuate {
                    let t1 = Date()
                    out = await API.punctuate(cfg: c, text: raw)
                    klog(String(format: "punctuate: %.1fs", Date().timeIntervalSince(t1)))
                } else if c.mode == "auto" {
                    do { out = try await API.rewrite(cfg: c, system: Prompts.fix, text: raw) }
                    catch { note = " (ঠিক করা যায়নি, হুবহু বসানো হলো)"; klog("auto-fix failed: \(error.localizedDescription)") }
                }
                klog(String(format: "dictation ok: %.1fs audio, %.1fs total, %d chars", seconds, Date().timeIntervalSince(t0), out.count))
                Store.add(text: out, raw: raw, mode: k == .english ? "english" : c.mode, audio: c.keepAudio ? audio : nil)
                self.rebuildMenu()
                self.deliver(out, raw: raw, offerFix: k == .bangla && (c.mode == "manual" || !note.isEmpty), note: note)
            } catch {
                HUD.shared.show("সমস্যা: \(error.localizedDescription)", hideAfter: 8)
            }
        }
    }

    func deliver(_ text: String, raw: String, offerFix: Bool, note: String) {
        lastRaw = offerFix ? raw : ""
        if Paster.paste(text) {
            if offerFix { HUD.shared.show("বসানো হয়েছে" + note, fix: true, hideAfter: 8) }
            else { HUD.shared.show("✓ বসানো হয়েছে" + note, hideAfter: 1.5) }
        } else {
            Paster.askAccessibility()
            HUD.shared.show("Accessibility অনুমতি নেই। লেখা কপি করা আছে, ⌘V চাপুন।", hideAfter: 8)
        }
    }

    // MARK: - Fix button (manual mode): replace what was just typed with the corrected text

    func fixLast() {
        guard !lastRaw.isEmpty, !working else {
            HUD.shared.show("ঠিক করার মতো নতুন লেখা নেই।", hideAfter: 3); return
        }
        let raw = lastRaw, c = cfg
        working = true
        HUD.shared.show("⏳ ঠিক করছি…")
        Task { @MainActor in
            defer { self.working = false }
            do {
                let fixed = try await API.rewrite(cfg: c, system: Prompts.fix, text: raw)
                self.lastRaw = ""
                Paster.undo()                                  // remove the raw text just pasted
                try await Task.sleep(nanoseconds: 250_000_000)
                Paster.paste(fixed)
                HUD.shared.show("✓ ঠিক করা হয়েছে", hideAfter: 1.5)
            } catch {
                HUD.shared.show("সমস্যা: \(error.localizedDescription)", hideAfter: 8)
            }
        }
    }
}
