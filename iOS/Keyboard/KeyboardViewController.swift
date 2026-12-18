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
        statusLabel.text = hasFullAccess ? (Bridge.sessionAlive ? "মাইক চাপুন, বলুন, আবার চাপুন" : "মাইক চাপলে অ্যাপ এক মুহূর্তের জন্য খুলবে")
                                         : "Settings-এ Kotha Likho → Allow Full Access চালু করুন"
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if recording { Bridge.post(Bridge.cancelNote); recording = false }
    }

    // MARK: - UI

    private func key(_ title: String, _ action: Selector, wide: Bool = false) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 18, weight: .medium)
        b.backgroundColor = .secondarySystemBackground
        b.setTitleColor(.label, for: .normal)
        b.layer.cornerRadius = 8
        b.addTarget(self, action: action, for: .touchUpInside)
        b.heightAnchor.constraint(equalToConstant: 46).isActive = true
        if !wide { b.widthAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true }
        return b
    }

    private func buildUI() {
        view.heightAnchor.constraint(equalToConstant: 250).isActive = true

        statusLabel.font = .systemFont(ofSize: 14)
        statusLabel.textColor = .secondaryLabel
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 2

        micButton.setImage(UIImage(systemName: "mic.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 34)), for: .normal)
        micButton.tintColor = .white
        micButton.layer.cornerRadius = 40
        micButton.widthAnchor.constraint(equalToConstant: 80).isActive = true
        micButton.heightAnchor.constraint(equalToConstant: 80).isActive = true
        micButton.addTarget(self, action: #selector(micTapped), for: .touchUpInside)

        langButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        langButton.backgroundColor = .secondarySystemBackground
        langButton.layer.cornerRadius = 8
        langButton.heightAnchor.constraint(equalToConstant: 46).isActive = true
        langButton.widthAnchor.constraint(equalToConstant: 72).isActive = true
        langButton.addTarget(self, action: #selector(langTapped), for: .touchUpInside)

        globeButton.setImage(UIImage(systemName: "globe"), for: .normal)
        globeButton.tintColor = .label
        globeButton.backgroundColor = .secondarySystemBackground
        globeButton.layer.cornerRadius = 8
        globeButton.widthAnchor.constraint(equalToConstant: 52).isActive = true
        globeButton.heightAnchor.constraint(equalToConstant: 46).isActive = true
        globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        let micRow = UIStackView(arrangedSubviews: [UIView(), micButton, UIView()])
        micRow.distribution = .equalCentering

        let bottom = UIStackView(arrangedSubviews: [globeButton, langButton,
                                                    key("স্পেস", #selector(spaceTapped), wide: true),
                                                    key("⌫", #selector(deleteTapped)),
                                                    key("↵", #selector(returnTapped))])
        bottom.spacing = 6
        bottom.distribution = .fill
        bottom.arrangedSubviews[2].setContentHuggingPriority(.defaultLow, for: .horizontal)

        let stack = UIStackView(arrangedSubviews: [statusLabel, micRow, bottom])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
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
            statusLabel.text = "Settings → General → Keyboard → Keyboards → Kotha Likho → Allow Full Access"
            return
        }
        if recording {
            recording = false
            Bridge.post(Bridge.stopNote)
            statusLabel.text = "লিখছি…"
            updateUI()
            return
        }
        guard Bridge.sessionAlive else { openApp(); return }
        Bridge.defaults.set(english ? "english" : "bangla", forKey: Bridge.kindKey)
        Bridge.post(Bridge.startNote)
        recording = true
        statusLabel.text = english ? "শুনছি… (ইংরেজিতে লিখব) — শেষ হলে আবার চাপুন" : "শুনছি… শেষ হলে আবার চাপুন"
        updateUI()
    }

    @objc private func langTapped() {
        english.toggle()
        Bridge.defaults.set(english ? "english" : "bangla", forKey: Bridge.kindKey)
        updateUI()
    }

    @objc private func spaceTapped() { textDocumentProxy.insertText(" ") }
    @objc private func deleteTapped() { textDocumentProxy.deleteBackward() }
    @objc private func returnTapped() { textDocumentProxy.insertText("\n") }

    // MARK: - Messages from the app

    private func gotResult() {
        let id = Bridge.defaults.string(forKey: Bridge.resultIDKey) ?? ""
        guard id != lastResultID else { return }
        lastResultID = id
        recording = false
        updateUI()
        let text = Bridge.defaults.string(forKey: Bridge.resultKey) ?? ""
        if text.isEmpty {
            statusLabel.text = "কোনো কথা ধরা পড়েনি"
        } else {
            textDocumentProxy.insertText(text)
            statusLabel.text = "✓"
        }
    }

    private func refreshState() {
        let state = Bridge.defaults.string(forKey: Bridge.stateKey) ?? "idle"
        let msg = Bridge.defaults.string(forKey: Bridge.messageKey) ?? ""
        if state == "error" { recording = false; updateUI() }
        if !msg.isEmpty { statusLabel.text = msg }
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
                statusLabel.text = "অ্যাপ খুলছে… চালু হলে ◀ চেপে ফিরে এসে আবার মাইক চাপুন"
                return
            }
            responder = r.next
        }
        statusLabel.text = "Kotha Likho অ্যাপ খুলে \"সেশন চালু করুন\" চাপুন, তারপর ফিরে আসুন"
    }
}
