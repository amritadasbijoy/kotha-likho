import UIKit

/// The typing half of the keyboard: Bangla (Avro-style phonetic) and English letters, numbers and signs.
/// Bangla words are built as "marked text", so each letter re-spells the whole word until space.
final class TypingPanel: UIView {
    weak var host: KeyboardViewController?
    var proxy: UITextDocumentProxy? { host?.textDocumentProxy }

    private(set) var bangla = true
    private var shift = false
    private var symbols = false
    private var word = ""                // the Roman letters of the Bangla word being typed

    private let bar = UIStackView()      // word suggestions
    private let rowsStack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        bangla = Bridge.defaults.object(forKey: "typeBangla") as? Bool ?? true
        bar.axis = .horizontal
        bar.distribution = .fillEqually
        bar.spacing = 4
        bar.heightAnchor.constraint(equalToConstant: 36).isActive = true
        Suggest.shared.preload()
        rowsStack.axis = .vertical
        rowsStack.spacing = 8
        let main = UIStackView(arrangedSubviews: [bar, rowsStack])
        main.axis = .vertical
        main.spacing = 6
        main.translatesAutoresizingMaskIntoConstraints = false
        addSubview(main)
        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            main.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            main.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            main.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -4),
        ])
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Layout

    private func rebuild() {
        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let letters = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        if symbols {
            let digits = "1234567890".map { bangla ? (Avro.digits[$0] ?? String($0)) : String($0) }
            rowsStack.addArrangedSubview(row(digits.map { charKey($0) }))
            rowsStack.addArrangedSubview(row(["-", "/", ":", ";", "(", ")", "৳", "&", "@", "\""].map { charKey($0) }))
            let signs = bangla ? [".", ",", "?", "!", "'", "ং", "ঃ", "ঁ", "ৎ"] : [".", ",", "?", "!", "'", "#", "%", "+", "="]
            rowsStack.addArrangedSubview(row(signs.map { charKey($0) } + [backspaceKey()]))
        } else {
            for (n, line) in letters.enumerated() {
                var keys = line.map { charKey(shift ? $0.uppercased() : String($0)) }
                if n == 2 {
                    let sh = UIButton.key("⇧", bold: shift) { [weak self] in self?.toggleShift() }
                    sh.backgroundColor = shift ? .systemBlue.withAlphaComponent(0.35) : .tertiarySystemFill
                    sh.widthAnchor.constraint(equalToConstant: 44).isActive = true
                    keys.insert(sh, at: 0)
                    keys.append(backspaceKey())
                }
                let r = row(keys)
                if n == 1 { r.layoutMargins = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16); r.isLayoutMarginsRelativeArrangement = true }
                rowsStack.addArrangedSubview(r)
            }
        }
        // Bottom row: voice, language, 123, space, full stop, return (+ globe when iOS asks for it)
        var bottom: [UIView] = []
        if host?.needsInputModeSwitchKey ?? false {
            let g = UIButton.key("🌐") { }
            g.addTarget(host, action: #selector(UIInputViewController.handleInputModeList(from:with:)), for: .allTouchEvents)
            g.widthAnchor.constraint(equalToConstant: 40).isActive = true
            bottom.append(g)
        }
        let mic = UIButton.key("🎤") { [weak self] in self?.commit(); self?.host?.showTyping(false) }
        mic.widthAnchor.constraint(equalToConstant: 44).isActive = true
        let lang = UIButton.key(bangla ? "বাং" : "EN", bold: true) { [weak self] in self?.toggleLanguage() }
        lang.setTitleColor(bangla ? UIColor(red: 0, green: 0.55, blue: 0.4, alpha: 1) : .systemBlue, for: .normal)
        lang.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let sym = UIButton.key(symbols ? "ABC" : "123") { [weak self] in self?.symbols.toggle(); self?.rebuild() }
        sym.widthAnchor.constraint(equalToConstant: 46).isActive = true
        let space = UIButton.key(bangla ? "স্পেস" : "space") { [weak self] in self?.commit(); self?.proxy?.insertText(" ") }
        space.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let stop = UIButton.key(bangla ? "।" : ".") { [weak self] in
            guard let self else { return }
            self.commit(); self.proxy?.insertText(self.bangla ? "।" : ".")
        }
        stop.widthAnchor.constraint(equalToConstant: 36).isActive = true
        let ret = UIButton.key("↵") { [weak self] in self?.commit(); self?.proxy?.insertText("\n") }
        ret.widthAnchor.constraint(equalToConstant: 46).isActive = true
        bottom += [mic, lang, sym, space, stop, ret]
        let b = UIStackView(arrangedSubviews: bottom)
        b.spacing = 5
        rowsStack.addArrangedSubview(b)
    }

    private func row(_ keys: [UIView]) -> UIStackView {
        let r = UIStackView(arrangedSubviews: keys)
        r.spacing = 5
        r.distribution = .fill
        // all plain keys share one width
        let plain = keys.compactMap { $0 as? UIButton }.filter { ($0 as? RepeatButton) == nil && $0.constraints.allSatisfy { $0.firstAttribute != .width } }
        if let first = plain.first { for k in plain.dropFirst() { k.widthAnchor.constraint(equalTo: first.widthAnchor).isActive = true } }
        return r
    }

    private func charKey(_ ch: String) -> UIButton {
        UIButton.key(ch) { [weak self] in self?.type(ch) }
    }

    private func backspaceKey() -> UIButton {
        let b = RepeatButton.key("⌫")
        b.widthAnchor.constraint(equalToConstant: 44).isActive = true
        b.onRepeat = { [weak self] in self?.backspace() }
        return b
    }

    // MARK: - Typing

    private func type(_ ch: String) {
        let isLetter = ch.count == 1 && ch.first!.isASCII && ch.first!.isLetter
        if bangla && isLetter && !symbols {
            word += ch
            showWord()
        } else {
            commit()
            proxy?.insertText(ch)
        }
        if shift { shift = false; rebuild() }
    }

    private func showWord() {
        let b = Suggest.shared.defaultWord(for: word)
        proxy?.setMarkedText(b, selectedRange: NSRange(location: (b as NSString).length, length: 0))
        updateBar()
    }

    /// The bar above the keys: first the word space will type, then other words that sound alike.
    private func updateBar() {
        bar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard bangla, !word.isEmpty else { showActions(); return }
        let first = Suggest.shared.defaultWord(for: word)
        for (n, w) in ([first] + Suggest.shared.candidates(for: word)).enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(w, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 19, weight: n == 0 ? .semibold : .regular)
            b.titleLabel?.adjustsFontSizeToFitWidth = true
            b.titleLabel?.minimumScaleFactor = 0.6
            b.setTitleColor(.label, for: .normal)
            b.backgroundColor = n == 0 ? .tertiarySystemFill : .clear
            b.layer.cornerRadius = 6
            b.addKeyFeedback()
            b.addAction(UIAction { [weak self] _ in self?.pick(w) }, for: .touchUpInside)
            bar.addArrangedSubview(b)
        }
    }

    /// With no word being typed, the bar offers ✨ fix and 🔤 English for what is already written.
    private func showActions(_ message: String? = nil) {
        bar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let message {
            let l = UILabel()
            l.text = message
            l.font = .systemFont(ofSize: 14)
            l.textColor = .secondaryLabel
            l.textAlignment = .center
            l.adjustsFontSizeToFitWidth = true
            bar.addArrangedSubview(l)
            return
        }
        for (title, mode) in [("✨ ঠিক", "fix"), ("🔁 নতুন করে", "rewrite"), ("🔤 ইংরেজি", "english"), ("🕘", "history")] {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
            b.titleLabel?.adjustsFontSizeToFitWidth = true
            b.titleLabel?.minimumScaleFactor = 0.7
            b.setTitleColor(mode == "english" ? .systemBlue : .label, for: .normal)
            b.backgroundColor = .tertiarySystemFill
            b.layer.cornerRadius = 6
            b.addKeyFeedback()
            b.addAction(UIAction { [weak self] _ in
                if mode == "history" { self?.host?.showHistory() } else { self?.host?.rewrite(mode) }
            }, for: .touchUpInside)
            bar.addArrangedSubview(b)
        }
    }

    /// A short message in the bar (e.g. "translating…"); the buttons come back after a few seconds.
    func showStatus(_ text: String) {
        guard word.isEmpty else { return }
        showActions(text)
        let shown = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.word.isEmpty,
                  let l = self.bar.arrangedSubviews.first as? UILabel, l.text == shown else { return }
            self.showActions()
        }
    }

    /// A suggestion was tapped: type it with a space and remember the choice.
    private func pick(_ w: String) {
        guard !word.isEmpty else { return }
        proxy?.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
        proxy?.unmarkText()
        proxy?.insertText(w + " ")
        Suggest.shared.learn(word, w)
        word = ""
        updateBar()
    }

    /// Finishes the Bangla word being typed (before space, signs, voice text, etc.).
    func commit() {
        guard !word.isEmpty else { return }
        // Some apps (WhatsApp etc.) throw away marked text on unmark, so clear it
        // and type the finished word as plain text instead.
        let finished = Suggest.shared.defaultWord(for: word)
        proxy?.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
        proxy?.unmarkText()
        proxy?.insertText(finished)
        word = ""
        updateBar()
    }

    private func backspace() {
        if bangla && !word.isEmpty {
            word.removeLast()
            if word.isEmpty {
                proxy?.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
                proxy?.unmarkText()
                updateBar()
            } else { showWord() }
        } else {
            proxy?.deleteBackward()
        }
    }

    private func toggleShift() { shift.toggle(); rebuild() }

    private func toggleLanguage() {
        commit()
        bangla.toggle()
        Bridge.defaults.set(bangla, forKey: "typeBangla")
        updateBar()
        rebuild()
    }

    func refresh() { rebuild() }
}

extension UIButton {
    /// A plain keyboard key.
    static func key(_ title: String, bold: Bool = false, _ action: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system)
        style(b, title, bold)
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return b
    }
    static func style(_ b: UIButton, _ title: String, _ bold: Bool) {
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 20, weight: bold ? .semibold : .regular)
        b.titleLabel?.adjustsFontSizeToFitWidth = true
        b.setTitleColor(.label, for: .normal)
        b.backgroundColor = .secondarySystemBackground
        b.layer.cornerRadius = 6
        b.heightAnchor.constraint(equalToConstant: 42).isActive = true
        b.addKeyFeedback()
    }
}

extension RepeatButton {
    static func key(_ title: String) -> RepeatButton {
        let b = RepeatButton(type: .system)
        UIButton.style(b, title, false)
        b.backgroundColor = .tertiarySystemFill
        return b
    }
}
