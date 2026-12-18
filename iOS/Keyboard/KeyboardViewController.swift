import UIKit

/// The Kotha Likho keyboard: a big microphone button plus a few basic keys.
/// It never touches the microphone or the network itself; the main app does that.
final class KeyboardViewController: UIInputViewController {
    private let statusLabel = UILabel()
    private let micButton = UIButton(type: .system)
    private let langButton = UIButton(type: .system)
    private let globeButton = UIButton(type: .system)
    private var recording = false
    private var english = false
    private var lastResultID = ""
    /// The last text this keyboard typed, so it can be removed or corrected.
    private var lastInserted = ""
    /// Text sent to the app for ✨ correction, and whether it was a selection.
    private var pendingFix: (text: String, selection: Bool, mode: String, original: String)?
    /// After a fix or translation: what was typed, and the original, so ↶ can bring the original back.
    private var undoRestore: (inserted: String, original: String)?
    private var panCarry: CGFloat = 0
    private let typing = TypingPanel()
    private let history = HistoryPanel()
    private var voiceStack: UIStackView!

    override func viewDidLoad() {
        super.viewDidLoad()
        lastResultID = Bridge.defaults.string(forKey: Bridge.resultIDKey) ?? ""
        english = Bridge.defaults.string(forKey: Bridge.kindKey) == "english"
        buildUI()
        Bridge.observe(Bridge.resultNote) { [weak self] in self?.gotResult() }
        Bridge.observe(Bridge.stateNote) { [weak self] in self?.refreshState() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        recording = false
        updateUI()
        Bridge.post(Bridge.shownNote)
        typing.refresh()
        showTyping(Bridge.defaults.bool(forKey: "typingMode"))
        status(hasFullAccess ? (Bridge.sessionAlive ? "মাইক চাপুন, বলুন, আবার চাপুন" : "মাইক চাপলে অ্যাপ এক মুহূর্তের জন্য খুলবে")
                             : "Settings-এ Kotha Likho → Allow Full Access চালু করুন")
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if recording { Bridge.post(Bridge.cancelNote); recording = false }
        Bridge.post(Bridge.hiddenNote)
        typing.commit()
        history.isHidden = true
    }

    // MARK: - UI

    private func key(_ title: String, _ action: Selector, wide: Bool = false) -> UIButton {
        let b = RepeatButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 18, weight: .medium)
        b.backgroundColor = .secondarySystemBackground
        b.setTitleColor(.label, for: .normal)
        b.layer.cornerRadius = 8
        b.addTarget(self, action: action, for: .touchUpInside)
        b.addKeyFeedback()
        b.heightAnchor.constraint(equalToConstant: 46).isActive = true
        if !wide { b.widthAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true }
        return b
    }

    private func buildUI() {
        view.heightAnchor.constraint(equalToConstant: 260).isActive = true

        statusLabel.font = .systemFont(ofSize: 14)
        statusLabel.textColor = .secondaryLabel
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 2
        statusLabel.lineBreakMode = .byTruncatingHead   // live text: keep the newest words in view

        micButton.setImage(UIImage(systemName: "mic.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 34)), for: .normal)
        micButton.tintColor = .white
        micButton.layer.cornerRadius = 40
        micButton.widthAnchor.constraint(equalToConstant: 80).isActive = true
        micButton.heightAnchor.constraint(equalToConstant: 80).isActive = true
        micButton.addTarget(self, action: #selector(micTapped), for: .touchUpInside)
        micButton.addAction(UIAction { _ in Feedback.mic() }, for: .touchDown)

        langButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        langButton.backgroundColor = .secondarySystemBackground
        langButton.layer.cornerRadius = 8
        langButton.heightAnchor.constraint(equalToConstant: 46).isActive = true
        langButton.widthAnchor.constraint(equalToConstant: 72).isActive = true
        langButton.addTarget(self, action: #selector(langTapped), for: .touchUpInside)
        langButton.addKeyFeedback()

        globeButton.setImage(UIImage(systemName: "globe"), for: .normal)
        globeButton.tintColor = .label
        globeButton.backgroundColor = .secondarySystemBackground
        globeButton.layer.cornerRadius = 8
        globeButton.widthAnchor.constraint(equalToConstant: 52).isActive = true
        globeButton.heightAnchor.constraint(equalToConstant: 46).isActive = true
        globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        let left = repeating("◀") { [weak self] in self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: -1) }
        let right = repeating("▶") { [weak self] in self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: 1) }
        let undo = key("↶ মুছো", #selector(undoTapped))
        let fix = key("✨ ঠিক করো", #selector(fixTapped))
        let translate = key("🔤 ইংরেজি", #selector(translateTapped))
        let again = key("🔁", #selector(rewriteTapped))
        again.widthAnchor.constraint(equalToConstant: 44).isActive = true
        fix.setTitle("✨ ঠিক", for: .normal)
        let fixRow = UIStackView(arrangedSubviews: [fix, again])
        fixRow.spacing = 6
        translate.setTitleColor(.systemBlue, for: .normal)
        for b in [undo, fix, translate] { b.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold) }
        let histKey = key("🕘", #selector(historyTapped))
        let arrows = UIStackView(arrangedSubviews: [left, histKey, right])
        arrows.spacing = 6
        arrows.distribution = .fillEqually
        let leftCol = UIStackView(arrangedSubviews: [undo, arrows])
        let rightCol = UIStackView(arrangedSubviews: [fixRow, translate])
        for c in [leftCol, rightCol] {
            c.axis = .vertical; c.spacing = 6
            c.widthAnchor.constraint(equalToConstant: 118).isActive = true
        }

        let micRow = UIStackView(arrangedSubviews: [leftCol, micButton, rightCol])
        micRow.alignment = .center
        micRow.distribution = .equalSpacing

        let space = key("স্পেস  ⟷", #selector(spaceTapped), wide: true)
        space.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(spacePan(_:))))
        let backspace = repeating("⌫") { [weak self] in self?.textDocumentProxy.deleteBackward() }
        let typeKey = key("⌨︎", #selector(typeTapped))
        let bottom = UIStackView(arrangedSubviews: [globeButton, typeKey, langButton, space, backspace,
                                                    key("↵", #selector(returnTapped))])
        bottom.spacing = 6
        bottom.distribution = .fill
        bottom.arrangedSubviews[2].setContentHuggingPriority(.defaultLow, for: .horizontal)

        let stack = UIStackView(arrangedSubviews: [statusLabel, micRow, bottom])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        voiceStack = stack
        typing.host = self
        typing.isHidden = true
        typing.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(typing)
        history.isHidden = true
        history.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(history)
        for v in [typing, history] {
            NSLayoutConstraint.activate([
                v.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                v.topAnchor.constraint(equalTo: view.topAnchor),
                v.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
        }
        history.onClose = { [weak self] in self?.history.isHidden = true }
        history.onPick = { [weak self] text in
            guard let self else { return }
            self.typing.commit()
            self.textDocumentProxy.insertText(text)
            self.lastInserted = text
            self.undoRestore = nil
            self.history.isHidden = true
            self.status("✓ আগের লেখা বসানো হয়েছে")
        }
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -8),
        ])
        updateUI()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        globeButton.isHidden = !needsInputModeSwitchKey
    }

    private func updateUI() {
        // Bangladesh flag colours: green when ready, red while listening.
        micButton.backgroundColor = recording ? UIColor(red: 0.96, green: 0.16, blue: 0.25, alpha: 1)
                                              : UIColor(red: 0.00, green: 0.42, blue: 0.31, alpha: 1)
        micButton.setImage(UIImage(systemName: recording ? "stop.fill" : "mic.fill",
                                   withConfiguration: UIImage.SymbolConfiguration(pointSize: 30)), for: .normal)
        langButton.setTitle(english ? "EN" : "বাংলা", for: .normal)
        langButton.setTitleColor(english ? .systemBlue : .label, for: .normal)
    }

    // MARK: - Actions

    @objc private func micTapped() {
        guard hasFullAccess else {
            status("Settings → General → Keyboard → Keyboards → Kotha Likho → Allow Full Access")
            return
        }
        if recording {
            recording = false
            Bridge.post(Bridge.stopNote)
            status("লিখছি…")
            updateUI()
            return
        }
        guard Bridge.sessionAlive else { openApp(); return }
        Bridge.defaults.set(english ? "english" : "bangla", forKey: Bridge.kindKey)
        Bridge.post(Bridge.startNote)
        recording = true
        status(english ? "শুনছি… (ইংরেজিতে লিখব) — শেষ হলে আবার চাপুন" : "শুনছি… শেষ হলে আবার চাপুন")
        updateUI()
    }

    @objc private func langTapped() {
        english.toggle()
        Bridge.defaults.set(english ? "english" : "bangla", forKey: Bridge.kindKey)
        updateUI()
    }

    @objc private func typeTapped() { showTyping(true) }
    @objc private func historyTapped() { showHistory() }

    func showHistory() {
        typing.commit()
        history.reload()
        history.isHidden = false
    }

    /// Switches between the voice panel and the typing keyboard (remembered for next time).
    func showTyping(_ on: Bool) {
        if !on { typing.commit() }
        if on && recording { Bridge.post(Bridge.cancelNote); recording = false; updateUI() }
        voiceStack.isHidden = on
        typing.isHidden = !on
        Bridge.defaults.set(on, forKey: "typingMode")
    }

    @objc private func spaceTapped() { textDocumentProxy.insertText(" ") }
    @objc private func returnTapped() { textDocumentProxy.insertText("\n") }

    /// A key that acts once on touch-down and keeps acting while held (⌫, ◀, ▶).
    private func repeating(_ title: String, _ act: @escaping () -> Void) -> UIButton {
        let b = key(title, #selector(noop)) as! RepeatButton
        b.onRepeat = act
        return b
    }
    @objc private func noop() {}

    /// Slide a finger along the space bar to move the cursor, like Apple's keyboard.
    @objc private func spacePan(_ g: UIPanGestureRecognizer) {
        if g.state == .began { panCarry = 0 }
        panCarry += g.translation(in: view).x
        g.setTranslation(.zero, in: view)
        let step: CGFloat = 9
        while abs(panCarry) >= step {
            textDocumentProxy.adjustTextPosition(byCharacterOffset: panCarry > 0 ? 1 : -1)
            panCarry -= panCarry > 0 ? step : -step
        }
    }

    /// ↶: removes the last dictated text, if it is still just before the cursor.
    @objc private func undoTapped() {
        if let u = undoRestore, (textDocumentProxy.documentContextBeforeInput ?? "").hasSuffix(u.inserted), removeBeforeCursor(u.inserted) {
            textDocumentProxy.insertText(u.original)
            undoRestore = nil
            lastInserted = u.original
            status("আগের লেখা ফিরিয়ে দিলাম")
            return
        }
        guard !lastInserted.isEmpty else { status("মোছার মতো কিছু নেই"); return }
        if removeBeforeCursor(lastInserted) {
            lastInserted = ""
            status("শেষ লেখাটা মুছে দিয়েছি")
        } else {
            status("শেষ লেখাটা কার্সরের ঠিক আগে নেই — কার্সর লেখার শেষে আনুন")
        }
    }

    @objc private func fixTapped() { rewrite("fix") }
    @objc private func translateTapped() { rewrite("english") }
    @objc private func rewriteTapped() { rewrite("rewrite") }

    /// ✨ fix or 🔤 English. Works on the selected text; otherwise on the last dictated text (fix)
    /// or the whole paragraph before the cursor (English: so typed and spoken Bangla both work).
    func rewrite(_ mode: String) {
        typing.commit()
        guard hasFullAccess else { status("Allow Full Access চালু করুন"); return }
        guard Bridge.sessionAlive else { openApp(); return }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let paragraph = before.components(separatedBy: "\n").last ?? ""
        let selected = textDocumentProxy.selectedText ?? ""
        if mode == "rewrite", selected.isEmpty, let u = undoRestore, before.hasSuffix(u.inserted) {
            // 🔁 again: rewrite the last version once more; ↶ still brings back the very first text.
            pendingFix = (u.inserted, false, mode, u.original)
        } else if !selected.isEmpty {
            pendingFix = (selected, true, mode, selected)
        } else if mode != "english", !lastInserted.isEmpty, before.hasSuffix(lastInserted) {
            pendingFix = (lastInserted, false, mode, lastInserted)
        } else if !paragraph.trimmingCharacters(in: .whitespaces).isEmpty {
            pendingFix = (paragraph, false, mode, paragraph)
        } else {
            status(mode == "english" ? "ইংরেজি করার মতো লেখা নেই — আগে বাংলায় লিখুন বা বলুন" : "যেটা ঠিক করবেন সেটা সিলেক্ট করুন, বা নতুন করে বলুন")
            return
        }
        Bridge.defaults.set(pendingFix!.text, forKey: Bridge.fixTextKey)
        Bridge.defaults.set(mode, forKey: Bridge.fixModeKey)
        Bridge.post(Bridge.fixNote)
        status(mode == "english" ? "🔤 ইংরেজি করছি…" : mode == "rewrite" ? "🔁 নতুন করে লিখছি…" : "✨ ঠিক করছি…")
    }

    /// Shows a message on whichever panel is visible.
    private func status(_ text: String) {
        statusLabel.text = text
        typing.showStatus(text)
    }

    /// Deletes `text` from just before the cursor. Returns false (and changes nothing) if it is not there.
    private func removeBeforeCursor(_ text: String) -> Bool {
        let proxy = textDocumentProxy
        guard let before = proxy.documentContextBeforeInput, before.hasSuffix(text) else { return false }
        let expected = String(before.dropLast(text.count))
        // Delete one step at a time and stop as soon as only the earlier text is left,
        // because a single ⌫ may remove a whole Bangla letter or just one sign of it.
        proxy.deleteBackward()
        var cur = proxy.documentContextBeforeInput ?? ""
        if cur == before {
            // This app does not report changes right away: fall back to counting letters.
            for _ in 1..<max(text.count, 1) { proxy.deleteBackward() }
            return true
        }
        var steps = 1
        let limit = text.unicodeScalars.count
        while steps < limit {
            if expected.isEmpty ? cur.isEmpty : cur.hasSuffix(expected) { break }
            proxy.deleteBackward(); steps += 1
            cur = proxy.documentContextBeforeInput ?? ""
        }
        return true
    }

    // MARK: - Messages from the app

    private func gotResult() {
        let id = Bridge.defaults.string(forKey: Bridge.resultIDKey) ?? ""
        guard id != lastResultID else { return }
        lastResultID = id
        recording = false
        updateUI()
        let text = Bridge.defaults.string(forKey: Bridge.resultKey) ?? ""
        if Bridge.defaults.string(forKey: Bridge.resultKindKey) == "fix" {
            guard let fix = pendingFix else { return }
            pendingFix = nil
            guard !text.isEmpty, text != fix.text else { status("✓ কিছু বদলানোর দরকার ছিল না"); return }
            if fix.selection {
                guard textDocumentProxy.selectedText == fix.text else { status("সিলেকশন বদলে গেছে, আবার চাপুন"); return }
                textDocumentProxy.insertText(text)          // replaces the selection
            } else {
                guard removeBeforeCursor(fix.text) else { status("লেখাটা সরে গেছে, আবার চাপুন"); return }
                textDocumentProxy.insertText(text)
            }
            lastInserted = text
            History.add(text)
            undoRestore = fix.selection ? nil : (text, fix.original)
            status(fix.mode == "english" ? "🔤 ইংরেজি হয়েছে — আগেরটা ফেরাতে ↶"
                   : fix.mode == "rewrite" ? "🔁 নতুন লেখা — পছন্দ না হলে আবার 🔁, আগেরটা ফেরাতে ↶"
                   : "✨ ঠিক করা হয়েছে — আগেরটা ফেরাতে ↶")
            return
        }
        if text.isEmpty {
            status("কোনো কথা ধরা পড়েনি")
        } else {
            typing.commit()
            textDocumentProxy.insertText(text)
            lastInserted = text
            History.add(text)
            undoRestore = nil
            status("✓  ভুল হলে ✨ ঠিক করো, বা ↶ মুছো")
        }
    }

    private func refreshState() {
        let state = Bridge.defaults.string(forKey: Bridge.stateKey) ?? "idle"
        let msg = Bridge.defaults.string(forKey: Bridge.messageKey) ?? ""
        if state == "error" { recording = false; pendingFix = nil; updateUI() }
        if !msg.isEmpty { status(msg) }
    }

    /// Keyboards may not open other apps directly; this walks to the hosting UIApplication instead.
    private func openApp() {
        guard let url = URL(string: "kothalikho://start") else { return }
        let sel = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let r = responder {
            if let app = r as? UIApplication, app.responds(to: sel) {
                typealias OpenFn = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                let fn = unsafeBitCast(app.method(for: sel), to: OpenFn.self)
                fn(app, sel, url as NSURL, NSDictionary(), nil)
                status("অ্যাপ খুলছে… চালু হলে ◀ চেপে ফিরে এসে আবার মাইক চাপুন")
                return
            }
            responder = r.next
        }
        status("Kotha Likho অ্যাপ খুলে \"সেশন চালু করুন\" চাপুন, তারপর ফিরে আসুন")
    }
}


/// Fires `onRepeat` on touch-down, then again and again while the finger stays down.
final class RepeatButton: UIButton {
    var onRepeat: (() -> Void)?
    private var timer: Timer?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        guard let act = onRepeat else { return }
        act()
        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.timer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { _ in act(); Feedback.key() }
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { stop(); super.touchesEnded(touches, with: event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { stop(); super.touchesCancelled(touches, with: event) }
    private func stop() { timer?.invalidate(); timer = nil }
}
