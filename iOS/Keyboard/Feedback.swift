import UIKit

/// Key-press feel: a light tap (haptic) and the normal keyboard click sound.
/// The click follows the iPhone's own "Keyboard Clicks" sound setting.
enum Feedback {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)

    static func key() {
        light.impactOccurred()
        light.prepare()
        UIDevice.current.playInputClick()
    }
    /// Stronger tap for the microphone start/stop.
    static func mic() {
        medium.impactOccurred()
        medium.prepare()
    }
}

extension UIInputView: @retroactive UIInputViewAudioFeedback {
    public var enableInputClicksWhenVisible: Bool { true }
}

extension UIButton {
    /// Adds the key-press feel on touch-down.
    func addKeyFeedback() {
        addAction(UIAction { _ in Feedback.key() }, for: .touchDown)
    }
}
