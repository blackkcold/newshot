import CaptureCore
import Foundation

/// One piece of evidence located inside a published recording.
///
/// A passage is deliberately small: it names the segment it came from, the role
/// that produced it, the file position a player should seek to, and the words
/// themselves. It carries no URL, no frame and no audio bytes, so nothing here can
/// outlive the lease that produced it or be mistaken for a cache.
public struct MediaPassage: Codable, Sendable, Hashable {
    /// Identity of the segment the passage belongs to.
    public let segmentID: UUID
    /// Evidence role: a frame role, or the audio track role that spoke.
    public let role: String
    /// File-local position in seconds.
    ///
    /// This is the value a player seeks to inside the segment's own media file. It
    /// already includes the segment's media origin, so it is never a session time
    /// and never a sum of earlier segment durations.
    public let seconds: Double
    /// The words at that position. Empty passages are not produced.
    public let text: String

    /// Creates a passage.
    ///
    /// - Parameters:
    ///   - segmentID: Segment the passage belongs to.
    ///   - role: Evidence role; see ``MediaPassageRole``.
    ///   - seconds: File-local position in seconds.
    ///   - text: Words at that position.
    public init(segmentID: UUID, role: String, seconds: Double, text: String) {
        self.segmentID = segmentID
        self.role = role
        self.seconds = seconds
        self.text = text
    }

    /// Whether the passage came from a sampled video frame.
    public var isFrame: Bool { role == MediaPassageRole.video }

    /// Journaled audio role behind the passage, or `nil` for a frame passage.
    public var journalAudioRole: String? {
        MediaPassageRole.journalAudioRole(from: role)
    }
}

/// The role vocabulary shared by evidence producers and the jump target.
public enum MediaPassageRole {
    /// Text recognised from a sampled video frame.
    public static let video = "video"

    /// Text recognised from the single mixed audio track.
    public static let audioMixed = audio("mixed")
    /// Text recognised from the system-audio track.
    public static let audioSystem = audio("system")
    /// Text recognised from the microphone track.
    public static let audioMicrophone = audio("microphone")

    /// Builds the passage role for one journaled audio role.
    ///
    /// - Parameter role: Journaled role name such as `mixed` or `microphone`.
    /// - Returns: The passage role string.
    public static func audio(_ role: String) -> String { "audio.\(role)" }

    /// Returns the journaled audio role behind a passage role.
    ///
    /// - Parameter role: Passage role string.
    /// - Returns: `mixed`, `system`, `microphone`, or `nil` when the role is not an
    ///   audio track role.
    public static func journalAudioRole(from role: String) -> String? {
        let prefix = "audio."
        guard role.hasPrefix(prefix) else { return nil }
        let name = String(role.dropFirst(prefix.count))
        return ["mixed", "system", "microphone"].contains(name) ? name : nil
    }

    /// Roles in the order evidence should be presented.
    ///
    /// A separate-track recording reads its own tracks; only a mixed recording is
    /// read as one track, so one utterance is never counted twice.
    ///
    /// - Parameters:
    ///   - journalRoles: Roles the segment actually publishes.
    ///   - layout: Audio layout the session was recorded with.
    /// - Returns: Roles to lease, possibly empty when the segment has no audio.
    public static func preferredAudioRoles(
        journalRoles: [String],
        layout: AudioOutputLayout
    ) -> [String] {
        let available = Set(journalRoles)
        switch layout {
        case .separateTracks:
            let separate = ["microphone", "system"].filter { available.contains($0) }
            if !separate.isEmpty { return separate }
            return available.contains("mixed") ? ["mixed"] : []
        case .mixed:
            if available.contains("mixed") { return ["mixed"] }
            // No mixed product exists, so the separate tracks are the only audio
            // and reading each once cannot double-count an utterance.
            return ["microphone", "system"].filter { available.contains($0) }
        }
    }
}

/// Failures the evidence reader reports before it reaches the lease layer.
public enum MediaEvidenceError: Error, Equatable, Sendable {
    /// The group's media is offline, so no passage can be verified.
    case sourceOffline
    /// Neither speech nor frames were requested for a segment that has neither.
    case noRequestedMedia
    /// The passage names a segment the group no longer shows.
    case segmentUnavailable
    /// The passage role is not a role this reader can play.
    case unsupportedRole(String)
    /// The passage position is not a finite, non-negative file time.
    case invalidPassageTime
}
