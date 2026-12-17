import CaptureCore
import Foundation
import LibraryCore

/// Group E: the three time bases a recorded passage can be named in.
///
/// Segment-local seconds, file seconds and session seconds are all asserted for
/// the same sample, so a regression that mixes two of them cannot pass by
/// coincidence.
enum FlowGroupE {
    private static let rate = MediaTimeline.sessionSampleRate

    static func run(tempRoot: URL) throws -> FlowGroupReport {
        let recorder = FlowRecorder(group: "e", title: "media timeline time bases")
        checkThreeBases(recorder)
        checkRoundTrip(recorder)
        checkRejections(recorder)
        try checkSampling(recorder, tempRoot: tempRoot)
        let roles = ["system", "mixed", "microphone"]
        recorder.equal(
            "分轨录音不重复领取混音", MediaPassageRole.preferredAudioRoles(journalRoles: roles, layout: .separateTracks),
            ["microphone", "system"])
        recorder.equal(
            "混音回跳只取混音轨", MediaPassageRole.preferredAudioRoles(journalRoles: roles, layout: .mixed), ["mixed"])
        recorder.equal("未知轨道不可回跳", MediaPassageRole.journalAudioRole(from: "audio.unknown"), nil)
        recorder.equal("语音内容规范化", MediaTextNormalizer.normalize(" 评审\n\tCafe\u{301}  "), "评审 Café")
        let still = try FlowTestImages.require(width: 32, height: 32)
        guard let first = MediaFrameSampler.signature(of: still),
            let duplicate = MediaFrameSampler.signature(
                of: try SafePayloadBuilder.payload(fromRegionImage: still, normalizedPath: nil))
        else { throw FlowCLIError.setup("frame signature") }
        recorder.equal("同一帧的独立副本可去重", MediaFrameSampler.hammingDistance(first, duplicate), 0)
        if Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") == nil {
            recorder.equal(
                "无用途说明在系统授权查询前拒绝语音", MediaSpeechAdapter().availability(), .unavailable(.usageDescriptionMissing))
        } else {
            throw FlowCLIError.setup("unexpected speech capability in CLI")
        }
        return recorder.report()
    }

    // MARK: - Segments

    private static func checkSampling(_ recorder: FlowRecorder, tempRoot: URL) throws {
        let media = tempRoot.appendingPathComponent("plan-only.mov")
        let segment = LibraryRecordingSegment(
            id: UUID(), index: 1, duration: 120, byteSize: 1, state: .published, mediaURLs: [media],
            videoURL: media, audioURL: media, audioRoles: ["mixed"], missingRangeCount: 0,
            isAdopted: false, sessionID: UUID(), root: tempRoot)
        var budget = MediaReadBudget(full: false, speech: true, frames: true)
        guard let plan = budget.plan(for: segment, layout: .mixed, usableSpeech: true, remainingSegments: 1)
        else { throw FlowCLIError.setup("media plan") }
        recorder.equal("长片命名采样开头、中段和结尾", plan.chunks.map(\.startSeconds), [0, 50, 100])
        recorder.equal("命名抽帧上限", plan.frameTimes.count, 12)
        budget.consume(plan)
        recorder.check(
            "预算用完不再给下一段分配采样",
            budget.plan(for: segment, layout: .mixed, usableSpeech: true, remainingSegments: 1) == nil)
        let denied = MediaReadBudget(full: true, speech: true, frames: false)
        recorder.check(
            "语音未授权不读音轨",
            denied.plan(for: segment, layout: .mixed, usableSpeech: false, remainingSegments: 1) == nil)
        for duration in [1.5, 15.0, 30.0, 59.0, 60.0] {
            let chunks = MediaEvidenceReader.speechChunks(
                duration: duration, full: false, chunkLimit: 3, secondLimit: 60)
            let ordered = zip(chunks, chunks.dropFirst()).allSatisfy {
                $0.startSeconds + $0.durationSeconds <= $1.startSeconds + 1e-9
            }
            recorder.check("短片 \(duration) 秒的命名语音片段不重叠", !chunks.isEmpty && ordered)
            recorder.close("短片 \(duration) 秒的采样不重复计时", chunks.reduce(0) { $0 + $1.durationSeconds }, duration)
        }
        let full = MediaEvidenceReader.speechChunks(duration: 100, full: true, chunkLimit: 2, secondLimit: 60)
        recorder.equal("检索模式保留一秒搭接", full.map(\.startSeconds), [0, 29])
    }

    /// Segment 0 covers session `0…70 s`; segment 1 covers `70…100 s`.
    private static func segment(index: Int, startSeconds: Int64, seconds: Int64) -> MediaTimeline.Segment {
        MediaTimeline.Segment(
            index: index,
            startSample: startSeconds * rate,
            sampleCount: seconds * rate,
            missingRanges: []
        )
    }

    private static func checkThreeBases(_ recorder: FlowRecorder) {
        let second = segment(index: 1, startSeconds: 70, seconds: 30)
        let wordAt84 = RecordingSampleRange(startSample: 84 * rate + (rate / 5), sampleCount: rate / 2)

        do {
            let mapping = try MediaTimeline.map(
                sampleRange: wordAt84,
                segment: second,
                origin: 0
            )
            recorder.close("第二段段内时间是 14.2 秒", mapping.inSegmentSeconds, 14.2)
            recorder.close("第二段文件时间是 14.2 秒", mapping.fileSeconds, 14.2)
            recorder.close("第二段会话时间是 84.2 秒", mapping.sessionSeconds, 84.2)
            recorder.check(
                "文件时间不等于会话时间",
                abs(mapping.fileSeconds - mapping.sessionSeconds) > 1,
                "file=\(mapping.fileSeconds) session=\(mapping.sessionSeconds)"
            )
        } catch {
            recorder.check("第二段映射成功", false, "\(error)")
        }

        do {
            let shifted = try MediaTimeline.map(
                sampleRange: wordAt84,
                segment: second,
                origin: 100
            )
            recorder.close("换媒体原点后段内时间不变", shifted.inSegmentSeconds, 14.2)
            recorder.close("换媒体原点后文件时间随原点平移", shifted.fileSeconds, 114.2)
            recorder.close("换媒体原点后会话时间不变", shifted.sessionSeconds, 84.2)
        } catch {
            recorder.check("带媒体原点的映射成功", false, "\(error)")
        }

        let boundary = RecordingSampleRange(startSample: 70 * rate, sampleCount: rate)
        do {
            let edge = try MediaTimeline.map(sampleRange: boundary, segment: second, origin: 0)
            recorder.close("第二段首个样本的段内时间为 0", edge.inSegmentSeconds, 0)
            recorder.close("第二段首个样本的会话时间仍为 70", edge.sessionSeconds, 70)
        } catch {
            recorder.check("段边界映射成功", false, "\(error)")
        }
    }

    // MARK: - Round trip

    private static func checkRoundTrip(_ recorder: FlowRecorder) {
        let second = segment(index: 1, startSeconds: 70, seconds: 30)
        do {
            let range = try MediaTimeline.sampleRange(
                fileSeconds: 14.2,
                durationSeconds: 0.5,
                segment: second,
                origin: 0
            )
            recorder.equal("文件 14.2 秒折算为会话样本起点", range.startSample, 84 * rate + (rate / 5))
            recorder.equal("0.5 秒折算为 24000 个样本", range.sampleCount, 24_000)

            let back = try MediaTimeline.map(sampleRange: range, segment: second, origin: 0)
            recorder.close("往返后段内时间回到 14.2", back.inSegmentSeconds, 14.2)
            recorder.close("往返后会话时间回到 84.2", back.sessionSeconds, 84.2)
        } catch {
            recorder.check("文件时间折算会话样本成功", false, "\(error)")
        }

        recorder.close(
            "文件位置换算段内时间",
            MediaTimeline.inSegmentSeconds(fileSeconds: 14.2, origin: 0) ?? -1,
            14.2
        )
        recorder.check(
            "早于媒体原点的文件位置返回 nil",
            MediaTimeline.inSegmentSeconds(fileSeconds: 5, origin: 70) == nil
        )
    }

    // MARK: - Rejections

    private static func checkRejections(_ recorder: FlowRecorder) {
        let second = segment(index: 1, startSeconds: 70, seconds: 30)
        let wordAt84 = RecordingSampleRange(startSample: 84 * rate + (rate / 5), sampleCount: rate / 2)

        recorder.failure(
            "空样本区间被拒绝",
            MediaTimeline.MappingError.emptyRange
        ) {
            _ = try MediaTimeline.map(
                sampleRange: RecordingSampleRange(startSample: 84 * rate, sampleCount: 0),
                segment: second,
                origin: 0
            )
        }

        recorder.failure(
            "越过段落末端的区间被拒绝而不是截断",
            MediaTimeline.MappingError.outOfBounds
        ) {
            _ = try MediaTimeline.map(
                sampleRange: RecordingSampleRange(startSample: 100 * rate, sampleCount: rate),
                segment: second,
                origin: 0
            )
        }

        recorder.failure(
            "落在第一段的区间不能算进第二段",
            MediaTimeline.MappingError.outOfBounds
        ) {
            _ = try MediaTimeline.map(
                sampleRange: RecordingSampleRange(startSample: 10 * rate, sampleCount: rate),
                segment: second,
                origin: 0
            )
        }

        recorder.failure(
            "负数媒体原点被拒绝",
            MediaTimeline.MappingError.invalidOrigin
        ) {
            _ = try MediaTimeline.map(sampleRange: wordAt84, segment: second, origin: -1)
        }

        let holed = MediaTimeline.Segment(
            index: 1,
            startSample: 70 * rate,
            sampleCount: 30 * rate,
            missingRanges: [
                RecordingSampleRange(startSample: 83 * rate, sampleCount: 3 * rate)
            ]
        )
        recorder.failure(
            "落在录音空洞里的区间被拒绝",
            MediaTimeline.MappingError.overlapsMissingAudio
        ) {
            _ = try MediaTimeline.map(sampleRange: wordAt84, segment: holed, origin: 0)
        }

        do {
            let range = try MediaTimeline.sampleRange(
                fileSeconds: 14.2,
                durationSeconds: 0.5,
                segment: holed,
                origin: 0
            )
            recorder.failure(
                "空洞里的词即使折算成功也必须在映射时被拒绝",
                MediaTimeline.MappingError.overlapsMissingAudio
            ) {
                _ = try MediaTimeline.map(sampleRange: range, segment: holed, origin: 0)
            }
        } catch {
            recorder.check("空洞段的文件时间折算仍然成功", false, "\(error)")
        }

        checkInvalidFileTime(recorder, segment: second)
    }

    private static func checkInvalidFileTime(_ recorder: FlowRecorder, segment second: MediaTimeline.Segment) {
        recorder.failure(
            "早于原点的文件时间折算被拒绝",
            MediaTimeline.MappingError.invalidFileTime
        ) {
            _ = try MediaTimeline.sampleRange(
                fileSeconds: 5,
                durationSeconds: 0.5,
                segment: second,
                origin: 70
            )
        }

        recorder.failure(
            "零时长的词被拒绝",
            MediaTimeline.MappingError.emptyRange
        ) {
            _ = try MediaTimeline.sampleRange(
                fileSeconds: 14.2,
                durationSeconds: 0,
                segment: second,
                origin: 0
            )
        }
    }
}
