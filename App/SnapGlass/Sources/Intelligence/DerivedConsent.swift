import CryptoKit
import Foundation
import LibraryCore

// MARK: - Signals

/// One capability the derived layer may exercise.
///
/// The set mirrors the consent switches in `FlowPreferences`; nothing here can be
/// enabled by a system permission, an existing install, or a previous run.
enum DerivedSignal: String, Sendable, CaseIterable {
    /// A short title for a new recording or screenshot.
    case title
    /// A searchable local index over the library.
    case index
    /// Persisted passage text for that index.
    case text
    /// On-device speech recognition.
    case speech
    /// Persisted visual similarity features.
    case visual
}

// MARK: - Consent snapshot

/// One immutable view of what the user currently allows.
///
/// The derived layer captures this value when it queues work and compares it
/// again before it writes anything, so a revocation that lands while a job runs
/// can never commit its result.
struct DerivedConsentSnapshot: Sendable, Equatable {
    /// The user allows a short local title for new media.
    let autoTitle: Bool
    /// The user allows a searchable local index.
    let index: Bool
    /// The user allows passage text to be persisted for that index.
    let text: Bool
    /// The user allows on-device speech recognition.
    let speech: Bool
    /// The user allows persisted visual features.
    let visual: Bool

    /// Stable identity of this combination of choices.
    ///
    /// Records store the epoch they were written under. A different epoch makes
    /// an old record stale, so turning a switch off and on again never
    /// resurrects text that was cleared in between.
    let epoch: Int

    /// Version of the derivation rules that produced a record.
    let policyVersion: Int

    /// Nothing is allowed; the state of a fresh install.
    static let none = DerivedConsentSnapshot(
        autoTitle: false,
        index: false,
        text: false,
        speech: false,
        visual: false
    )

    /// Creates a snapshot and derives its epoch.
    ///
    /// - Parameters:
    ///   - autoTitle: Whether a local title is allowed.
    ///   - index: Whether a local index is allowed.
    ///   - text: Whether passage text may be persisted.
    ///   - speech: Whether on-device speech recognition is allowed.
    ///   - visual: Whether visual features may be persisted.
    init(autoTitle: Bool, index: Bool, text: Bool, speech: Bool, visual: Bool) {
        self.autoTitle = autoTitle
        self.index = index
        self.text = text
        self.speech = speech
        self.visual = visual
        policyVersion = DerivedPolicy.version
        let bitPattern: UInt64 =
            (autoTitle ? 1 : 0)
            | (index ? 2 : 0)
            | (text ? 4 : 0)
            | (speech ? 8 : 0)
            | (visual ? 16 : 0)
        epoch = Self.makeEpoch(bitPattern: bitPattern, policyVersion: policyVersion)
    }

    /// Whether any signal is on at all.
    var isEmpty: Bool { !autoTitle && !index && !text && !speech && !visual }

    /// Whether a title may be generated and kept.
    var allowsTitle: Bool { autoTitle }

    /// Whether a search may run at all.
    ///
    /// Titles alone are searchable, so the index switch is what decides; the text
    /// switch only decides whether passages may be persisted.
    var allowsSearch: Bool { index }

    /// Whether passage text may be stored and searched.
    var allowsPassageText: Bool { index && text }

    /// Whether speech recognition may be asked for.
    ///
    /// Asking for a transcript is only useful for a title or for a persisted
    /// passage, so an idle speech switch never starts an engine.
    var allowsSpeech: Bool { speech && (autoTitle || allowsPassageText) }

    /// Whether persisted visual features are allowed.
    ///
    /// No visual feature store exists in this build; the flag is carried so a
    /// later adapter cannot read a stale value.
    var allowsVisual: Bool { index && visual }

    /// Whether `other` still permits everything this snapshot was taken under.
    ///
    /// A job that was queued under a wider permission never commits after a
    /// narrower one is chosen.
    func permits(_ other: DerivedConsentSnapshot) -> Bool {
        (autoTitle ? other.autoTitle : true)
            && (index ? other.index : true)
            && (text ? other.text : true)
            && (speech ? other.speech : true)
            && (visual ? other.visual : true)
            && policyVersion == other.policyVersion
    }

    private static func makeEpoch(bitPattern: UInt64, policyVersion: Int) -> Int {
        // FNV-1a over the bit pattern: stable across launches, independent of the
        // order in which the switches were turned on.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        let seed = "\(bitPattern):\(policyVersion)"
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return Int(truncatingIfNeeded: hash & 0x7fff_ffff)
    }
}

// MARK: - Consent windows

extension DerivedConsentSnapshot {
    /// Stored consent epochs and the moment each one came into force.
    private static let enabledAtKey = "com.snapglass.intelligence.derivedEnabledAt"

    /// Returns or records the start of this consent window after a grant.
    /// New products must not trigger a scan of an existing library.
    @MainActor
    func enabledAt(in defaults: UserDefaults) -> Date {
        let key = String(epoch)
        var stored = defaults.dictionary(forKey: Self.enabledAtKey) as? [String: Double] ?? [:]
        if let value = stored[key] {
            return Date(timeIntervalSince1970: value)
        }
        let now = Date()
        stored[key] = now.timeIntervalSince1970
        if stored.count > 8 {
            // Keep the newest windows only; an old epoch is unreachable because a
            // revoked consent clears what it allowed.
            let trimmed = stored.sorted { $0.value > $1.value }.prefix(8)
            stored = Dictionary(uniqueKeysWithValues: trimmed.map { ($0.key, $0.value) })
        }
        defaults.set(stored, forKey: Self.enabledAtKey)
        return now
    }
}

// MARK: - Reader

/// Reads the current consent from the one store that owns it.
@MainActor
enum DerivedConsentReader {
    /// Snapshot of the switches that are in force right now.
    ///
    /// `isActive(_:)` already applies each switch's requirements and the cloud
    /// availability rule, so a half-configured state can never read as consent.
    static func current() -> DerivedConsentSnapshot {
        let preferences = FlowPreferences.shared
        return DerivedConsentSnapshot(
            autoTitle: preferences.isActive(.autoTitle),
            index: preferences.isActive(.localIndex),
            text: preferences.isActive(.searchableText),
            speech: preferences.isActive(.speech),
            visual: preferences.isActive(.visualIndex)
        )
    }
}

// MARK: - Policy

/// Limits and versions shared by the vault, the index and the title policy.
///
/// These are product limits, not measurements: every number is enforced before a
/// write, and reaching one pauses work instead of dropping an original.
enum DerivedPolicy {
    /// Version of the derivation and sanitation rules.
    ///
    /// v1 could derive titles from fragments of email addresses or URLs.
    /// Reject those results without changing the vault format or rewriting originals.
    static let version = 2

    /// Ceiling for the whole encrypted derived store.
    static let maximumTotalBytes = 256 * 1024 * 1024

    /// Ceiling for one item's encrypted record.
    static let maximumItemBytes = 8 * 1024 * 1024

    /// Ceiling for one item's passage count.
    static let maximumPassagesPerItem = 600

    /// Hits returned per item before the reader sees the rest.
    static let hitsPerItem = 3

    /// Hits returned for one query.
    static let maximumHits = 40

    /// Characters of context kept around a match.
    static let excerptRadius = 90

    /// Age limit for a record, or `nil` to keep it until consent or source moves.
    ///
    /// There is no product decision for a retention period yet, so nothing is
    /// expired by age; a record still becomes stale when its consent epoch, its
    /// policy version or its source revision changes.
    static let maximumRecordAge: TimeInterval? = nil
}

// MARK: - Scopes

/// Identity of the shard a derived record belongs to.
///
/// A record is written under the roots it was read from, so two recordings with
/// the same session identifier on different volumes never share a row.
enum DerivedScope {
    /// Screenshots have no recording roots; one shard covers them.
    static let screenshots = "shots"

    /// Opaque shard identifier for `item`.
    ///
    /// - Parameter item: Library row the record describes.
    /// - Returns: A stable identifier that never contains a user path.
    static func identifier(for item: LibraryCore.LibraryItem) -> String {
        switch item {
        case .screenshot:
            return screenshots
        case .recording(let group):
            let roots = group.roots.map { $0.standardizedFileURL.path }.sorted()
            guard !roots.isEmpty else { return "unrooted" }
            return "roots:" + DerivedDigest.hex(roots.joined(separator: "\u{1F}")).prefix(24)
        }
    }
}

/// Short, stable digests used for opaque file and scope names.
enum DerivedDigest {
    /// Lowercase hexadecimal SHA-256 of a string.
    ///
    /// - Parameter value: Text to digest.
    /// - Returns: 64 hexadecimal characters.
    static func hex(_ value: String) -> String {
        hex(Data(value.utf8))
    }

    /// Lowercase hexadecimal SHA-256 of data.
    ///
    /// - Parameter data: Bytes to digest.
    /// - Returns: 64 hexadecimal characters.
    static func hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Lowercase hexadecimal SHA-256 of data prefixed with a salt.
    ///
    /// - Parameters:
    ///   - salt: Per-scope random salt.
    ///   - value: Text to digest.
    /// - Returns: 64 hexadecimal characters.
    static func saltedHex(_ salt: Data, _ value: String) -> String {
        var combined = salt
        combined.append(Data(value.utf8))
        return hex(combined)
    }
}

// MARK: - Tombstones

/// In-memory record of items whose derived data must never be read again.
///
/// The deletion door calls this from whatever thread the deletion runs on, so it
/// is a lock-protected value rather than an actor: a search that is already
/// running must be able to see the tombstone on its next check, before the
/// original file moves.
final class DerivedTombstones: @unchecked Sendable {
    /// Process-wide tombstones.
    static let shared = DerivedTombstones()

    private let lock = NSLock()
    private var sealed: Set<String> = []
    private let limit = 4096

    /// Marks identifiers as unreadable.
    ///
    /// - Parameter ids: Library item identifiers to seal.
    func seal(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        sealed.formUnion(ids)
        if sealed.count > limit {
            // The set only needs to outlive the deletions of this session; a
            // bounded set keeps a long-running process from growing forever.
            sealed = Set(sealed.suffix(limit / 2))
        }
    }

    /// Marks identifiers as unreadable.
    ///
    /// - Parameter ids: Library item identifiers to seal.
    func seal(_ ids: [String]) {
        seal(Set(ids))
    }

    /// Whether an identifier has been sealed.
    ///
    /// - Parameter id: Library item identifier.
    /// - Returns: `true` when the item must not be read from the derived store.
    func isSealed(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sealed.contains(id)
    }

    /// Drops tombstones for identifiers the library no longer holds.
    ///
    /// - Parameter ids: Identifiers still present in the current corpus.
    func keep(only ids: Set<String>) {
        lock.lock()
        defer { lock.unlock() }
        sealed.formIntersection(ids)
    }

    /// Forgets every tombstone.
    func clear() {
        lock.lock()
        defer { lock.unlock() }
        sealed.removeAll()
    }

    /// Current tombstones, for diagnostics and the rebuild path.
    func all() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return sealed
    }
}
