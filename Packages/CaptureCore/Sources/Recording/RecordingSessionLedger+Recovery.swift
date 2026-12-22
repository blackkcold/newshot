import Foundation

extension RecordingSessionLedger {
    // MARK: Recovery

    func recoveryDetails() -> [RecoverableSession] {
        guard let record = try? currentRecord() else { return [] }
        let indexes = Set(state.checkpoints.values.map(\.segmentIndex))
            .union(Set(state.screenCheckpoints.keys))
            .union(state.intents.values.map(\.segmentIndex))
            .union(state.closed.keys)
        return indexes.sorted().compactMap { index in
            let segment = record.segments.first(where: { $0.index == index })
            guard segment?.state != .published else { return nil }
            let audioRanges = state.checkpoints.values
                .filter { $0.segmentIndex == index }
                .map(\.range)
            let screenRanges = (state.screenCheckpoints[index] ?? [:]).values
                .map(\.videoRange)
            let starts = audioRanges.map(\.startSample) + screenRanges.map(\.startSample)
            let ends =
                audioRanges.compactMap { safeEnd($0.startSample, $0.sampleCount) }
                + screenRanges.compactMap { safeEnd($0.startSample, $0.sampleCount) }
            let start = starts.min() ?? 0
            let count = ends.max() ?? start
            let seconds = max(0, Double(count - start) / 48_000)
            return RecoverableSession(
                sessionID: sessionID,
                segmentIndex: index,
                estimatedSeconds: seconds,
                state: segment?.state ?? .failedRecoverable
            )
        }
    }

    private func safeEnd(_ start: Int64, _ count: Int64) -> Int64? {
        guard start >= 0, count > 0 else { return nil }
        let (end, overflow) = start.addingReportingOverflow(count)
        return overflow ? nil : end
    }

    /// Projects the journal facts recovery needs without writing anything.
    func recoverySnapshot() -> RecoveryLedgerSnapshot {
        let screenCheckpoints = state.screenCheckpoints.keys.sorted().flatMap { segmentIndex in
            (state.screenCheckpoints[segmentIndex] ?? [:]).keys.sorted().compactMap {
                state.screenCheckpoints[segmentIndex]?[$0]
            }
        }
        let audioCheckpoints = state.checkpoints.values.sorted { lhs, rhs in
            if lhs.segmentIndex != rhs.segmentIndex { return lhs.segmentIndex < rhs.segmentIndex }
            if lhs.range.startSample != rhs.range.startSample {
                return lhs.range.startSample < rhs.range.startSample
            }
            if lhs.committedAt != rhs.committedAt { return lhs.committedAt < rhs.committedAt }
            return lhs.checkpointID.uuidString < rhs.checkpointID.uuidString
        }
        return RecoveryLedgerSnapshot(
            record: try? currentRecord(),
            screenCheckpoints: screenCheckpoints,
            audioCheckpoints: audioCheckpoints,
            publishedSegments: state.published.values.sorted { $0.index < $1.index },
            adoptedSegments: state.adopted.values.sorted { $0.index < $1.index },
            publishIntents: state.intents.values.sorted { $0.segmentIndex < $1.segmentIndex }
        )
    }

    /// Picks the reserved index for a recovered unit, advancing only past real conflicts.
    ///
    /// Indices reserved for other checkpoint units are skipped so a retry cannot
    /// take a later unit's slot or reorder already adopted segments.
    func nextRecoverySegmentIndex(
        preferring preferred: Int,
        reserved: Set<Int>
    ) -> Int? {
        let occupied = Set(state.published.values.map(\.index))
            .union(state.intents.values.map(\.segmentIndex))
            .union(state.adopted.values.map(\.index))
        if preferred >= 0, !occupied.contains(preferred) {
            return preferred
        }
        var candidate = max(0, preferred)
        while occupied.contains(candidate)
            || (candidate != preferred && reserved.contains(candidate))
        {
            guard candidate < Int.max else { return nil }
            candidate += 1
        }
        return reserved.contains(candidate) && candidate != preferred ? nil : candidate
    }

    // MARK: Segment bookkeeping

    func recordClosedSegment(_ bundle: RecordingSegmentCheckpointBundle) async throws {
        try ensureWritable()
        let index = bundle.checkpoints.segmentIndex
        guard index >= 0, bundle.coverage.segmentIndex == index,
            bundle.coverage.segmentStartSample >= 0,
            bundle.coverage.segmentEndSample > bundle.coverage.segmentStartSample,
            bundle.checkpoints.checkpoints.allSatisfy({ $0.segmentIndex == index })
        else { throw RecordingSessionLedgerError.invalidCheckpoint }
        let segmentID = state.segmentIDs[index] ?? UUID()
        let closed = LedgerClosedSegment(segmentID: segmentID, coverage: bundle.coverage)
        if let existing = state.closed[index] {
            guard existing == closed else { throw RecordingSessionLedgerError.idempotencyConflict }
            return
        }
        try append(.closed(closed))
        try persistIndex()
    }

    func segmentID(for index: Int) -> UUID {
        state.segmentIDs[index] ?? state.closed[index]?.segmentID ?? UUID()
    }

    // MARK: Preview leases

    func addLease(_ lease: PreviewLease) {
        leases[lease.id] = lease
    }

    func removeLease(_ lease: PreviewLease) {
        leases[lease.id] = nil
    }

    func previewURLs(for target: PreviewTarget) throws -> (UUID, [URL]) {
        switch target {
        case .checkpoint(let checkpointID):
            return try checkpointPreviewURLs(checkpointID)
        case .segment(let segmentID):
            return try segmentPreviewURLs(segmentID)
        }
    }

    private func checkpointPreviewURLs(_ checkpointID: UUID) throws -> (UUID, [URL]) {
        guard let checkpoint = state.checkpoints[checkpointID],
            state.closed[checkpoint.segmentIndex] != nil
        else { throw RecordingPreviewError.notPreviewable }
        let urls = try checkpoint.files.values.map { item -> URL in
            let url = try RecordingLedgerFileSystem.resolve(item.relativePath, under: sessionRoot)
            guard RecordingLedgerFileSystem.isRegularFile(url),
                try RecordingLedgerFileSystem.sha256(of: url) == item.sha256
            else { throw RecordingPreviewError.materialUnavailable }
            return url
        }
        return (checkpoint.segmentID, urls)
    }

    private func segmentPreviewURLs(_ segmentID: UUID) throws -> (UUID, [URL]) {
        if let adopted = state.adopted[segmentID] {
            let urls = try Self.adoptedMaterialURLs(adopted, sessionRoot: sessionRoot)
            guard !urls.isEmpty else { throw RecordingPreviewError.notPreviewable }
            return (segmentID, urls)
        }
        guard let segment = state.published[segmentID],
            let intent = state.intents[segmentID]
        else { throw RecordingPreviewError.notPreviewable }
        let outputRoot = intent.reservedFinalURL.deletingLastPathComponent()
        let urls = try segment.files.values.map { relative -> URL in
            let url = try RecordingLedgerFileSystem.resolve(relative, under: outputRoot)
            guard RecordingLedgerFileSystem.isRegularFile(url) else {
                throw RecordingPreviewError.materialUnavailable
            }
            return url
        }
        guard !urls.isEmpty else { throw RecordingPreviewError.notPreviewable }
        return (segmentID, urls)
    }

    // MARK: Checkpoint collection

    func collectableCheckpointFiles(now date: Date) throws -> [URL] {
        let activeLeases = leases.values.filter { $0.expiresAt > date }
        leases = Dictionary(uniqueKeysWithValues: activeLeases.map { ($0.id, $0) })
        let leasedPaths = Set(activeLeases.flatMap { $0.mediaURLs.map(\.standardizedFileURL.path) })
        var removed: [URL] = []
        for checkpoint in state.checkpoints.values where state.published[checkpoint.segmentID] != nil {
            for item in checkpoint.files.values {
                let url: URL
                do {
                    url = try RecordingLedgerFileSystem.resolve(
                        item.relativePath,
                        under: sessionRoot,
                        allowingMissing: true
                    )
                } catch {
                    throw Self.mapPathError(error)
                }
                guard !leasedPaths.contains(url.standardizedFileURL.path),
                    RecordingLedgerFileSystem.isRegularFile(url),
                    (try? RecordingLedgerFileSystem.sha256(of: url)) == item.sha256
                else { continue }
                removed.append(contentsOf: try removeCollectedCheckpoint(url, checkpointID: checkpoint.checkpointID))
            }
        }
        return removed
    }

    /// Deletes one collected media file plus its checkpoint sidecar, returning what it removed.
    private func removeCollectedCheckpoint(_ url: URL, checkpointID: UUID) throws -> [URL] {
        do {
            try fileManager.value.removeItem(at: url)
            var removed = [url]
            let sidecar = url.deletingLastPathComponent()
                .appendingPathComponent("checkpoint-\(checkpointID.uuidString.lowercased()).json")
            if RecordingLedgerFileSystem.isRegularFile(sidecar) {
                try fileManager.value.removeItem(at: sidecar)
                removed.append(sidecar)
            }
            try RecordingLedgerFileSystem.syncDirectory(url.deletingLastPathComponent())
            return removed
        } catch { throw RecordingSessionLedgerError.ioFailure }
    }
}
