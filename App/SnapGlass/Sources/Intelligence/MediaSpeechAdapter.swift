import AVFoundation
import Foundation
import Speech

/// Whether speech recognition may run at all.
public enum MediaSpeechAvailability: Sendable, Hashable {
    /// The engine is authorized, on-device capable and ready.
    case available
    /// The path is blocked; the case says why, and nothing may be downloaded or
    /// sent to a server to work around it.
    case unavailable(MediaSpeechUnavailability)

    /// Whether the on-device path can run now.
    public var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }
}

/// Why the speech path is not usable.
///
/// These are reasons, not errors to fix by asking again: the user's decision is
/// respected and the app never raises a permission prompt from a background read.
public enum MediaSpeechUnavailability: String, Sendable, Hashable {
    /// The app's Info.plist has no speech-recognition usage description.
    case usageDescriptionMissing
    /// The user has not decided yet; the reader must not ask.
    case notDetermined
    /// The user denied speech recognition.
    case denied
    /// System policy prevents speech recognition for this app.
    case restricted
    /// No recognizer exists for the requested language.
    case recognizerUnavailable
    /// The recognizer has no on-device model, so only a server could run it.
    case onDeviceUnsupported
}

/// Failures of one transcription attempt.
public enum MediaSpeechError: Error, Equatable, Sendable {
    /// The speech path is not usable right now.
    case unavailable(MediaSpeechUnavailability)
    /// The media file holds no audio track with the leased identity.
    case trackUnavailable
    /// AVFoundation refused to read the leased audio.
    case readerFailed
    /// The recognizer reported a failure.
    case recognitionFailed
    /// The recognizer did not finish inside the per-chunk budget.
    case timedOut
}

/// On-device speech recognition over leased recording audio.
///
/// Three properties are non-negotiable here:
///
/// - **No network.** Every request sets `requiresOnDeviceRecognition`, and a
///   recognizer without an on-device model is treated as unavailable. There is no
///   fallback that would silently upload a recording.
/// - **No permission prompts.** The adapter only reads
///   `SFSpeechRecognizer.authorizationStatus()`. A missing usage description or an
///   undecided status returns an unavailable reason, so authorization is always a
///   separate, explicit user action.
/// - **No plaintext cache.** Audio is decoded straight from the leased file into
///   buffers and fed to the recognizer; nothing is ever written to disk.
public struct MediaSpeechAdapter: Sendable {
    /// One span of audio to recognize, in file time.
    public struct Chunk: Sendable, Hashable {
        /// File position where the chunk starts.
        public let startSeconds: Double
        /// Chunk length in seconds.
        public let durationSeconds: Double

        /// Creates a chunk.
        ///
        /// - Parameters:
        ///   - startSeconds: File position where the chunk starts.
        ///   - durationSeconds: Chunk length in seconds.
        public init(startSeconds: Double, durationSeconds: Double) {
            self.startSeconds = startSeconds
            self.durationSeconds = durationSeconds
        }
    }

    /// One recognized utterance, placed on the file timeline.
    public struct Utterance: Sendable, Hashable {
        /// File position of the utterance start.
        public let fileSeconds: Double
        /// Utterance length in seconds; at least one sample.
        public let durationSeconds: Double
        /// Recognized words.
        public let text: String

        /// Creates an utterance.
        ///
        /// - Parameters:
        ///   - fileSeconds: File position of the utterance start.
        ///   - durationSeconds: Utterance length in seconds.
        ///   - text: Recognized words.
        public init(fileSeconds: Double, durationSeconds: Double, text: String) {
            self.fileSeconds = fileSeconds
            self.durationSeconds = durationSeconds
            self.text = text
        }
    }

    /// Longest single recognition attempt.
    ///
    /// A thirty-second chunk normally finishes far below this. The limit exists so
    /// one silent or wedged chunk cannot hold the reader for minutes.
    static let chunkTimeoutSeconds: Double = 45

    /// Creates the adapter.
    public init() {}

    /// Reports whether the on-device path can run, without asking for permission.
    ///
    /// - Parameter localeIdentifier: Recognition locale, or `nil` for the user's
    ///   current locale.
    /// - Returns: `.available` or the first blocking reason.
    public func availability(localeIdentifier: String? = nil) -> MediaSpeechAvailability {
        guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else {
            return .unavailable(.usageDescriptionMissing)
        }
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: break
        case .notDetermined: return .unavailable(.notDetermined)
        case .denied: return .unavailable(.denied)
        case .restricted: return .unavailable(.restricted)
        @unknown default: return .unavailable(.restricted)
        }
        guard let recognizer = SFSpeechRecognizer(locale: Self.locale(localeIdentifier)),
            recognizer.isAvailable,
            recognizer.supportsOnDeviceRecognition
        else {
            return .unavailable(.onDeviceUnsupported)
        }
        return .available
    }

    /// Transcribes the requested file-time chunks with on-device recognition.
    ///
    /// - Parameters:
    ///   - url: Leased media file. Never stored or copied.
    ///   - trackID: Container track identifier the lease verified.
    ///   - chunks: File-time spans to recognize, in ascending order.
    ///   - localeIdentifier: Recognition locale, or `nil` for the user's current locale.
    /// - Returns: Utterances in file time.
    /// - Throws: ``MediaSpeechError`` and `CancellationError`; cancellation stops
    ///   feeding audio and cancels the running recognition task.
    public func transcribe(
        url: URL,
        trackID: Int32,
        chunks: [Chunk],
        localeIdentifier: String? = nil
    ) async throws -> [Utterance] {
        let speechState = availability(localeIdentifier: localeIdentifier)
        guard speechState.isAvailable else {
            if case .unavailable(let reason) = speechState {
                throw MediaSpeechError.unavailable(reason)
            }
            throw MediaSpeechError.unavailable(.recognizerUnavailable)
        }
        guard let recognizer = SFSpeechRecognizer(locale: Self.locale(localeIdentifier)) else {
            throw MediaSpeechError.unavailable(.recognizerUnavailable)
        }
        let asset = AVURLAsset(url: url)
        let audioTracks: [AVAssetTrack]
        do {
            audioTracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            throw MediaSpeechError.readerFailed
        }
        guard
            let track = audioTracks.first(where: { $0.trackID == trackID })
                ?? (audioTracks.count == 1 ? audioTracks[0] : nil)
        else { throw MediaSpeechError.trackUnavailable }

        var utterances: [Utterance] = []
        for chunk in chunks {
            try Task.checkCancellation()
            guard chunk.startSeconds.isFinite, chunk.startSeconds >= 0,
                chunk.durationSeconds.isFinite, chunk.durationSeconds > 0
            else { continue }
            let chunkUtterances = try await recognize(
                asset: asset,
                track: track,
                chunk: chunk,
                recognizer: recognizer
            )
            utterances.append(contentsOf: chunkUtterances)
        }
        return Self.deduplicated(utterances)
    }

    // MARK: One chunk

    private func recognize(
        asset: AVAsset,
        track: AVAssetTrack,
        chunk: Chunk,
        recognizer: SFSpeechRecognizer
    ) async throws -> [Utterance] {
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch { throw MediaSpeechError.readerFailed }
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: chunk.startSeconds, preferredTimescale: 48_000),
            duration: CMTime(seconds: chunk.durationSeconds, preferredTimescale: 48_000)
        )
        let output = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 16_000.0,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ]
        )
        guard reader.canAdd(output) else { throw MediaSpeechError.readerFailed }
        reader.add(output)
        guard reader.startReading() else { throw MediaSpeechError.readerFailed }

        let format = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        )
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.taskHint = .dictation
        let events = Self.startRecognition(recognizer: recognizer, request: request)

        do {
            while let sampleBuffer = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                guard let format, let buffer = Self.pcmBuffer(from: sampleBuffer, format: format) else {
                    continue
                }
                request.append(buffer)
            }
            request.endAudio()
            guard let first = try await Self.firstEvent(events, timeoutSeconds: Self.chunkTimeoutSeconds)
            else {
                events.task.cancel()
                throw MediaSpeechError.timedOut
            }
            events.task.cancel()
            switch first {
            case .utterances(let spans):
                return spans.map { span in
                    Utterance(
                        fileSeconds: chunk.startSeconds + span.fileSeconds,
                        durationSeconds: span.durationSeconds,
                        text: span.text
                    )
                }
            case .failure(let error):
                throw error
            }
        } catch {
            events.task.cancel()
            request.endAudio()
            throw error
        }
    }

    // MARK: Recognition plumbing

    private enum RecognitionEvent: Sendable {
        case utterances([Utterance])
        case failure(MediaSpeechError)
    }

    private struct RecognitionSession {
        let events: AsyncStream<RecognitionEvent>
        let task: SFSpeechRecognitionTask
    }

    private static func startRecognition(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest
    ) -> RecognitionSession {
        let (events, continuation) = AsyncStream<RecognitionEvent>.makeStream(
            bufferingPolicy: .bufferingNewest(4)
        )
        let task = recognizer.recognitionTask(with: request) { result, error in
            if error != nil {
                continuation.yield(.failure(.recognitionFailed))
                continuation.finish()
                return
            }
            guard let result, result.isFinal else { return }
            let utterances = result.bestTranscription.segments.compactMap { segment -> Utterance? in
                let text = segment.substring
                guard !text.isEmpty else { return nil }
                return Utterance(
                    fileSeconds: segment.timestamp,
                    durationSeconds: max(segment.duration, 0.001),
                    text: text
                )
            }
            continuation.yield(.utterances(utterances))
            continuation.finish()
        }
        return RecognitionSession(events: events, task: task)
    }

    private static func firstEvent(
        _ session: RecognitionSession,
        timeoutSeconds: Double
    ) async throws -> RecognitionEvent? {
        let nanoseconds = UInt64(max(1, timeoutSeconds) * 1_000_000_000)
        let events = session.events
        return try await withThrowingTaskGroup(of: RecognitionEvent?.self) { group in
            group.addTask {
                for await event in events { return event }
                return nil
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: nanoseconds)
                return nil
            }
            let first = try await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func pcmBuffer(
        from sampleBuffer: CMSampleBuffer,
        format: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        var audioBufferList = AudioBufferList()
        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &audioBufferList,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return nil }
        let source = UnsafeMutableAudioBufferListPointer(&audioBufferList)
        guard let first = source.first, let data = first.mData, first.mDataByteSize > 0 else { return nil }
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sampleBuffer))
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            return nil
        }
        buffer.frameLength = frames
        // The reader output is interleaved 16-bit mono, so the first channel
        // pointer is the whole payload.
        guard let target = buffer.int16ChannelData?[0] else { return nil }
        let capacity = Int(frames) * MemoryLayout<Int16>.size
        let byteCount = min(Int(first.mDataByteSize), capacity)
        guard byteCount > 0 else { return nil }
        Darwin.memcpy(target, data, byteCount)
        return buffer
    }

    private static func locale(_ identifier: String?) -> Locale {
        if let identifier, !identifier.isEmpty { return Locale(identifier: identifier) }
        return Locale.current
    }

    private static func deduplicated(_ utterances: [Utterance]) -> [Utterance] {
        var seen: Set<String> = []
        var result: [Utterance] = []
        for utterance in utterances.sorted(by: { $0.fileSeconds < $1.fileSeconds }) {
            let normalized = MediaTextNormalizer.normalize(utterance.text)
            guard !normalized.isEmpty else { continue }
            let key = "\(Int((utterance.fileSeconds * 10).rounded()))|\(normalized)"
            guard seen.insert(key).inserted else { continue }
            result.append(
                Utterance(
                    fileSeconds: utterance.fileSeconds,
                    durationSeconds: utterance.durationSeconds,
                    text: normalized
                )
            )
        }
        return result
    }
}

/// Shared, deliberately small text normalization for passage comparison.
///
/// Evidence text is kept as words, not as a normalized copy that replaces the
/// source: normalization only exists so the same utterance recognized twice is not
/// stored twice.
enum MediaTextNormalizer {
    /// Composes, trims and collapses whitespace without dropping accents or case.
    ///
    /// - Parameter text: Recognized text.
    /// - Returns: Text with canonical composition and single spaces.
    static func normalize(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Identity used to drop duplicate passages of the same segment and role.
    ///
    /// - Parameters:
    ///   - segmentID: Segment the passage belongs to.
    ///   - role: Passage role.
    ///   - text: Passage text.
    /// - Returns: A stable key.
    static func deduplicationKey(segmentID: UUID, role: String, text: String) -> String {
        "\(segmentID.uuidString)|\(role)|\(normalize(text))"
    }
}
