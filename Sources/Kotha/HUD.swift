import AppKit

/// Small floating pill at the bottom of the screen. Never takes focus from the app being typed into.
final class HUD: NSObject {
    static let shared = HUD()

    private let panel: NSPanel
    private let label = NSTextField(labelWithString: "")
    private let button = NSButton(title: "✨ ঠিক করো", target: nil, action: nil)
    private let stack = NSStackView()
    private var hideWork: DispatchWorkItem?
    var onFix: (() -> Void)?

    override init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 44),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let bg = NSVisualEffectView()
        bg.material = .hudWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 14
        bg.layer?.masksToBounds = true

        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 2

        button.bezelStyle = .rounded
        button.target = self
        button.action = #selector(fixClicked)
        button.isHidden = true

        stack.orientation = .horizontal
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
        stack.addArrangedSubview(label)
        stack.addArrangedSubview(button)
        stack.translatesAutoresizingMaskIntoConstraints = false

        bg.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            stack.topAnchor.constraint(equalTo: bg.topAnchor),
            stack.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
        ])
        panel.contentView = bg
    }

    @objc private func fixClicked() { onFix?() }

    func show(_ text: String, fix: Bool = false, hideAfter: TimeInterval? = nil) {
        hideWork?.cancel()
        label.stringValue = text
        button.isHidden = !fix
        stack.layoutSubtreeIfNeeded()
        let size = stack.fittingSize
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = NSRect(x: screen.midX - size.width / 2, y: screen.minY + 70,
                           width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        if let t = hideAfter {
            let w = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
            hideWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: w)
        }
    }

    func hide() {
        hideWork?.cancel()
        panel.orderOut(nil)
    }
}
