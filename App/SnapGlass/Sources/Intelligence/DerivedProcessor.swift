import Foundation
import HistoryCore
import LibraryCore

/// Builds one derived record for one library item, off the main actor.
///
/// The processor never opens media itself: it asks the evidence reader for the
/// passages the current consent allows, and the reader owns leases, track roles
/// and the 48 kHz timeline. Nothing here guesses a role from a file name, and a
/// recording that is not fully published is refused before any decode starts.
actor DerivedProcessor {
    /// What asked for the work.
    enum Mode: Sendable, Equatable {
        /// A finished product arrived after the user allowed processing.
        case newProduct
        /// The user chose a range and asked for a rebuild.
        case rebuild
    }

    /// Shard, consent and revisions captured together when the item was queued.
    struct Context: Sendable {
        let scopeID: String
        let consent: DerivedConsentSnapshot
        let titleVersion: Int
        let sourceRevision: Int
    }

    private let gate: DerivedWorkGate

    /// Creates a processor.
    ///
    /// - Parameter gate: Gate every unit of work has to pass.
    init(gate: DerivedWorkGate = .shared) {
        self.gate = gate
    }

    /// Processes one item.
    ///
    /// - Parameters:
    ///   - item: Library row to process.
    ///   - mode: What asked for the work; a rebuild may read more of the file.
    ///   - context: The original scope, permissions and versions for this job.
    /// - Returns: A record to commit, or `nil` when nothing worth storing came back.
    /// - Throws: ``CancellationError`` when the job was cancelled, the evidence
    ///   reader's errors when a segment cannot be verified, and gate failures.
    func process(
        item: LibraryCore.LibraryItem,
        mode: Mode,
        context: Context
    ) async throws -> DerivedRecord? {
        switch item {
        case .screenshot(let entry):
            return screenshotRecord(entry: entry, itemID: item.id, context: context)
        case .recording(let group):
            return try await recordingRecord(group: group, itemID: item.id, mode: mode, context: context)
        }
    }

    // MARK: Recordings

    private func recordingRecord(
        group: LibraryRecordingGroup,
        itemID: String,
        mode: Mode,
        context: Context
    ) async throws -> DerivedRecord? {
        let consent = context.consent
        guard group.state == .complete, !group.segments.isEmpty else { return nil }
        guard consent.allowsTitle || consent.allowsPassageText else { return nil }

        let allowsSpeech = consent.allowsSpeech
        let allowsFrames = consent.allowsTitle || consent.allowsPassageText
        let isFullRead = mode == .rebuild
        let report: MediaEvidenceReport = try await gate.perform {
            try await MediaEvidenceReader.shared.readReport(
                group: group,
                speech: allowsSpeech,
                frames: allowsFrames,
                full: isFullRead
            )
        }
        try Task.checkCancellation()
        let passages = report.passages

        var units: [DerivedTitleUnit] = []
        var stored: [DerivedStoredPassage] = []
        var textBytes = 0
        let textLimit = DerivedPolicy.maximumItemBytes / 2

        for passage in passages {
            let text = passage.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            units.append(
                DerivedTitleUnit(
                    text: text,
                    segmentID: passage.segmentID,
                    role: passage.role,
                    seconds: passage.seconds
                )
            )
            guard consent.allowsPassageText, stored.count < DerivedPolicy.maximumPassagesPerItem else {
                continue
            }
            let cost = text.utf8.count
            guard textBytes + cost <= textLimit else { continue }
            textBytes += cost
            stored.append(
                DerivedStoredPassage(
                    segmentID: passage.segmentID,
                    role: passage.role,
                    seconds: passage.seconds,
                    text: text,
                    rect: nil
                )
            )
        }

        try Task.checkCancellation()

        let title = makeTitle(from: units, consent: consent, titleVersion: context.titleVersion)
        guard title != nil || !stored.isEmpty else { return nil }

        // Coverage describes what this read actually reached, so a query can say
        // "no match in what was processed" instead of "it never happened".
        let partial = report.truncated || !report.skippedSegments.isEmpty
        var reason = report.skippedSegments.first?.reason
        if !report.speech.isAvailable { reason = "speech-unavailable" }
        let coverage = DerivedCoverage(
            state: partial ? .partial : .complete,
            processedUnits: report.coveredSegmentIDs.count,
            totalUnits: group.segments.count,
            reason: reason
        )
        return DerivedRecord(
            itemID: itemID,
            scopeID: context.scopeID,
            sourceRevision: context.sourceRevision,
            consentEpoch: consent.epoch,
            policyVersion: consent.policyVersion,
            updatedAt: Date(),
            title: title,
            passages: stored,
            coverage: coverage
        )
    }

    // MARK: Screenshots

    private func screenshotRecord(
        entry: HistoryEntry,
        itemID: String,
        context: Context
    ) -> DerivedRecord? {
        // Screenshot text stays in the history window: the index matches it in
        // memory, so nothing is duplicated into this store. Only a title is kept,
        // and only while naming is allowed.
        let consent = context.consent
        guard consent.allowsTitle else { return nil }
        let text = entry.textContent
        guard !text.isEmpty else { return nil }

        let units =
            text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map {
                DerivedTitleUnit(text: $0, segmentID: entry.id, role: "text", seconds: 0)
            }
        guard let title = makeTitle(from: units, consent: consent, titleVersion: context.titleVersion) else {
            return nil
        }
        return DerivedRecord(
            itemID: itemID,
            scopeID: context.scopeID,
            sourceRevision: context.sourceRevision,
            consentEpoch: consent.epoch,
            policyVersion: consent.policyVersion,
            updatedAt: Date(),
            title: title,
            passages: [],
            coverage: DerivedCoverage(state: .partial, processedUnits: units.count, totalUnits: units.count)
        )
    }

    // MARK: Titles

    private func makeTitle(
        from units: [DerivedTitleUnit],
        consent: DerivedConsentSnapshot,
        titleVersion: Int
    ) -> DerivedStoredTitle? {
        guard consent.allowsTitle, !units.isEmpty else { return nil }
        guard let candidate = DerivedTitlePolicy.candidate(from: units), candidate.isConfident else {
            return nil
        }
        return DerivedStoredTitle(
            kind: .auto,
            text: candidate.title,
            version: titleVersion + 1,
            generatedAt: Date(),
            consentEpoch: consent.epoch,
            policyVersion: consent.policyVersion,
            locators: candidate.locators
        )
    }
}
