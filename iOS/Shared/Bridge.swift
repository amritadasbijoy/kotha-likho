import Foundation

/// How the keyboard and the main app talk to each other.
/// The keyboard cannot use the microphone (iOS rule), so the main app keeps a microphone
/// session open in the background. The keyboard sends "start" / "stop" signals; the app
/// records, transcribes and leaves the text in the shared app group for the keyboard to type.
enum Bridge {
    static let group = "group.com.amritatechworks.kothalikho"
    static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    // Signals (Darwin notifications work between the app and its keyboard)
    static let startNote = "com.amritatechworks.kothalikho.start"
    static let stopNote = "com.amritatechworks.kothalikho.stop"
    static let cancelNote = "com.amritatechworks.kothalikho.cancel"
    static let stateNote = "com.amritatechworks.kothalikho.state"
    static let resultNote = "com.amritatechworks.kothalikho.result"
    static let fixNote = "com.amritatechworks.kothalikho.fix"
    static let shownNote = "com.amritatechworks.kothalikho.shown"   // keyboard came on screen
    static let hiddenNote = "com.amritatechworks.kothalikho.hidden" // keyboard went away

    // Shared keys
    static let aliveKey = "alive"        // time of the app's last heartbeat
    static let kindKey = "kind"          // "bangla" or "english" for the next recording
    static let stateKey = "state"        // idle | recording | working | error
    static let messageKey = "message"    // text for the keyboard's status line
    static let resultKey = "result"
    static let resultIDKey = "resultID"
    static let resultKindKey = "resultKind" // "dictation" or "fix"
    static let fixTextKey = "fixText"       // text the keyboard wants corrected
    static let fixModeKey = "fixMode"       // "fix" or "english"

    /// True while the main app is running its microphone session.
    static var sessionAlive: Bool {
        Date().timeIntervalSince1970 - defaults.double(forKey: aliveKey) < 6
    }

    static func post(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(name as CFString), nil, nil, true)
    }

    static func setState(_ state: String, _ message: String = "") {
        defaults.set(state, forKey: stateKey)
        defaults.set(message, forKey: messageKey)
        post(stateNote)
    }

    static func sendResult(_ text: String, kind: String = "dictation") {
        defaults.set(text, forKey: resultKey)
        defaults.set(kind, forKey: resultKindKey)
        defaults.set(UUID().uuidString, forKey: resultIDKey)
        defaults.set("idle", forKey: stateKey)
        defaults.set("", forKey: messageKey)
        post(resultNote)
    }

    private final class Token {}
    private static let token = Token()
    private static var handlers: [String: () -> Void] = [:]
    private static var registered: Set<String> = []

    /// Calls `handler` on the main thread whenever `name` is posted. A later call for the same name replaces it.
    static func observe(_ name: String, _ handler: @escaping () -> Void) {
        handlers[name] = handler
        guard !registered.contains(name) else { return }
        registered.insert(name)
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(token).toOpaque(),
            { _, _, cfName, _, _ in
                guard let n = cfName?.rawValue as String? else { return }
                DispatchQueue.main.async { Bridge.handlers[n]?() }
            },
            name as CFString, nil, .deliverImmediately)
    }
}
