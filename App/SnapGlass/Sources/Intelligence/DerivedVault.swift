import CoreGraphics
import CryptoKit
import Foundation
import OSLog
import Security
import SharedKit

// MARK: - Stored models

/// A rectangle normalized to the coordinate space of one screenshot.
///
/// The origin is the top-left of the image and both sides are in `0...1`, so a
/// window that redraws at another scale keeps the same highlight. The value is
/// only ever produced from real pixel geometry; nothing here guesses a line box.
struct DerivedNormalizedRect: Codable, Sendable, Hashable {
    /// Distance from the left edge, in `0...1`.
    let originX: Double
    /// Distance from the top edge, in `0...1`.
    let originY: Double
    /// Width in `0...1`.
    let width: Double
    /// Height in `0...1`.
    let height: Double

    /// Encoded keys keep the wire names, so a record written before this type was
    /// renamed still decodes.
    private enum CodingKeys: String, CodingKey {
        case originX = "x"
        case originY = "y"
        case width
        case height
    }

    /// Rectangle in the index's top-left normalized space.
    var cgRect: CGRect { CGRect(x: originX, y: originY, width: width, height: height) }

    /// Builds a normalized rectangle from a pixel rectangle.
    ///
    /// - Parameters:
    ///   - pixelRect: Rectangle in the image's own pixel space, top-left origin.
    ///   - pixelSize: Size of the image the rectangle belongs to.
    /// - Returns: The normalized rectangle, or `nil` when the geometry is unusable.
    static func normalized(pixelRect: CGRect, pixelSize: CGSize) -> DerivedNormalizedRect? {
        guard pixelSize.width > 0, pixelSize.height > 0,
            pixelRect.width > 0, pixelRect.height > 0,
            pixelRect.minX.isFinite, pixelRect.minY.isFinite
        else { return nil }
        let left = min(max(pixelRect.minX / pixelSize.width, 0), 1)
        let top = min(max(pixelRect.minY / pixelSize.height, 0), 1)
        let width = min(pixelRect.width / pixelSize.width, 1 - left)
        let height = min(pixelRect.height / pixelSize.height, 1 - top)
        guard width > 0, height > 0 else { return nil }
        return DerivedNormalizedRect(originX: left, originY: top, width: width, height: height)
    }
}

/// One place a title was drawn from: the shortest thing that lets the reader go
/// back to the words without storing them (segment, role, position).
struct DerivedTitleLocator: Codable, Sendable, Hashable {
    /// Segment the evidence came from.
    let segmentID: UUID
    /// Track role, such as `mix` or `microphone`.
    let role: String
    /// Position inside the segment, in seconds.
    let seconds: Double
}

/// The stored title state of one item.
struct DerivedStoredTitle: Codable, Sendable, Equatable {
    /// Who owns the visible name.
    enum Kind: String, Codable, Sendable {
        /// Generated on this Mac and allowed to be replaced by a newer result.
        case auto
        /// Written or confirmed by the user; never replaced automatically.
        case manual
        /// The user cleared the name or asked for no more suggestions.
        case suppressed
    }

    /// Owner of the name.
    var kind: Kind
    /// Visible text, or `nil` for a suppressed row.
    var text: String?
    /// Monotonic version; every write bumps it and stale writers are refused.
    var version: Int
    /// When the automatic result was produced.
    var generatedAt: Date?
    /// Consent epoch and policy version the value was written under.
    var consentEpoch: Int
    var policyVersion: Int
    /// Where the words came from.
    var locators: [DerivedTitleLocator]

    /// Whether this value may still be shown under `consent`.
    ///
    /// - Parameter consent: Current consent snapshot.
    /// - Returns: `true` when the value belongs to this consent and policy.
    func isValid(under consent: DerivedConsentSnapshot) -> Bool {
        consentEpoch == consent.epoch && policyVersion == DerivedPolicy.version
    }
}

/// One searchable passage inside a recording.
struct DerivedStoredPassage: Codable, Sendable, Hashable {
    /// Segment the words were heard or read in.
    let segmentID: UUID
    /// Track role, or `text` for a captured frame.
    let role: String
    /// Position inside the segment, in seconds.
    let seconds: Double
    /// Authorised words.
    let text: String
    /// Line box for a frame capture, when one was verified.
    let rect: DerivedNormalizedRect?
}

/// How far processing got for one item.
struct DerivedCoverage: Codable, Sendable, Equatable {
    /// Processing state of one item.
    enum State: String, Codable, Sendable {
        /// Never processed.
        case none
        /// Some units were processed.
        case partial
        /// Every unit the media reader could reach was processed.
        case complete
        /// Processing failed; the item stays unsearchable until a rebuild.
        case failed
    }

    /// State of the item.
    var state: State = .none
    /// Units the reader returned.
    var processedUnits: Int = 0
    /// Units the reader was asked for.
    var totalUnits: Int = 0
    /// Why the last attempt failed; a short, non-quoting reason.
    var reason: String?
}

/// Everything the vault keeps for one item.
struct DerivedRecord: Codable, Sendable {
    /// Library item identifier, such as `rec:<uuid>`.
    let itemID: String
    /// Shard the record belongs to.
    let scopeID: String
    /// Library revision of the source the record was built from.
    let sourceRevision: Int
    /// Consent epoch the record was written under.
    let consentEpoch: Int
    /// Policy version the record was written under.
    let policyVersion: Int
    /// Time of the last successful write.
    let updatedAt: Date
    /// Title state, when one was produced.
    var title: DerivedStoredTitle?
    /// Authorised passages.
    var passages: [DerivedStoredPassage]
    /// How far processing got.
    var coverage: DerivedCoverage

    /// Whether the record may still be read under `consent`.
    ///
    /// - Parameter consent: Current consent snapshot.
    /// - Returns: `true` when consent and policy still match.
    func isValid(under consent: DerivedConsentSnapshot) -> Bool {
        consentEpoch == consent.epoch && policyVersion == DerivedPolicy.version
    }
}

/// Per-shard bookkeeping written in one encrypted file.
struct DerivedScopeManifest: Codable, Sendable {
    /// Format version of the manifest itself.
    var version: Int = 1
    /// Shard this manifest describes.
    var scopeID: String
    /// Monotonic revision; every commit bumps it.
    var revision: UInt64 = 0
    /// Title state, encrypted record size, source revision, last write, coverage.
    var titles: [String: DerivedStoredTitle] = [:]
    var bytes: [String: Int] = [:]
    var sources: [String: Int] = [:]
    var updated: [String: Date] = [:]
    var coverage: [String: DerivedCoverage] = [:]
    /// Time of the last write to this manifest.
    var updatedAt: Date = .distantPast
}

// MARK: - Write key and revision

/// Identity of one write, so a stale writer can be refused.
struct DerivedWriteKey: Sendable, Hashable {
    /// Shard the write belongs to.
    let scopeID: String
    /// Item the write describes.
    let itemID: String
    /// Library revision the writer read.
    let sourceRevision: Int
    /// Title version the writer saw before it started.
    let titleVersion: Int
    /// Consent epoch the writer started under.
    let consentEpoch: Int
    /// Policy version the writer started under.
    let policyVersion: Int
}

/// Monotonic revision of a shard.
struct DerivedRevision: Sendable, Comparable {
    /// Stored value.
    let value: UInt64

    /// Orders revisions.
    static func < (lhs: DerivedRevision, rhs: DerivedRevision) -> Bool {
        lhs.value < rhs.value
    }
}

// MARK: - Errors

/// Failures the vault reports to its caller.
enum DerivedVaultError: Error, Equatable {
    /// The store refused to answer after an invalidation could not be persisted.
    case sealed
    /// The title moved on while this writer was working.
    case staleTitle
    /// The source library row moved on while this writer was working.
    case staleSource
    /// The consent this writer started under is no longer in force.
    case staleConsent
    /// No key material is available, so nothing may be written.
    case unavailable
    /// The record cannot be made to fit the per-item limit.
    case tooLarge
    /// A stored file did not authenticate or did not belong to the requested item.
    case corrupted
}

// MARK: - Vault

/// Encrypted, sharded store for derived titles and passages.
///
/// Layout, under `Application Support/SnapGlass/Intelligence/Derived/v1/`:
///
/// ```text
/// <scope digest>/
///     salt.bin        random per-shard salt used for opaque item names
///     manifest.enc    titles, sizes and coverage
///     <item name>.enc one item's passages
/// ```
///
/// Every file is AES-GCM ciphertext before it reaches the temporary file, item
/// names are salted digests, and the record verifies its own identifier after
/// decryption, so a swapped file is refused instead of being attributed to the
/// wrong row. The key lives in its own `Security/derived-v1.key` and is created
/// on the first authorised write only.
actor DerivedVault {
    /// Process-wide vault.
    static let shared = DerivedVault()

    private let fileManager: FileManager
    private let baseURL: URL
    private let keyURL: URL
    private let logger = Logger(subsystem: "com.snapglass", category: "derived.vault")

    private var crypto: CryptoService?
    private var manifests: [String: DerivedScopeManifest] = [:]
    private var salts: [String: Data] = [:]
    private var isSealed = false

    /// Creates a vault over a directory and a key file.
    ///
    /// - Parameters:
    ///   - fileManager: File manager used for every probe and write.
    ///   - baseURL: Root of the encrypted derived store.
    ///   - keyURL: Key file, separate from the history key.
    init(
        fileManager: FileManager = .default,
        baseURL: URL = URL.appSupportDirectory
            .appendingPathComponent("Intelligence", isDirectory: true)
            .appendingPathComponent("Derived", isDirectory: true),
        keyURL: URL = URL.appSupportDirectory
            .appendingPathComponent("Security", isDirectory: true)
            .appendingPathComponent("derived-v1.key")
    ) {
        self.fileManager = fileManager
        self.baseURL = baseURL
        self.keyURL = keyURL
    }

    // MARK: Reads

    /// Titles of one shard.
    ///
    /// - Parameter scopeID: Shard identifier.
    /// - Returns: Stored titles, or an empty map when nothing was written yet.
    /// - Throws: ``DerivedVaultError/sealed`` when the store refuses to answer.
    func titles(scopeID: String) throws -> [String: DerivedStoredTitle] {
        try requireReadable()
        guard let manifest = try manifestOrNil(scopeID) else { return [:] }
        return manifest.titles
    }

    /// Records for a set of items, decrypted on demand.
    ///
    /// - Parameters:
    ///   - scopeID: Shard identifier.
    ///   - itemIDs: Items to read; unknown items are skipped.
    ///   - consent: Snapshot the records must still belong to.
    /// - Returns: Records keyed by item identifier.
    func records(
        scopeID: String,
        itemIDs: [String],
        consent: DerivedConsentSnapshot
    ) -> [String: DerivedRecord] {
        guard !isSealed, consent.allowsPassageText,
            let manifest = try? manifestOrNil(scopeID)
        else { return [:] }
        var result: [String: DerivedRecord] = [:]
        for itemID in itemIDs where manifest.bytes[itemID] != nil {
            guard let record = try? readRecord(scopeID: scopeID, itemID: itemID),
                record.isValid(under: consent)
            else { continue }
            result[itemID] = record
        }
        return result
    }

    /// Coverage of every item in a shard, for the honest status line.
    ///
    /// - Parameter scopeID: Shard identifier.
    /// - Returns: Coverage keyed by item identifier.
    func coverage(scopeID: String) -> [String: DerivedCoverage] {
        guard !isSealed, let manifest = manifests[scopeID] else { return [:] }
        return manifest.coverage
    }

    // MARK: Writes

    /// Writes one record if the writer still holds the current version.
    ///
    /// Ciphertext, then the manifest that makes it visible: a failure between the
    /// two leaves the record unreferenced, which is the conservative state.
    ///
    /// - Parameters:
    ///   - key: Identity of this write.
    ///   - record: Record to store.
    /// - Returns: The new shard revision.
    /// - Throws: A stale title, source or consent error when a newer state won.
    @discardableResult
    func commitIfCurrent(key: DerivedWriteKey, record: DerivedRecord) throws -> DerivedRevision {
        guard !isSealed else { throw DerivedVaultError.sealed }
        guard key.itemID == record.itemID, key.scopeID == record.scopeID,
            key.consentEpoch == record.consentEpoch,
            key.policyVersion == record.policyVersion
        else { throw DerivedVaultError.staleConsent }

        var manifest = try manifestOrNil(key.scopeID) ?? DerivedScopeManifest(scopeID: key.scopeID)
        if let existing = manifest.titles[key.itemID], existing.version > key.titleVersion {
            throw DerivedVaultError.staleTitle
        }
        if let source = manifest.sources[key.itemID], source > key.sourceRevision {
            throw DerivedVaultError.staleSource
        }

        var stored = record
        stored = try trimmedToItemLimit(stored)
        let payload = try encode(stored)
        let service = try cryptoService()
        let envelope = Envelope(name: itemName(scopeID: key.scopeID, itemID: key.itemID), record: stored)
        let sealed = try service.encrypt(try encode(envelope))
        try write(sealed, to: recordURL(scopeID: key.scopeID, itemID: key.itemID))

        manifest.revision &+= 1
        manifest.updatedAt = Date()
        manifest.bytes[key.itemID] = payload.count
        manifest.sources[key.itemID] = key.sourceRevision
        manifest.updated[key.itemID] = Date()
        manifest.coverage[key.itemID] = stored.coverage
        if let title = stored.title {
            manifest.titles[key.itemID] = title
        }
        try writeManifest(manifest)
        manifests[key.scopeID] = manifest
        try enforceBudget(keeping: key.itemID)
        logger.debug("Derived record committed for a \(key.scopeID, privacy: .public) shard")
        return DerivedRevision(value: manifest.revision)
    }

    /// Writes the title of one item without touching its passages.
    ///
    /// - Parameters:
    ///   - scopeID: Shard identifier.
    ///   - itemID: Library item identifier.
    ///   - title: Title state to make visible.
    /// - Returns: The new shard revision.
    /// - Throws: ``DerivedVaultError/sealed`` when the store refuses to write, and
    ///   ``DerivedVaultError/staleTitle`` when a newer title already won.
    @discardableResult
    func storeTitle(scopeID: String, itemID: String, title: DerivedStoredTitle) throws -> DerivedRevision {
        guard !isSealed else { throw DerivedVaultError.sealed }
        var manifest = try manifestOrNil(scopeID) ?? DerivedScopeManifest(scopeID: scopeID)
        if let existing = manifest.titles[itemID], existing.version > title.version {
            throw DerivedVaultError.staleTitle
        }
        manifest.titles[itemID] = title
        manifest.revision &+= 1
        manifest.updatedAt = Date()
        manifest.updated[itemID] = Date()
        try writeManifest(manifest)
        manifests[scopeID] = manifest
        return DerivedRevision(value: manifest.revision)
    }

    /// Removes one item's record and every trace of it in the manifest.
    ///
    /// - Parameters:
    ///   - scopeID: Shard identifier.
    ///   - itemIDs: Items to forget.
    /// - Returns: Whether the persisted invalidation succeeded.
    @discardableResult
    func remove(scopeID: String, itemIDs: [String]) -> Bool {
        guard !itemIDs.isEmpty else { return true }
        var success = true
        for itemID in itemIDs {
            do {
                try removeIfExists(recordURL(scopeID: scopeID, itemID: itemID))
            } catch {
                success = false
                logger.error("Unable to remove a derived record: \(error.localizedDescription, privacy: .public)")
            }
        }
        var manifest: DerivedScopeManifest
        do {
            guard let loaded = try manifestOrNil(scopeID) else { return success }
            manifest = loaded
        } catch {
            // An unreadable manifest cannot be edited; the record files are gone
            // and the shard must not be trusted until it is rebuilt.
            seal()
            return false
        }
        for itemID in itemIDs {
            manifest.titles.removeValue(forKey: itemID)
            manifest.bytes.removeValue(forKey: itemID)
            manifest.sources.removeValue(forKey: itemID)
            manifest.updated.removeValue(forKey: itemID)
            manifest.coverage.removeValue(forKey: itemID)
        }
        manifest.revision &+= 1
        manifest.updatedAt = Date()
        do {
            try writeManifest(manifest)
            manifests[scopeID] = manifest
        } catch {
            success = false
            seal()
            logger.error("Derived manifest could not record an invalidation")
        }
        return success
    }

    /// Drops every shard's passages and keeps the titles.
    ///
    /// Used when content search is turned off while naming stays on.
    func dropPassages() {
        for scopeID in allScopeIDs() {
            guard var manifest = manifests[scopeID] else { continue }
            let stored = Array(manifest.bytes.keys)
            for itemID in stored {
                try? removeIfExists(recordURL(scopeID: scopeID, itemID: itemID))
            }
            manifest.bytes.removeAll()
            manifest.sources.removeAll()
            manifest.coverage.removeAll()
            manifest.revision &+= 1
            manifest.updatedAt = Date()
            if (try? writeManifest(manifest)) != nil {
                manifests[scopeID] = manifest
            }
        }
    }

    /// Drops automatically generated titles of every shard.
    ///
    /// A name the user wrote or kept is not an automatic result and stays.
    func dropAutoTitles() {
        for scopeID in allScopeIDs() {
            guard var manifest = manifests[scopeID] else { continue }
            let automatic = manifest.titles.filter { $0.value.kind == .auto }.map(\.key)
            guard !automatic.isEmpty else { continue }
            for itemID in automatic {
                manifest.titles.removeValue(forKey: itemID)
            }
            manifest.revision &+= 1
            manifest.updatedAt = Date()
            if (try? writeManifest(manifest)) != nil {
                manifests[scopeID] = manifest
            }
        }
    }

    /// Removes the whole encrypted store.
    func clearAll() {
        do {
            if fileManager.fileExists(atPath: baseURL.path) {
                try fileManager.removeItem(at: baseURL)
            }
        } catch {
            logger.error("Derived store could not be removed: \(error.localizedDescription, privacy: .public)")
            seal()
        }
        manifests.removeAll()
        salts.removeAll()
    }

    /// Refuses every later read.
    ///
    /// Used when an invalidation could not be persisted: the only honest answer
    /// left is to stop answering until the source list is reconciled.
    func seal() {
        isSealed = true
    }

    /// Whether the store currently refuses to answer.
    func sealedState() -> Bool { isSealed }

    // MARK: Storage helpers

    private struct Envelope: Codable {
        let name: String
        let record: DerivedRecord
    }

    private func requireReadable() throws {
        guard !isSealed else { throw DerivedVaultError.sealed }
    }

    private func cryptoService() throws -> CryptoService {
        if let crypto { return crypto }
        do {
            let service = try CryptoService(keyURL: keyURL)
            crypto = service
            return service
        } catch {
            logger.error("Derived key is unavailable")
            throw DerivedVaultError.unavailable
        }
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(value)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(type, from: data)
    }

    private func scopeDirectory(_ scopeID: String) -> URL {
        baseURL
            .appendingPathComponent("v1", isDirectory: true)
            .appendingPathComponent(String(DerivedDigest.hex(scopeID).prefix(24)), isDirectory: true)
    }

    private func manifestURL(_ scopeID: String) -> URL {
        scopeDirectory(scopeID).appendingPathComponent("manifest.enc")
    }

    private func saltURL(_ scopeID: String) -> URL {
        scopeDirectory(scopeID).appendingPathComponent("salt.bin")
    }

    private func itemName(scopeID: String, itemID: String) -> String {
        guard let salt = try? salt(for: scopeID) else {
            return DerivedDigest.hex("unsalted:" + itemID)
        }
        return DerivedDigest.saltedHex(salt, itemID)
    }

    private func recordURL(scopeID: String, itemID: String) -> URL {
        scopeDirectory(scopeID).appendingPathComponent(itemName(scopeID: scopeID, itemID: itemID) + ".enc")
    }

    private func salt(for scopeID: String) throws -> Data {
        if let salt = salts[scopeID] { return salt }
        if let data = try? Data(contentsOf: saltURL(scopeID)), data.count >= 16 {
            salts[scopeID] = data
            return data
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else { throw DerivedVaultError.unavailable }
        let salt = Data(bytes)
        try write(salt, to: saltURL(scopeID))
        salts[scopeID] = salt
        return salt
    }

    private func manifestOrNil(_ scopeID: String) throws -> DerivedScopeManifest? {
        if let manifest = manifests[scopeID] { return manifest }
        guard fileManager.fileExists(atPath: keyURL.path),
            let data = try? Data(contentsOf: manifestURL(scopeID))
        else { return nil }
        guard let service = try? cryptoService(),
            let plain = try? service.decrypt(data),
            let manifest = try? decode(DerivedScopeManifest.self, from: plain),
            manifest.scopeID == scopeID
        else {
            logger.error("Derived manifest did not authenticate")
            throw DerivedVaultError.corrupted
        }
        manifests[scopeID] = manifest
        return manifest
    }

    private func readRecord(scopeID: String, itemID: String) throws -> DerivedRecord? {
        guard fileManager.fileExists(atPath: keyURL.path) else { return nil }
        guard let data = try? Data(contentsOf: recordURL(scopeID: scopeID, itemID: itemID)) else { return nil }
        guard let service = try? cryptoService(),
            let plain = try? service.decrypt(data),
            let envelope = try? decode(Envelope.self, from: plain),
            envelope.record.itemID == itemID,
            envelope.record.scopeID == scopeID
        else {
            logger.error("Derived record did not authenticate")
            throw DerivedVaultError.corrupted
        }
        return envelope.record
    }

    private func writeManifest(_ manifest: DerivedScopeManifest) throws {
        let service = try cryptoService()
        let sealed = try service.encrypt(try encode(manifest))
        try write(sealed, to: manifestURL(manifest.scopeID))
    }

    /// Writes ciphertext only: the temporary file never holds plaintext.
    private func write(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let temp = directory.appendingPathComponent(".\(UUID().uuidString).tmp")
        do {
            try data.write(to: temp)
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temp.path)
            if fileManager.fileExists(atPath: url.path) {
                _ = try fileManager.replaceItemAt(url, withItemAt: temp)
            } else {
                try fileManager.moveItem(at: temp, to: url)
            }
        } catch {
            try? fileManager.removeItem(at: temp)
            throw error
        }
    }

    private func removeIfExists(_ url: URL) throws {
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.removeItem(at: url)
    }

    private func trimmedToItemLimit(_ record: DerivedRecord) throws -> DerivedRecord {
        var trimmed = record
        if trimmed.passages.count > DerivedPolicy.maximumPassagesPerItem {
            trimmed.passages = Array(trimmed.passages.prefix(DerivedPolicy.maximumPassagesPerItem))
        }
        // Drop the tail of the passage list until the encoded record fits. A
        // title survives alone when a long transcript is over budget.
        while !trimmed.passages.isEmpty, try encode(trimmed).count > DerivedPolicy.maximumItemBytes {
            let keep = max(0, trimmed.passages.count / 2)
            trimmed.passages = Array(trimmed.passages.prefix(keep))
        }
        if try encode(trimmed).count > DerivedPolicy.maximumItemBytes {
            trimmed.passages = []
        }
        guard try encode(trimmed).count <= DerivedPolicy.maximumItemBytes else {
            throw DerivedVaultError.tooLarge
        }
        return trimmed
    }

    private func totalBytes() -> Int {
        manifests.values.reduce(0) { partial, manifest in
            partial + manifest.bytes.values.reduce(0, +)
        }
    }

    /// Every shard the store knows about, cached or on disk.
    ///
    /// Directory names are digests, so the shard identifier comes from the
    /// manifest inside each directory; an unreadable shard is left alone rather
    /// than deleted by guesswork.
    private func allScopeIDs() -> [String] {
        var identifiers = Set(manifests.keys)
        let root = baseURL.appendingPathComponent("v1", isDirectory: true)
        guard
            let directories = try? fileManager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        else { return Array(identifiers) }
        for directory in directories {
            let url = directory.appendingPathComponent("manifest.enc")
            guard fileManager.fileExists(atPath: url.path),
                let data = try? Data(contentsOf: url),
                let service = try? cryptoService(),
                let plain = try? service.decrypt(data),
                let manifest = try? decode(DerivedScopeManifest.self, from: plain)
            else { continue }
            manifests[manifest.scopeID] = manifest
            identifiers.insert(manifest.scopeID)
        }
        return Array(identifiers)
    }

    /// One record the budget may drop: shard, item, last write and encrypted size.
    ///
    /// The current writer is never a candidate, and ties are broken by shard and
    /// item identity so the same store always evicts the same rows instead of
    /// depending on dictionary iteration order.
    private struct EvictionCandidate {
        let scopeID: String
        let itemID: String
        let updatedAt: Date
        let bytes: Int
    }

    /// Records the budget may evict, oldest write first.
    private func evictionCandidates(excluding itemID: String) -> [EvictionCandidate] {
        var candidates: [EvictionCandidate] = []
        for (scopeID, manifest) in manifests {
            for (storedItemID, updatedAt) in manifest.updated where storedItemID != itemID {
                candidates.append(
                    EvictionCandidate(
                        scopeID: scopeID,
                        itemID: storedItemID,
                        updatedAt: updatedAt,
                        bytes: manifest.bytes[storedItemID] ?? 0
                    )
                )
            }
        }
        return candidates.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
            if lhs.scopeID != rhs.scopeID { return lhs.scopeID < rhs.scopeID }
            return lhs.itemID < rhs.itemID
        }
    }

    private func enforceBudget(keeping itemID: String) throws {
        var total = totalBytes()
        guard total > DerivedPolicy.maximumTotalBytes else { return }
        for candidate in evictionCandidates(excluding: itemID) {
            guard total > DerivedPolicy.maximumTotalBytes else { break }
            guard var manifest = manifests[candidate.scopeID] else { continue }
            try? removeIfExists(recordURL(scopeID: candidate.scopeID, itemID: candidate.itemID))
            manifest.bytes.removeValue(forKey: candidate.itemID)
            manifest.sources.removeValue(forKey: candidate.itemID)
            manifest.updated.removeValue(forKey: candidate.itemID)
            manifest.coverage[candidate.itemID] = DerivedCoverage(state: .none)
            manifest.revision &+= 1
            manifest.updatedAt = Date()
            try? writeManifest(manifest)
            manifests[candidate.scopeID] = manifest
            total -= candidate.bytes
        }
        logger.notice("Derived store reached its budget; oldest passages were dropped")
    }
}
