import UIKit

/// The last 10 texts the keyboard typed (spoken, fixed or translated), kept in the app group.
/// Tap one to type it again, e.g. when an app lost it or it was deleted by mistake.
enum History {
    private static let key = "history"
    static var items: [String] { Bridge.defaults.stringArray(forKey: key) ?? [] }

    static func add(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var list = items.filter { $0 != text }
        list.insert(text, at: 0)
        Bridge.defaults.set(Array(list.prefix(10)), forKey: key)
    }

    static func clear() { Bridge.defaults.removeObject(forKey: key) }
}

final class HistoryPanel: UIView {
    var onPick: ((String) -> Void)?
    var onClose: (() -> Void)?
    private let list = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground

        let title = UILabel()
        title.text = "🕘 আগের লেখা — চাপলে আবার বসবে"
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = .secondaryLabel
        let clear = UIButton.key("মুছুন") { [weak self] in History.clear(); self?.reload() }
        clear.titleLabel?.font = .systemFont(ofSize: 15)
        clear.widthAnchor.constraint(equalToConstant: 64).isActive = true
        let close = UIButton.key("✕") { [weak self] in self?.onClose?() }
        close.widthAnchor.constraint(equalToConstant: 44).isActive = true
        let header = UIStackView(arrangedSubviews: [title, clear, close])
        header.spacing = 6
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)

        list.axis = .vertical
        list.spacing = 4
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        list.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(list)

        let main = UIStackView(arrangedSubviews: [header, scroll])
        main.axis = .vertical
        main.spacing = 6
        main.translatesAutoresizingMaskIntoConstraints = false
        addSubview(main)
        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            main.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            main.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            main.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            list.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            list.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            list.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            list.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func reload() {
        list.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let items = History.items
        if items.isEmpty {
            let l = UILabel()
            l.text = "এখনো কিছু নেই"
            l.textColor = .secondaryLabel
            l.textAlignment = .center
            list.addArrangedSubview(l)
            return
        }
        for text in items {
            let b = UIButton(type: .system)
            b.setTitle(text.replacingOccurrences(of: "\n", with: " "), for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 16)
            b.titleLabel?.lineBreakMode = .byTruncatingTail
            b.contentHorizontalAlignment = .leading
            b.contentEdgeInsets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
            b.setTitleColor(.label, for: .normal)
            b.backgroundColor = .secondarySystemBackground
            b.layer.cornerRadius = 6
            b.heightAnchor.constraint(equalToConstant: 38).isActive = true
            b.addKeyFeedback()
            b.addAction(UIAction { [weak self] _ in self?.onPick?(text) }, for: .touchUpInside)
            list.addArrangedSubview(b)
        }
    }
}
