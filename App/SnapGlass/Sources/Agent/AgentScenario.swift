import CaptureCore
import Foundation
import SharedKit

/// Assertions attached to one agent scenario report.
struct AgentScenarioExpect: Codable, Equatable, Sendable {
    /// Requires at least one published artifact that AVFoundation can decode.
    var artifactPlayable: Bool = true
    /// Upper bound for the first visible HUD frame, measured from scenario start.
    var hudFirstVisibleUnderMs: Int?
    /// Exact number of `sizeThatFits` calls allowed before the first visible frame.
    var sizeThatFitsBeforeFirstVisible: Int?
    /// Required readiness outcome (first real captured sample promoted the session).
    var becameRecording: Bool?
    /// Lower bound proving an injected main-thread stall actually ran.
    var mainThreadMaxStallAtLeastMs: Int?
    /// Upper bound for window resizes during the session.
    var maxResizeCount: Int?
    /// Upper bound for window resizes between readiness and the stop request.
    var maxRecordingResizeCount: Int?
    /// Requires the settlement to finish while the injected stall was running.
    var settlementDuringStall: Bool?
    /// Exact number of real stop-closure invocations for the session.
    var supervisorStopCalls: Int?
    /// Requires every published artifact to be non-empty.
    var noZeroByteArtifacts: Bool?
    /// Requires at least this many durable checkpoints in the session journal.
    var minCheckpointCount: Int?

    init(
        artifactPlayable: Bool = true,
        hudFirstVisibleUnderMs: Int? = nil,
        sizeThatFitsBeforeFirstVisible: Int? = nil,
        becameRecording: Bool? = nil,
        mainThreadMaxStallAtLeastMs: Int? = nil,
        maxResizeCount: Int? = nil,
        maxRecordingResizeCount: Int? = nil,
        settlementDuringStall: Bool? = nil,
        supervisorStopCalls: Int? = nil,
        noZeroByteArtifacts: Bool? = nil,
        minCheckpointCount: Int? = nil
    ) {
        self.artifactPlayable = artifactPlayable
        self.hudFirstVisibleUnderMs = hudFirstVisibleUnderMs
        self.sizeThatFitsBeforeFirstVisible = sizeThatFitsBeforeFirstVisible
        self.becameRecording = becameRecording
        self.mainThreadMaxStallAtLeastMs = mainThreadMaxStallAtLeastMs
        self.maxResizeCount = maxResizeCount
        self.maxRecordingResizeCount = maxRecordingResizeCount
        self.settlementDuringStall = settlementDuringStall
        self.supervisorStopCalls = supervisorStopCalls
        self.noZeroByteArtifacts = noZeroByteArtifacts
        self.minCheckpointCount = minCheckpointCount
    }

    private enum CodingKeys: String, CodingKey {
        case artifactPlayable
        case hudFirstVisibleUnderMs
        case sizeThatFitsBeforeFirstVisible
        case becameRecording
        case mainThreadMaxStallAtLeastMs
        case maxResizeCount
        case maxRecordingResizeCount
        case settlementDuringStall
        case supervisorStopCalls
        case noZeroByteArtifacts
        case minCheckpointCount
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        artifactPlayable = try values.decodeIfPresent(Bool.self, forKey: .artifactPlayable) ?? true
        hudFirstVisibleUnderMs = try values.decodeIfPresent(Int.self, forKey: .hudFirstVisibleUnderMs)
        sizeThatFitsBeforeFirstVisible = try values.decodeIfPresent(
            Int.self,
            forKey: .sizeThatFitsBeforeFirstVisible
        )
        becameRecording = try values.decodeIfPresent(Bool.self, forKey: .becameRecording)
        mainThreadMaxStallAtLeastMs = try values.decodeIfPresent(
            Int.self,
            forKey: .mainThreadMaxStallAtLeastMs
        )
        maxResizeCount = try values.decodeIfPresent(Int.self, forKey: .maxResizeCount)
        maxRecordingResizeCount = try values.decodeIfPresent(Int.self, forKey: .maxRecordingResizeCount)
        settlementDuringStall = try values.decodeIfPresent(Bool.self, forKey: .settlementDuringStall)
        supervisorStopCalls = try values.decodeIfPresent(Int.self, forKey: .supervisorStopCalls)
        noZeroByteArtifacts = try values.decodeIfPresent(Bool.self, forKey: .noZeroByteArtifacts)
        minCheckpointCount = try values.decodeIfPresent(Int.self, forKey: .minCheckpointCount)
    }
}

/// Assertions for the screen-recording scenarios (S5).
struct AgentScreenExpect: Codable, Equatable, Sendable {
    /// Requires the writer to have started writing (or not, when false).
    var writerStart: Bool?
    /// Requires the session to appear in the published list.
    var published: Bool?
    /// Requires the UI to have armed the first-frame wait (or not).
    var becameWaitingForFrame: Bool?
    /// Lower bound for the largest `chunk-*.mp4` written by the session.
    var minChunkBytes: Int64?
    /// Exact upper bound for `chunk-*.mp4` files left behind.
    var maxChunkCount: Int?
    /// Requires every `chunk-*.mp4` to be non-empty.
    var noZeroByteChunks: Bool?
    /// Allowed difference between the produced duration and `screenSeconds`.
    var durationToleranceSeconds: Double?
    /// Requires the presented failure to name the System Settings pane.
    var failureMentionsSystemSettings: Bool?
    /// Requires the published video to carry an audio track (or not, when false).
    var audioTrackPresent: Bool?
    /// Requires the session to report a failed audio start (or a successful one).
    var audioStartFailed: Bool?
    /// Requires the presented message to say the audio was not recorded.
    var failureMentionsMissingAudio: Bool?

    init(
        writerStart: Bool? = nil,
        published: Bool? = nil,
        becameWaitingForFrame: Bool? = nil,
        minChunkBytes: Int64? = nil,
        maxChunkCount: Int? = nil,
        noZeroByteChunks: Bool? = nil,
        durationToleranceSeconds: Double? = nil,
        failureMentionsSystemSettings: Bool? = nil,
        audioTrackPresent: Bool? = nil,
        audioStartFailed: Bool? = nil,
        failureMentionsMissingAudio: Bool? = nil
    ) {
        self.writerStart = writerStart
        self.published = published
        self.becameWaitingForFrame = becameWaitingForFrame
        self.minChunkBytes = minChunkBytes
        self.maxChunkCount = maxChunkCount
        self.noZeroByteChunks = noZeroByteChunks
        self.durationToleranceSeconds = durationToleranceSeconds
        self.failureMentionsSystemSettings = failureMentionsSystemSettings
        self.audioTrackPresent = audioTrackPresent
        self.audioStartFailed = audioStartFailed
        self.failureMentionsMissingAudio = failureMentionsMissingAudio
    }
}

/// The usable screen frame a shelf scenario lays itself out in (AppKit, bottom-left origin).
///
/// The JSON keys stay `x` and `y`, so existing scenario files keep parsing unchanged.
struct AgentShelfScreen: Codable, Equatable, Sendable {
    /// Left edge in points.
    var originX: Double
    /// Bottom edge in points.
    var originY: Double
    var width: Double
    var height: Double

    private enum CodingKeys: String, CodingKey {
        case originX = "x"
        case originY = "y"
        case width
        case height
    }
}

extension AgentShelfScreen {
    /// The screen frame as Core Graphics geometry.
    ///
    /// Lives with the type, not in the scenario runner: the window-lifecycle test target compiles
    /// `AgentScenario.swift` without `AgentRunner+Shelf.swift`, and the scenario's resolved frame
    /// must stay available there.
    var rect: CGRect {
        CGRect(x: originX, y: originY, width: width, height: height)
    }
}

/// A pure-geometry shelf layout exercise: no window, no capture, no pixels.
///
/// The scenario rebuilds the frames the production shelf would use for a screen and a set of
/// captures, then asserts the drawn outline's geometry and hit test. Nothing here observes the
/// real screen, so a run is fully deterministic and can never ask for a capture permission.
struct AgentShelfScenario: Codable, Equatable, Sendable {
    /// One capture's natural pixel size; only its aspect ratio drives the card width.
    struct Card: Codable, Equatable, Sendable {
        var width: Double
        var height: Double
    }

    /// Screen frame the panel must stay inside.
    var screen: AgentShelfScreen
    /// Captures the shelf holds, in display order.
    var cards: [Card]
    /// Screen anchor: `top`, `topLeading`, `topTrailing`, `leading`, or `trailing`.
    var anchor: String
    /// Card height in points, as configured in Settings.
    var cardHeight: Double
    /// `expanded` for the grown panel, `collapsed` for the idle rail or tongue.
    var mode: String
    /// `rail` or `tongue`; side anchors always use the tongue.
    var appearance: String
    /// Hidden menu bar height for an auto-hide scenario, in points.
    ///
    /// The top limit is derived as `screen.maxY - menuBarHeight` when `topLimit` is absent.
    var menuBarHeight: Double?
    /// Explicit top seam for a scenario whose menu bar height is not a plain subtraction.
    ///
    /// Takes precedence over `menuBarHeight`; the drawn shelf must start on this value.
    var topLimit: Double?
    /// Extra card rows to measure against the glass, besides `cards`.
    var cardRows: [CardSet]?
    /// Drives the collapse/expand state machine through one reopen cycle.
    var reopen: Reopen?

    /// A named capture set measured as its own card row.
    struct CardSet: Codable, Equatable, Sendable {
        /// Human-readable name used in the report's check names.
        var name: String
        /// Captures the row holds, in display order.
        var cards: [Card]
    }

    /// The timings a reopen cycle uses; defaults are the shipping constants.
    struct Reopen: Codable, Equatable, Sendable {
        /// Seconds the pointer must stay away before the shelf folds.
        var collapseDelaySeconds: Double
        /// Seconds the collapsed shelf waits before hover may expand it again.
        var cooldownSeconds: Double
        /// Seconds the pointer must rest on the idle tongue before it expands.
        var dwellSeconds: Double
    }

    init(
        screen: AgentShelfScreen,
        cards: [Card],
        anchor: String = ScreenshotShelfAnchor.top.rawValue,
        cardHeight: Double = PreferenceDefaults.screenshotShelfCardHeight,
        mode: String = ScreenshotShelfMode.expanded.rawValue,
        appearance: String = PreferenceDefaults.screenshotShelfIdleAppearance,
        menuBarHeight: Double? = nil,
        topLimit: Double? = nil,
        cardRows: [CardSet]? = nil,
        reopen: Reopen? = nil
    ) {
        self.screen = screen
        self.cards = cards
        self.anchor = anchor
        self.cardHeight = cardHeight
        self.mode = mode
        self.appearance = appearance
        self.menuBarHeight = menuBarHeight
        self.topLimit = topLimit
        self.cardRows = cardRows
        self.reopen = reopen
    }

    private enum CodingKeys: String, CodingKey {
        case screen
        case cards
        case anchor
        case cardHeight
        case mode
        case appearance
        case menuBarHeight
        case topLimit
        case cardRows
        case reopen
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        screen = try values.decode(AgentShelfScreen.self, forKey: .screen)
        cards = try values.decode([Card].self, forKey: .cards)
        anchor =
            try values.decodeIfPresent(String.self, forKey: .anchor)
            ?? ScreenshotShelfAnchor.top.rawValue
        cardHeight =
            try values.decodeIfPresent(Double.self, forKey: .cardHeight)
            ?? PreferenceDefaults.screenshotShelfCardHeight
        mode =
            try values.decodeIfPresent(String.self, forKey: .mode)
            ?? ScreenshotShelfMode.expanded.rawValue
        appearance =
            try values.decodeIfPresent(String.self, forKey: .appearance)
            ?? PreferenceDefaults.screenshotShelfIdleAppearance
        menuBarHeight = try values.decodeIfPresent(Double.self, forKey: .menuBarHeight)
        topLimit = try values.decodeIfPresent(Double.self, forKey: .topLimit)
        cardRows = try values.decodeIfPresent([CardSet].self, forKey: .cardRows)
        reopen = try values.decodeIfPresent(Reopen.self, forKey: .reopen)
    }

    /// The parsed anchor, or `nil` when the scenario names an unknown one.
    var resolvedAnchor: ScreenshotShelfAnchor? {
        ScreenshotShelfAnchor(rawValue: anchor)
    }

    /// The parsed shelf mode, or `nil` when the scenario names an unknown one.
    var resolvedMode: ScreenshotShelfMode? {
        ScreenshotShelfMode(rawValue: mode)
    }

    /// The parsed idle appearance, or `nil` when the scenario names an unknown one.
    var resolvedAppearance: ScreenshotShelfIdleAppearance? {
        ScreenshotShelfIdleAppearance(rawValue: appearance)
    }

    /// The menu bar seam the scenario's shelf must start on.
    ///
    /// An explicit `topLimit` wins; otherwise `menuBarHeight` describes an auto-hidden bar,
    /// whose real bottom is `screen.maxY - menuBarHeight`. A scenario with neither keeps the old
    /// behavior: the screen's own top edge is the seam.
    var resolvedTopLimit: CGFloat {
        if let topLimit, topLimit.isFinite {
            return CGFloat(topLimit)
        }
        if let menuBarHeight, menuBarHeight.isFinite, menuBarHeight > 0 {
            return screen.rect.maxY - CGFloat(menuBarHeight)
        }
        return screen.rect.maxY
    }

    /// The usable frame after the top seam has been applied.
    ///
    /// The height shrinks to the seam, mirroring the production manager, so a top-anchored panel
    /// cannot overflow the bottom while its seam moves up. Side anchors keep the full frame.
    var resolvedVisibleFrame: CGRect {
        var rect = screen.rect
        guard resolvedAnchor?.edge == .top else { return rect }
        let limit = resolvedTopLimit
        rect.size.height = max(0, min(rect.height, limit - rect.minY))
        return rect
    }
}

/// Assertions for the `recover` scenario mode.
struct AgentRecoveryExpect: Codable, Equatable, Sendable {
    /// Minimum number of recoverable sessions the scan must find.
    var minRecoverable: Int?
    /// Requires the exported file to decode with a positive duration.
    var expectExportPlayable: Bool?
    /// Requires every zero-byte session to stay out of the recoverable list.
    var expectZeroByteHidden: Bool?
    /// Requires a second recovery of the same session to keep one list entry.
    var expectIdempotent: Bool?
    /// Allowed difference between catalog duration and exported duration.
    var maxDurationDeltaSeconds: Double?

    init(
        minRecoverable: Int? = nil,
        expectExportPlayable: Bool? = nil,
        expectZeroByteHidden: Bool? = nil,
        expectIdempotent: Bool? = nil,
        maxDurationDeltaSeconds: Double? = nil
    ) {
        self.minRecoverable = minRecoverable
        self.expectExportPlayable = expectExportPlayable
        self.expectZeroByteHidden = expectZeroByteHidden
        self.expectIdempotent = expectIdempotent
        self.maxDurationDeltaSeconds = maxDurationDeltaSeconds
    }
}

/// What one agent run does after launch.
enum AgentScenarioMode: String, CaseIterable, Sendable {
    /// Capture a real audio recording through the production controller.
    case record
    /// Capture a real screen recording, then stop it.
    case screen
    /// Scan for and adopt an interrupted recording, then export it.
    case recover
}

/// One reproducible recording scenario executed by the agent channel.
///
/// Scenarios are deliberately declarative: they select a real recording path and
/// optionally inject a failure (a main-thread block or a shorter readiness
/// deadline). They never replace production code with mocks.
struct AgentScenario: Codable, Equatable, Sendable {
    /// Assertions attached to the produced report.
    typealias Expect = AgentScenarioExpect

    /// Stable scenario name used in reports and logs.
    var name: String
    /// Seconds of audio to capture, counted from the first real sample.
    var audioSeconds: Double
    /// Seconds of screen video to capture, counted from the writer's first frame.
    var screenSeconds: Double
    /// How long to wait for the first captured sample before giving up.
    var firstSampleDeadlineSeconds: Double
    /// Injected main-thread block in milliseconds (0 disables it).
    var simulateMainStallMs: Int
    /// Whether the injected block runs immediately after readiness.
    var simulateStallAfterStart: Bool
    /// Audio source mode: `system`, `microphone`, or `systemAndMicrophone`.
    var audioMode: String
    /// Whether the harness warms the HUD window path before measuring.
    ///
    /// Defaults to `false`: a plain scenario measures the process's real cold start.
    var hudWarmup: Bool
    /// Seconds after launch to run the production HUD prewarm before recording.
    ///
    /// Harness-only: the `hud-first-use` scenario waits past the real launch
    /// prewarm delay, so it measures a normal user's first recording after the
    /// process has warmed instead of the raw cold-start path.
    var hudPrewarmAfterSeconds: Double?
    /// Whether to suppress the readiness observation so the deadline path runs.
    ///
    /// Harness-only failure injection: capture still runs for real, but the
    /// supervisor is told that no first sample arrived. Used to prove the deadline
    /// stops and saves while the main thread is blocked.
    var suppressFirstSample: Bool
    /// Whether to inject a denied screen-permission probe for this run.
    ///
    /// Harness-only injection: the system TCC state is never changed, but the
    /// controller's gate answers "denied" exactly as it would on a revoked grant.
    var simulateScreenPermissionDenied: Bool
    /// Whether to inject a failing screen audio engine factory for this run.
    ///
    /// Harness-only injection: the video path still runs for real, so the run
    /// proves a missing audio track never truncates the recording.
    var simulateScreenAudioFailure: Bool
    /// What the run does: record audio, record screen, or recover an interrupted session.
    var mode: String
    /// Pure shelf-layout exercise; when present, no recording path is entered at all.
    var shelf: AgentShelfScenario?
    /// Assertions for `recover` mode.
    var recoveryExpect: AgentRecoveryExpect?
    /// Assertions for `screen` mode.
    var screenExpect: AgentScreenExpect?
    /// Assertions evaluated against the run.
    var expect: Expect

    init(
        name: String,
        audioSeconds: Double = 5,
        screenSeconds: Double = 0,
        firstSampleDeadlineSeconds: Double = 15,
        simulateMainStallMs: Int = 0,
        simulateStallAfterStart: Bool = true,
        audioMode: String = "system",
        hudWarmup: Bool = false,
        hudPrewarmAfterSeconds: Double? = nil,
        suppressFirstSample: Bool = false,
        simulateScreenPermissionDenied: Bool = false,
        simulateScreenAudioFailure: Bool = false,
        mode: String = AgentScenarioMode.record.rawValue,
        shelf: AgentShelfScenario? = nil,
        recoveryExpect: AgentRecoveryExpect? = nil,
        screenExpect: AgentScreenExpect? = nil,
        expect: Expect = Expect()
    ) {
        self.name = name
        self.audioSeconds = audioSeconds
        self.screenSeconds = screenSeconds
        self.firstSampleDeadlineSeconds = firstSampleDeadlineSeconds
        self.simulateMainStallMs = simulateMainStallMs
        self.simulateStallAfterStart = simulateStallAfterStart
        self.audioMode = audioMode
        self.hudWarmup = hudWarmup
        self.hudPrewarmAfterSeconds = hudPrewarmAfterSeconds
        self.suppressFirstSample = suppressFirstSample
        self.simulateScreenPermissionDenied = simulateScreenPermissionDenied
        self.simulateScreenAudioFailure = simulateScreenAudioFailure
        self.mode = mode
        self.shelf = shelf
        self.recoveryExpect = recoveryExpect
        self.screenExpect = screenExpect
        self.expect = expect
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case audioSeconds
        case screenSeconds
        case firstSampleDeadlineSeconds
        case simulateMainStallMs
        case simulateStallAfterStart
        case audioMode
        case hudWarmup
        case hudPrewarmAfterSeconds
        case suppressFirstSample
        case simulateScreenPermissionDenied
        case simulateScreenAudioFailure
        case mode
        case shelf
        case recoveryExpect
        case screenExpect
        case expect
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        audioSeconds = try values.decodeIfPresent(Double.self, forKey: .audioSeconds) ?? 5
        screenSeconds = try values.decodeIfPresent(Double.self, forKey: .screenSeconds) ?? 0
        firstSampleDeadlineSeconds =
            try values.decodeIfPresent(Double.self, forKey: .firstSampleDeadlineSeconds) ?? 15
        simulateMainStallMs = try values.decodeIfPresent(Int.self, forKey: .simulateMainStallMs) ?? 0
        simulateStallAfterStart =
            try values.decodeIfPresent(Bool.self, forKey: .simulateStallAfterStart) ?? true
        audioMode = try values.decodeIfPresent(String.self, forKey: .audioMode) ?? "system"
        hudWarmup = try values.decodeIfPresent(Bool.self, forKey: .hudWarmup) ?? false
        hudPrewarmAfterSeconds = try values.decodeIfPresent(
            Double.self,
            forKey: .hudPrewarmAfterSeconds
        )
        suppressFirstSample = try values.decodeIfPresent(Bool.self, forKey: .suppressFirstSample) ?? false
        simulateScreenPermissionDenied =
            try values.decodeIfPresent(Bool.self, forKey: .simulateScreenPermissionDenied) ?? false
        simulateScreenAudioFailure =
            try values.decodeIfPresent(Bool.self, forKey: .simulateScreenAudioFailure) ?? false
        mode =
            try values.decodeIfPresent(String.self, forKey: .mode)
            ?? AgentScenarioMode.record.rawValue
        shelf = try values.decodeIfPresent(AgentShelfScenario.self, forKey: .shelf)
        recoveryExpect = try values.decodeIfPresent(AgentRecoveryExpect.self, forKey: .recoveryExpect)
        screenExpect = try values.decodeIfPresent(AgentScreenExpect.self, forKey: .screenExpect)
        expect = try values.decodeIfPresent(Expect.self, forKey: .expect) ?? Expect()
    }

    /// Loads and validates one scenario file.
    ///
    /// - Parameters:
    ///   - url: Scenario JSON on disk.
    ///   - data: Pre-loaded bytes; `nil` reads `url` from disk.
    /// - Returns: The decoded, validated scenario.
    /// - Throws: Decoding errors or ``ValidationError`` for unusable values.
    static func load(from url: URL, data: Data? = nil) throws -> AgentScenario {
        let contents = try data ?? Data(contentsOf: url)
        let scenario = try JSONDecoder().decode(AgentScenario.self, from: contents)
        try scenario.validate()
        return scenario
    }

    /// Rejects values that would make a run unbounded or meaningless.
    func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ValidationError.emptyName
        }
        if let prewarmDelay = hudPrewarmAfterSeconds {
            guard prewarmDelay.isFinite, prewarmDelay >= 0, prewarmDelay <= 30 else {
                throw ValidationError.invalidExpectation("hudPrewarmAfterSeconds must be within [0, 30]")
            }
        }
        if shelf != nil {
            // A shelf scenario is pure geometry: it never records, recovers, or captures,
            // so none of the recording-mode limits apply to it.
            try validateShelf()
            return
        }
        guard let scenarioMode = AgentScenarioMode(rawValue: mode) else {
            throw ValidationError.unknownMode(mode)
        }
        switch scenarioMode {
        case .recover:
            try validateRecovery()
        case .screen:
            try validateScreen()
        case .record:
            try validateAudio()
        }
    }

    private func validateRecovery() throws {
        if let minimum = recoveryExpect?.minRecoverable, minimum < 0 {
            throw ValidationError.invalidExpectation("minRecoverable must not be negative")
        }
        if let delta = recoveryExpect?.maxDurationDeltaSeconds, !delta.isFinite || delta <= 0 {
            throw ValidationError.invalidExpectation("maxDurationDeltaSeconds must be positive")
        }
    }

    private func validateScreen() throws {
        guard screenSeconds.isFinite, screenSeconds > 0, screenSeconds <= 3_600 else {
            throw ValidationError.invalidScreenSeconds(screenSeconds)
        }
        if let tolerance = screenExpect?.durationToleranceSeconds,
            !tolerance.isFinite || tolerance <= 0
        {
            throw ValidationError.invalidExpectation("durationToleranceSeconds must be positive")
        }
        if let minimum = screenExpect?.minChunkBytes, minimum < 0 {
            throw ValidationError.invalidExpectation("minChunkBytes must not be negative")
        }
        if let maximum = screenExpect?.maxChunkCount, maximum < 0 {
            throw ValidationError.invalidExpectation("maxChunkCount must not be negative")
        }
    }

    /// Rejects shelf specs whose geometry cannot produce a meaningful layout.
    private func validateShelf() throws {
        guard let shelf else { return }
        try validateShelfScreen(shelf.screen)
        guard shelf.cardHeight.isFinite, shelf.cardHeight > 0 else {
            throw ValidationError.invalidExpectation("shelf.cardHeight must be positive")
        }
        guard !shelf.cards.isEmpty else {
            throw ValidationError.invalidExpectation("shelf.cards must not be empty")
        }
        try validateShelfCards(shelf.cards, message: "shelf.cards entries must have positive sizes")
        guard shelf.resolvedAnchor != nil else {
            throw ValidationError.invalidExpectation("unknown shelf.anchor: \(shelf.anchor)")
        }
        guard shelf.resolvedMode != nil else {
            throw ValidationError.invalidExpectation("unknown shelf.mode: \(shelf.mode)")
        }
        guard shelf.resolvedAppearance != nil else {
            throw ValidationError.invalidExpectation("unknown shelf.appearance: \(shelf.appearance)")
        }
        for row in shelf.cardRows ?? [] {
            try validateShelfCardRow(row)
        }
        if let reopen = shelf.reopen {
            try validateShelfReopen(reopen)
        }
    }

    /// Rejects a shelf screen that is not a finite, non-empty rectangle.
    ///
    /// - Parameter screen: The scenario's usable screen frame.
    /// - Throws: ``ValidationError/invalidExpectation(_:)`` when the frame is unusable.
    private func validateShelfScreen(_ screen: AgentShelfScreen) throws {
        guard
            screen.width.isFinite,
            screen.width > 0,
            screen.height.isFinite,
            screen.height > 0,
            screen.originX.isFinite,
            screen.originY.isFinite
        else {
            throw ValidationError.invalidExpectation("shelf.screen must be a finite, non-empty frame")
        }
    }

    /// Rejects any card whose size is not finite and positive.
    ///
    /// - Parameters:
    ///   - cards: The cards to check.
    ///   - message: The failure text that names the owning field.
    /// - Throws: ``ValidationError/invalidExpectation(_:)`` for the first unusable card.
    private func validateShelfCards(_ cards: [AgentShelfScenario.Card], message: String) throws {
        for card in cards {
            guard card.width.isFinite, card.width > 0, card.height.isFinite, card.height > 0 else {
                throw ValidationError.invalidExpectation(message)
            }
        }
    }

    /// Rejects a named card row with no name, no cards, or an unusable card.
    ///
    /// - Parameter row: One `shelf.cardRows` entry.
    /// - Throws: ``ValidationError/invalidExpectation(_:)`` when the row is unusable.
    private func validateShelfCardRow(_ row: AgentShelfScenario.CardSet) throws {
        guard !row.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ValidationError.invalidExpectation("shelf.cardRows entries need a name")
        }
        guard !row.cards.isEmpty else {
            throw ValidationError.invalidExpectation("shelf.cardRows entry \(row.name) has no cards")
        }
        try validateShelfCards(
            row.cards,
            message: "shelf.cardRows entry \(row.name) has a non-positive card size"
        )
    }

    /// Rejects reopen timings outside `(0, 30]` seconds.
    ///
    /// - Parameter reopen: The scenario's reopen timings.
    /// - Throws: ``ValidationError/invalidExpectation(_:)`` when a timing is out of range.
    private func validateShelfReopen(_ reopen: AgentShelfScenario.Reopen) throws {
        let timings = [
            reopen.collapseDelaySeconds, reopen.cooldownSeconds, reopen.dwellSeconds,
        ]
        for timing in timings {
            guard timing.isFinite, timing > 0, timing <= 30 else {
                throw ValidationError.invalidExpectation("shelf.reopen timings must be within (0, 30]")
            }
        }
    }

    private func validateAudio() throws {
        guard audioSeconds.isFinite, audioSeconds > 0, audioSeconds <= 3_600 else {
            throw ValidationError.invalidAudioSeconds(audioSeconds)
        }
        guard firstSampleDeadlineSeconds.isFinite, firstSampleDeadlineSeconds > 0,
            firstSampleDeadlineSeconds <= 600
        else {
            throw ValidationError.invalidDeadline(firstSampleDeadlineSeconds)
        }
        guard simulateMainStallMs >= 0, simulateMainStallMs <= 60_000 else {
            throw ValidationError.invalidStall(simulateMainStallMs)
        }
        guard AgentScenarioAudioMode(rawValue: audioMode) != nil else {
            throw ValidationError.unknownAudioMode(audioMode)
        }
        if let limit = expect.hudFirstVisibleUnderMs, limit <= 0 {
            throw ValidationError.invalidExpectation("hudFirstVisibleUnderMs must be positive")
        }
        if let minimum = expect.minCheckpointCount, minimum < 0 {
            throw ValidationError.invalidExpectation("minCheckpointCount must not be negative")
        }
    }

    /// Value-level validation failures with readable descriptions.
    enum ValidationError: Error, Equatable, CustomStringConvertible {
        case emptyName
        case invalidAudioSeconds(Double)
        case invalidScreenSeconds(Double)
        case invalidDeadline(Double)
        case invalidStall(Int)
        case unknownAudioMode(String)
        case unknownMode(String)
        case invalidExpectation(String)

        var description: String {
            switch self {
            case .emptyName:
                return "scenario name is empty"
            case let .invalidAudioSeconds(value):
                return "audioSeconds must be within (0, 3600]: \(value)"
            case let .invalidScreenSeconds(value):
                return "screenSeconds must be within (0, 3600]: \(value)"
            case let .invalidDeadline(value):
                return "firstSampleDeadlineSeconds must be within (0, 600]: \(value)"
            case let .invalidStall(value):
                return "simulateMainStallMs must be within [0, 60000]: \(value)"
            case let .unknownAudioMode(value):
                return "unknown audioMode: \(value)"
            case let .unknownMode(value):
                return "unknown mode: \(value)"
            case let .invalidExpectation(message):
                return message
            }
        }
    }
}

/// Audio source modes accepted by a scenario file.
enum AgentScenarioAudioMode: String, CaseIterable, Sendable {
    case system
    case microphone
    case systemAndMicrophone
    /// No audio track; used to isolate the screen-video path.
    case none

    /// The screen-recording audio mode this scenario asks for, or `nil` to keep
    /// the user's preference (audio scenarios never use this).
    var screenMode: AudioSourceMode? {
        switch self {
        case .system: AudioSourceMode.system
        case .microphone: AudioSourceMode.microphone
        case .systemAndMicrophone: AudioSourceMode.systemAndMicrophone
        case .none: AudioSourceMode.none
        }
    }
}
