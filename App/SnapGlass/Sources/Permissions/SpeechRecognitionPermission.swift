import AppKit
import Foundation
import Speech

/// The system's answer for the on-device speech path.
///
/// The app never stores this: it is read from the system each time, so a change
/// made in System Settings wins over anything NewShot remembered.
enum SpeechAccess: Equatable, Sendable {
    /// macOS has not asked yet. The prompt appears only from an explicit action.
    case notDetermined
    /// The user declined, here or in System Settings.
    case denied
    /// This Mac does not allow speech recognition at all.
    case restricted
    /// Allowed.
    case allowed

    /// Maps a `SFSpeechRecognizerAuthorizationStatus` raw value without importing
    /// the framework into views.
    init(rawValue: Int) {
        switch rawValue {
        case 3: self = .allowed
        case 2: self = .restricted
        case 1: self = .denied
        default: self = .notDetermined
        }
    }

    /// Whether transcription may run.
    var isAllowed: Bool { self == .allowed }
}

/// The permission gate for on-device speech recognition.
///
/// Three rules keep this honest:
/// - The system prompt is requested only from an explicit action, never at launch,
///   after a recording stops, or because a switch was restored from disk.
/// - Turning the switch off does not revoke the system permission; the panel says
///   so and offers System Settings instead of pretending it was withdrawn.
/// - If the user revokes the permission in System Settings while the app is open,
///   the speech choice is turned off and ``FlowPreferences`` posts the change, so
///   owners of derived text stop instead of retrying.
@MainActor
final class SpeechRecognitionPermission: ObservableObject {
    /// The one gate the Settings page observes.
    static let shared = SpeechRecognitionPermission()

    @Published private(set) var access: SpeechAccess
    @Published private(set) var isRequesting = false

    init() {
        access = SpeechAccess(rawValue: SFSpeechRecognizer.authorizationStatus().rawValue)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    /// Re-reads the system state and revokes the stored choice after a withdrawal.
    func refresh() {
        let current = SpeechAccess(rawValue: SFSpeechRecognizer.authorizationStatus().rawValue)
        access = current
        guard !current.isAllowed else { return }
        revokeStoredChoice()
    }

    /// Asks macOS once, and only from a user action that turned speech on.
    ///
    /// A denial turns the stored choice back off so no feature keeps waiting for a
    /// permission the system will not grant.
    func requestIfNeeded() async {
        refresh()
        guard access == .notDetermined, !isRequesting else { return }

        isRequesting = true
        let rawValue = await Self.requestAuthorization()
        isRequesting = false

        access = SpeechAccess(rawValue: rawValue)
        guard !access.isAllowed else { return }
        revokeStoredChoice()
    }

    /// Opens the Speech Recognition pane in System Settings.
    func openSystemSettings() {
        guard
            let url = URL(
                string:
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition"
            )
        else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Internals

    /// Bridges the callback to a raw `Int`, which is `Sendable` and needs no
    /// assumption about the imported enum crossing a continuation.
    private static func requestAuthorization() async -> Int {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status.rawValue)
            }
        }
    }

    /// Turns the stored choice off when the system no longer allows it.
    private func revokeStoredChoice() {
        let preferences = FlowPreferences.shared
        guard preferences.speech else { return }
        preferences.set(.speech, to: false)
    }

    @objc private func appDidBecomeActive() {
        refresh()
    }
}
