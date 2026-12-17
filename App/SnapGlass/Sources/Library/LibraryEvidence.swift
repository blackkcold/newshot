import AVFoundation
import AVKit
import AppKit
import Combine
import LibraryCore
import SwiftUI

// MARK: - Highlight

/// A normalized rectangle drawn over a screenshot inside the inspector.
///
/// The rectangle is in the index's coordinates: origin at the top-left of the
/// image, both sides in `0...1`. It is never turned into a file and never handed
/// to Quick Look, so opening a match does not write a marked-up image.
struct LibraryScreenshotHighlight: Equatable {
    var hitID: String
    var itemID: String
    var rect: CGRect?
    var excerpt: String
}

// MARK: - Jump

/// Opens one search hit at its original place.
///
/// The jump only ever positions: a screenshot draws a highlight in memory, a
/// recording loads the matched segment and seeks to the passage. Playback starts
/// when the user asked for it, and the file lease is held until playback ends or
/// the user stops — never kept as a long-lived URL.
@MainActor
final class LibraryEvidenceJump: ObservableObject {
    enum Phase: Equatable {
        case idle
        case locating
        /// Positioned and loaded, not playing.
        case positioned
        case playing
        case failed(String)
        /// The hit cannot be honoured here (no position, offline, outdated).
        case unsupported(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var highlight: LibraryScreenshotHighlight?
    @Published private(set) var itemID: String?
    @Published private(set) var player: AVPlayer?
    @Published private(set) var isAudio = false
    @Published private(set) var isPlaying = false
    /// Where playback actually landed, not where it was asked to land.
    @Published private(set) var locationText: String?
    @Published private(set) var excerpt: String?

    /// Invalidates any in-flight presentation. Every open and stop bumps it, so
    /// a second search that finishes out of order cannot repaint the panel.
    private var generation: UInt64 = 0
    private var waitForStop: CheckedContinuation<Void, Never>?
    private var endObserver: NSObjectProtocol?

    // MARK: - Open

    /// Positions `hit` and, when `autoplay` is true, starts playing it.
    ///
    /// For a recording this call does not return until playback ends or the
    /// user stops, because the media lease has to outlive the player. Callers
    /// therefore run it from a task, not from a view update.
    func open(hit: DerivedHit, autoplay: Bool) async {
        cancelCurrent()
        generation &+= 1
        let local = generation
        itemID = hit.item.id
        excerpt = hit.excerpt

        if hit.item.mediaKind == .screenshot {
            highlight = LibraryScreenshotHighlight(
                hitID: hit.id,
                itemID: hit.item.id,
                rect: hit.rect,
                excerpt: hit.excerpt
            )
            locationText =
                hit.rect == nil
                ? AppLocalization.string("No line position was stored for this match.")
                : nil
            phase = .positioned
            return
        }

        guard let passage = hit.passage, let group = hit.item.recordingGroup else {
            phase = .unsupported(
                AppLocalization.string("This match has no playable position.")
            )
            return
        }
        guard group.state == .complete else {
            phase = .unsupported(
                AppLocalization.string("This recording is offline or incomplete.")
            )
            return
        }

        phase = .locating
        locationText = libraryPassageLocation(passage, in: group)
        isAudio = hit.item.mediaKind == .audio

        do {
            try await MediaEvidenceReader.shared.withPlayback(
                group: group, passage: passage
            ) { [weak self] url, seconds in
                await self?.present(
                    url: url,
                    seconds: seconds,
                    autoplay: autoplay,
                    generation: local
                )
            }
            guard local == generation else { return }
            // The lease is released here: playback ended or the user stopped.
            player = nil
            isPlaying = false
            if phase == .playing { phase = .positioned }
        } catch {
            guard local == generation else { return }
            player = nil
            isPlaying = false
            phase = .failed(
                AppLocalization.string(
                    "Could not open this position: %@",
                    error.localizedDescription
                )
            )
        }
    }

    /// Loads the matched segment, seeks, and holds the lease until stopped.
    private func present(
        url: URL,
        seconds: Double,
        autoplay: Bool,
        generation local: UInt64
    ) async {
        guard local == generation else { return }
        let player = AVPlayer(url: url)
        self.player = player

        // 100 ms either way: the acceptance target for a jump, not a promise of
        // frame-exact seeking.
        let tolerance = CMTime(value: 1, timescale: 10)
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        _ = await player.seek(
            to: target,
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        )
        guard local == generation else { return }

        // Report the position the player actually reached.
        let actual = player.currentTime().seconds
        if actual.isFinite, actual >= 0 {
            locationText = libraryTimecode(actual)
        }

        if autoplay {
            player.play()
            isPlaying = true
            phase = .playing
        } else {
            phase = .positioned
        }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            guard local == generation else {
                continuation.resume()
                return
            }
            waitForStop = continuation
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: player.currentItem,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.finishPlayback()
                }
            }
            if local != generation { finishPlayback() }
        }
    }

    // MARK: - Playback controls

    func togglePlayback() {
        guard let player else { return }
        if player.rate > 0 {
            player.pause()
            isPlaying = false
            if phase == .playing { phase = .positioned }
        } else {
            player.play()
            isPlaying = true
            phase = .playing
        }
    }

    /// Ends the jump: stops playback, clears the highlight and releases the
    /// lease by letting `present` return.
    func stop() {
        generation &+= 1
        cancelCurrent()
    }

    private func cancelCurrent() {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        finishPlayback()
        player?.pause()
        player = nil
        isPlaying = false
        isAudio = false
        phase = .idle
        highlight = nil
        itemID = nil
        excerpt = nil
        locationText = nil
    }

    private func finishPlayback() {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        guard let wait = waitForStop else { return }
        waitForStop = nil
        wait.resume()
    }
}

// MARK: - Highlight overlay

/// Draws the stored rectangle over the screenshot the inspector already has in
/// memory, positioned on the letterboxed image rather than on the tile.
struct LibraryEvidenceHighlightOverlay: View {
    let rect: CGRect?
    let imageSize: CGSize
    let containerSize: CGSize
    var reduceMotion: Bool = false

    var body: some View {
        if let frame {
            RoundedRectangle(cornerRadius: DS.Corner.c4, style: .continuous)
                .fill(DS.Semantic.orbitAccent.opacity(0.18))
                .overlay {
                    RoundedRectangle(cornerRadius: DS.Corner.c4, style: .continuous)
                        .strokeBorder(DS.Semantic.orbitAccent, lineWidth: 1.5)
                }
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var frame: CGRect? {
        guard let rect,
            imageSize.width > 0, imageSize.height > 0,
            containerSize.width > 0, containerSize.height > 0
        else { return nil }

        let scale = min(
            containerSize.width / imageSize.width,
            containerSize.height / imageSize.height
        )
        let drawn = CGSize(
            width: imageSize.width * scale,
            height: imageSize.height * scale
        )
        let origin = CGPoint(
            x: (containerSize.width - drawn.width) / 2,
            y: (containerSize.height - drawn.height) / 2
        )
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        let normalized = rect.intersection(unit)
        guard !normalized.isNull, normalized.width > 0.001, normalized.height > 0.001 else {
            return nil
        }
        return CGRect(
            x: origin.x + normalized.minX * drawn.width,
            y: origin.y + normalized.minY * drawn.height,
            width: normalized.width * drawn.width,
            height: normalized.height * drawn.height
        )
    }
}

// MARK: - Player

/// Playback surface for one evidence jump, including its honest status line.
struct LibraryEvidencePlayerView: View {
    @ObservedObject var evidence: LibraryEvidenceJump

    var body: some View {
        VStack(spacing: DS.Space.s8) {
            if evidence.isAudio {
                audioSurface
            } else if let player = evidence.player {
                VideoPlayer(player: player)
            } else {
                placeholder
            }

            if let locationText = evidence.locationText {
                HStack(spacing: DS.Space.s6) {
                    Text(locationText)
                        .font(DS.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    if evidence.phase == .positioned {
                        Text("· Not playing")
                            .font(DS.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Button(evidence.isPlaying ? "Pause" : "Play") {
                        evidence.togglePlayback()
                    }
                    .controlSize(.small)
                    .disabled(evidence.player == nil)
                }
            }

            if let excerpt = evidence.excerpt {
                Text("\u{201C}\(excerpt)\u{201D}")
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var audioSurface: some View {
        HStack(spacing: 3) {
            ForEach(0..<24, id: \.self) { index in
                Capsule()
                    .fill(Color.purple.opacity(evidence.isPlaying ? 0.85 : 0.45))
                    .frame(width: 3, height: CGFloat(10 + (index * 9) % 38))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 64)
        .animation(.easeInOut(duration: DS.Motion.fast), value: evidence.isPlaying)
    }

    private var placeholder: some View {
        VStack(spacing: DS.Space.s6) {
            Image(systemName: "waveform")
                .font(.system(size: 24, weight: .light))
            Text("Loading the matched position…")
                .font(DS.Typography.caption)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
