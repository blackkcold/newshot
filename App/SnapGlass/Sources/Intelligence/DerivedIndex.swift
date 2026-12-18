import Foundation

// MARK: - Search inputs

/// One item the library may search, reduced to what matching needs.
///
/// Screenshots arrive with the text the history window already holds, so the
/// derived store never duplicates a screenshot's recognised text on disk.
struct DerivedSearchEntry: Sendable {
    /// Library item identifier.
    let itemID: String
    /// Encrypted shard that holds the item's passages, or `nil` when there are none.
    let scopeID: String?
    /// Effective title, when one is currently shown.
    let title: String?
    /// Screenshot text held in memory by the history window.
    let plainText: String?
    /// Sortable date of the item.
    let date: Date
}

/// One ranked passage returned by the index.
struct DerivedMatch: Sendable {
    /// Library item the passage belongs to.
    let itemID: String
    /// Ranking signal; never presented as a probability.
    let score: Double
    /// Text cut around the match.
    let excerpt: String
    /// Recording passage, or `nil` for a title or screenshot match.
    let passage: DerivedStoredPassage?
}

// MARK: - Index

/// In-memory matcher over decrypted records.
///
/// Records are decrypted on demand for the items a query actually asks about and
/// dropped again on invalidation, so plaintext lives in memory only while the
/// library is answering a query. Nothing here touches the network, the file
/// system or the main actor.
actor DerivedIndex {
    private var records: [String: DerivedRecord] = [:]

    /// Remembers an already committed record.
    ///
    /// - Parameter record: Record to keep for the next query.
    func adopt(_ record: DerivedRecord) {
        records[record.itemID] = record
    }

    /// Forgets items that must no longer be read.
    ///
    /// - Parameter itemIDs: Identifiers to drop.
    func remove(_ itemIDs: Set<String>) {
        guard !itemIDs.isEmpty else { return }
        for itemID in itemIDs {
            records.removeValue(forKey: itemID)
        }
    }

    /// Forgets everything.
    func clear() {
        records.removeAll()
    }

    /// A record already decrypted in this session.
    ///
    /// - Parameter itemID: Library item identifier.
    /// - Returns: The record, or `nil`.
    func record(for itemID: String) -> DerivedRecord? {
        records[itemID]
    }

    /// Number of records currently held.
    var count: Int { records.count }

    /// Runs one query over `entries`.
    ///
    /// Entries are the caller's legal scope: the library section and filters have
    /// already been applied, and protected, offline and tombstoned rows were
    /// removed before this call. Every record is loaded under the current consent,
    /// so a record written under a different consent never contributes a hit.
    ///
    /// - Parameters:
    ///   - query: Planned query.
    ///   - entries: Items the caller allows.
    ///   - consent: Current consent snapshot.
    ///   - vault: Store used to decrypt records that are not cached yet.
    /// - Returns: Ranked matches, at most ``DerivedPolicy/maximumHits``.
    func search(
        query: DerivedQuery,
        entries: [DerivedSearchEntry],
        consent: DerivedConsentSnapshot,
        vault: DerivedVault
    ) async -> [DerivedMatch] {
        guard consent.allowsSearch, !query.isEmpty, !entries.isEmpty else { return [] }
        if consent.allowsPassageText {
            await loadMissing(entries: entries, consent: consent, vault: vault)
        }

        var matches: [DerivedMatch] = []
        for entry in entries {
            // A newer query cancels this one; the caller drops the late answer by
            // generation, so stopping early only saves work.
            if Task.isCancelled { return [] }
            matches.append(contentsOf: hits(for: entry, query: query, consent: consent))
        }
        var dates: [String: Date] = [:]
        for entry in entries {
            dates[entry.itemID] = entry.date
        }
        matches.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            let leftDate = dates[lhs.itemID] ?? .distantPast
            let rightDate = dates[rhs.itemID] ?? .distantPast
            if leftDate != rightDate { return leftDate > rightDate }
            if lhs.itemID != rhs.itemID { return lhs.itemID < rhs.itemID }
            return lhs.excerpt < rhs.excerpt
        }
        return Array(matches.prefix(DerivedPolicy.maximumHits))
    }

    // MARK: Loading

    private func loadMissing(
        entries: [DerivedSearchEntry],
        consent: DerivedConsentSnapshot,
        vault: DerivedVault
    ) async {
        var grouped: [String: [String]] = [:]
        for entry in entries {
            guard let scopeID = entry.scopeID, cachedRecord(for: entry, consent: consent) == nil else { continue }
            grouped[scopeID, default: []].append(entry.itemID)
        }
        for (scopeID, itemIDs) in grouped {
            let loaded = await vault.records(scopeID: scopeID, itemIDs: itemIDs, consent: consent)
            for record in loaded.values {
                records[record.itemID] = record
            }
        }
    }

    // MARK: Matching

    private func cachedRecord(for entry: DerivedSearchEntry, consent: DerivedConsentSnapshot) -> DerivedRecord? {
        guard consent.allowsPassageText, let scopeID = entry.scopeID,
            let record = records[entry.itemID], record.scopeID == scopeID, record.isValid(under: consent)
        else { return nil }
        return record
    }

    private func hits(
        for entry: DerivedSearchEntry, query: DerivedQuery, consent: DerivedConsentSnapshot
    ) -> [DerivedMatch] {
        var found: [DerivedMatch] = []
        var seenPassages: Set<String> = []
        var seenExcerpts: Set<String> = []

        func append(
            _ match: (score: Double, excerpt: String),
            passage: DerivedStoredPassage? = nil,
            factor: Double = 1
        ) {
            guard !match.excerpt.isEmpty, !seenExcerpts.contains(match.excerpt) else { return }
            seenExcerpts.insert(match.excerpt)
            found.append(
                DerivedMatch(
                    itemID: entry.itemID,
                    score: match.score * factor,
                    excerpt: match.excerpt,
                    passage: passage
                )
            )
        }

        if let text = entry.plainText, !text.isEmpty,
            let match = bestMatch(in: text, query: query)
        {
            append(match)
        }

        if let record = cachedRecord(for: entry, consent: consent) {
            for passage in record.passages {
                guard found.count < DerivedPolicy.hitsPerItem else { break }
                let key = "\(passage.segmentID.uuidString)#\(Int((passage.seconds * 10).rounded()))"
                guard !seenPassages.contains(key) else { continue }
                guard let match = bestMatch(in: passage.text, query: query) else { continue }
                seenPassages.insert(key)
                append(match, passage: passage)
            }
        }

        // A title is searchable because the user allowed a local index; it ranks
        // below a passage so the original words lead.
        if found.count < DerivedPolicy.hitsPerItem, let title = entry.title, !title.isEmpty,
            let match = bestMatch(in: title, query: query)
        {
            append(match, factor: 0.8)
        }

        return found
    }

    private func bestMatch(in text: String, query: DerivedQuery) -> (score: Double, excerpt: String)? {
        guard !text.isEmpty else { return nil }
        let haystack = DerivedText.normalize(text)
        guard let score = DerivedRanker.score(query, in: haystack),
            let anchor = DerivedRanker.anchor(query, in: haystack)
        else { return nil }
        let range = haystack.originalRange(for: anchor)
        let excerpt = DerivedExcerpt.make(
            from: text,
            around: range,
            radius: DerivedPolicy.excerptRadius
        )
        return (score, excerpt)
    }
}
