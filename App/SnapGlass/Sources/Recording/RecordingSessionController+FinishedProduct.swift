import CaptureCore
import Foundation

// MARK: - Candidate

/// A recording the capture layer believes it has just finished publishing.
///
/// The value is a candidate, not a promise. It carries the generation and the
/// session identity so a consumer can check the published list again; nothing in
/// this event says a file exists, and nothing in it is read from the media.
struct DerivedFinishedProduct: Sendable, Equatable {
    /// Session the product belongs to.
    let sessionID: UUID
    /// Kind of recording.
    let kind: RecordingKind
    /// Session generation that finished, so a replaced session is ignored.
    let generation: UUID
    /// When the terminal path ran.
    let finishedAt: Date
}

extension Notification.Name {
    /// Posted on the finishing path after the terminal outcome was written.
    ///
    /// The object is a ``DerivedFinishedProduct``. A reader must re-check the
    /// library row before it reads any media: this event only says the session
    /// reached a saved terminal state.
    static let recordingFinishedProduct = Notification.Name(
        "com.snapglass.recordingFinishedProduct"
    )
}

// MARK: - Announcement

extension RecordingSessionController {
    /// Announces that one session may have produced a new finished product.
    ///
    /// Only the success terminals call this: a failure, a recovered session, a
    /// cancelled start and a superseded generation all stay silent, so no derived
    /// work is queued for material that is not a published product.
    ///
    /// - Parameters:
    ///   - sessionID: Session that finished.
    ///   - kind: Kind of recording.
    ///   - generation: Generation that owned the session.
    func announceFinishedProduct(sessionID: UUID, kind: RecordingKind, generation: UUID) {
        let product = DerivedFinishedProduct(
            sessionID: sessionID,
            kind: kind,
            generation: generation,
            finishedAt: Date()
        )
        NotificationCenter.default.post(name: .recordingFinishedProduct, object: product)
    }

    /// Whether derived background work must pause for `status`.
    ///
    /// Capturing, saving and the countdown all use the same encoders and disks the
    /// derived work would use, so heavy work waits until the session is idle.
    ///
    /// - Parameter status: Current recording status.
    /// - Returns: `true` while capture owns the machine.
    static func pausesDerivedWork(_ status: RecordingSessionStatus) -> Bool {
        switch status {
        case .countdown, .starting, .recording, .saving:
            return true
        case .idle, .selectingSource:
            return false
        }
    }
}
