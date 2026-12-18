import CoreGraphics
import Foundation

extension FlowGroupA {
    @MainActor
    static func checkPicker(_ recorder: FlowRecorder) async throws {
        let image = try FlowTestImages.require(width: 100, height: 100)
        let subject = PartPickerModel(image: image, initialMode: .subject)
        recorder.check("未选主体时不交付带背景的原图", await subject.finish() == nil)
        recorder.equal("未选主体给出明确提示", subject.notice, .selectSubjectFirst)
        let mask = PartMaskBuffer(width: 4, height: 2, values: [0, 128, 0, 0, 0, 0, 0, 0])
        recorder.equal("蒙版左上原点及半透明阈值", mask.normalizedBounds, CGRect(x: 0.25, y: 0, width: 0.25, height: 0.5))
        recorder.equal("点在蒙版外不选主体", mask.coverage(at: CGPoint(x: 1, y: 0)), 0)
        recorder.equal("缩小蒙版仍保留细小主体", mask.downsampled(maxDimension: 2).values, [128, 0])
        let picker = PartPickerModel(image: image, initialMode: .blocks)
        picker.addBlock(.zero)
        recorder.equal("拒绝零面积块", picker.notice, .blockTooSmall)
        for index in 0..<7 {
            picker.addBlock(CGRect(x: CGFloat(index) * 0.125, y: 0, width: 0.125, height: 1))
        }
        recorder.equal("第七块被拒绝", picker.notice, .blockLimit)
        picker.removeBlock(containing: CGPoint(x: 0.15, y: 0.5))
        recorder.equal("移除后按新顺序编号", picker.blocks.map(\.index), [1, 2, 3, 4, 5])
        picker.clearBlocks()
        picker.addBlock(CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        picker.addRedaction(CGRect(x: 0.5, y: 0, width: 0.5, height: 0.2))
        guard let result = await picker.finish() else { throw FlowCLIError.setup("picker output") }
        recorder.equal("局部交付只给选择范围", result.width, 50)
        recorder.equal("局部交付保留用户遮挡", try alpha(result, 30, 5), 0)
        picker.clearRedactions()
        recorder.equal("撤销遮挡恢复冻结图", try alpha(picker.baseImage, 80, 5), 255)
        try await checkRedactionFailure(recorder, image: image)
    }

    @MainActor
    private static func checkRedactionFailure(_ recorder: FlowRecorder, image: CGImage) async throws {
        let picker = PartPickerModel(image: image) { source, masks in
            guard masks.count == 1 else { return nil }
            return PartPreview.redacted(source, redactions: masks)
        }
        picker.addRedaction(CGRect(x: 0, y: 0, width: 0.5, height: 1))
        picker.addRedaction(CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        recorder.check("遮挡生成失败不交付原图", await picker.finish() == nil)
        recorder.equal("遮挡生成失败提示无法输出", picker.notice, .outputFailed)
        picker.setMode(.blocks)
        picker.addBlock(CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        recorder.check("切换模式也不交付未遮挡的裁片", await picker.finish() == nil)
        picker.setMode(.original)
        picker.removeRedaction(at: 1)
        guard let restored = await picker.finish() else { throw FlowCLIError.setup("mask retry") }
        recorder.equal("撤回失败的遮挡后仍保留前一次遮挡", try alpha(restored, 25, 50), 0)
        recorder.equal("撤回后右侧原始像素可用", try alpha(restored, 75, 50), 255)
    }

    static func checkParts(_ recorder: FlowRecorder) throws {
        checkPlacement(recorder)
        let source = try FlowTestImages.require(width: 32, height: 16)
        let left = CGRect(x: 0, y: 0, width: 0.25, height: 1)
        let right = CGRect(x: 0.75, y: 0, width: 0.25, height: 1)
        let blocks = [PartBlock(rect: right, index: 2), PartBlock(rect: left, index: 1)]
        let top = CGRect(x: 0, y: 0, width: 1, height: 0.25)
        guard let covered = PartPreview.redacted(source, redactions: [top]),
            let preserved = PartPreview.compose(blocks: blocks, from: source, layout: .preserve),
            let compact = PartPreview.compose(blocks: blocks, from: source, layout: .compact),
            let crop = PartPreview.crop(source, rect: left)
        else { throw FlowCLIError.setup("part composition") }
        recorder.equal("单块裁切宽度", crop.width, 8)
        guard let payload = LiftImageCodec.imagePayload(crop, kind: .region),
            let bytes = payload.pngData
        else { throw FlowCLIError.setup("region transfer") }
        recorder.equal("交付仅绑定局部 PNG", payload.digest, LiftImageCodec.digest(of: bytes))
        recorder.check("图片交付不附文字", payload.text == nil && payload.image?.width == 8)
        recorder.equal("遮挡顶端后原图保持不变", try alpha(source, 12, 1), 255)
        recorder.equal("顶端遮挡清除的是顶端像素", try alpha(covered, 12, 1), 0)
        recorder.equal("顶端遮挡不清除底端像素", try alpha(covered, 12, 14), 255)
        let fractional = CGRect(x: 0.3, y: 0.3, width: 0.125, height: 0.25)
        guard let partial = PartPreview.redacted(source, redactions: [fractional]) else {
            throw FlowCLIError.setup("fractional redaction")
        }
        recorder.equal("遮挡向外覆盖边界相交的像素", try alpha(partial, 13, 8), 0)
        recorder.equal("保留布局的间隙透明", try alpha(preserved, 12, 8), 0)
        recorder.equal("保留布局的两块都可见", try [alpha(preserved, 2, 8), alpha(preserved, 29, 8)], [255, 255])
        recorder.equal("紧凑拼接只包含所选块和间隙", [compact.width, compact.height], [8, 40])
        recorder.equal("紧凑重排不夹带间隙原图", try alpha(compact, 4, 19), 0)
        let path = [CGPoint.zero, CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1), CGPoint(x: 0, y: 1)]
        let masked = try SafePayloadBuilder.payload(fromRegionImage: source, normalizedPath: path)
        recorder.equal("圈内保留，圈外透明", try [alpha(masked, 4, 8), alpha(masked, 25, 8)], [255, 0])
        recorder.failure("不完整遮罩不能退回整图", TransientCaptureError.payloadUnavailable) {
            _ = try SafePayloadBuilder.payload(fromRegionImage: source, normalizedPath: [.zero])
        }
        func candidate(_ rect: CGRect, _ score: Double) -> PartCandidate {
            PartCandidate(
                id: UUID(), rect: rect, level: 1, score: score, edgeCoverage: 1, cornerSupport: 1,
                contrast: 1, kind: .block)
        }
        let best = candidate(left, 0.82)
        recorder.equal(
            "足够领先可高亮", PartCandidateDetector.highlightedCandidate(in: [best, candidate(right, 0.66)])?.id, best.id)
        recorder.check(
            "分差不足时不高亮", PartCandidateDetector.highlightedCandidate(in: [best, candidate(right, 0.68)]) == nil)
        recorder.check("低置信度不高亮", PartCandidateDetector.highlightedCandidate(in: [candidate(left, 0.81)]) == nil)
        recorder.check("未完成的问答入口不可用", !TransientIntent.askOnly.hasAvailableHost)
        let seed = LiftSeed(
            displayID: 42, displayFrame: CGRect(x: -100, y: 0, width: 100, height: 50),
            pixelSize: CGSize(width: 200, height: 100), rect: CGRect(x: -90, y: 10, width: 20, height: 10),
            rotation: 0)
        recorder.check("负原点屏幕允许同屏框", seed.isInsideDisplay)
        let moved = LiftSeed(
            displayID: 42, displayFrame: seed.displayFrame, pixelSize: seed.pixelSize,
            rect: seed.rect.offsetBy(dx: 80, dy: 0), rotation: 0)
        recorder.check("再摘框跨屏时拒绝复用", !moved.isInsideDisplay)
    }

    private static func checkPlacement(_ recorder: FlowRecorder) {
        let screen = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let anchor = CGPoint(x: -640, y: 380)
        let placed = LiftPlacement.resolve(.init(anchor: anchor, screen: screen))
        recorder.equal("宽屏手边卡采用完整尺寸", placed?.tier, .preferred)
        recorder.check("手边卡不跨屏、不挡指针", placed.map { screen.contains($0.frame) && !$0.frame.contains(anchor) } == true)
        let strip = LiftPlacement.resolveStrip(anchor: anchor, avoided: [placed?.frame ?? .zero], screen: screen)
        recorder.check("组条不盖住手边卡", strip.map { !$0.frame.intersects(placed?.frame ?? .zero) } == true)
        func bar(_ width: CGFloat, _ lift: Bool) -> LiftActionBarPlacement {
            LiftActionBarLayout.resolve(
                .init(
                    ordinaryWidth: 400, height: 44, liftRequested: lift,
                    selection: CGRect(x: width / 2 - 200, y: 200, width: 400, height: 100),
                    bounds: CGRect(x: 0, y: 0, width: width, height: 600), lockedSide: nil))
        }
        recorder.equal("关闭摘取保持原栏宽度", bar(900, false).frame.width, 400)
        recorder.check("关闭摘取不宣称有内嵌入口", !bar(900, false).showsLiftInline)
        recorder.check("只有移动旧动作才能放下时回退菜单", !bar(510, true).showsLiftInline)
        recorder.check("窄屏回退菜单", !bar(430, true).showsLiftInline)
        let roomy = bar(900, true)
        recorder.check("空间充足时摘取可在栏内显示", roomy.showsLiftInline && roomy.frame.width == 472)
        recorder.equal("右扩不挪动普通动作的位置", roomy.frame.minX, bar(900, false).frame.minX)
    }

    /// Read a pixel in top-left coordinates without assuming the provider's storage format.
    private static func alpha(_ image: CGImage, _ col: Int, _ row: Int) throws -> UInt8 {
        guard let pixel = image.cropping(to: CGRect(x: col, y: row, width: 1, height: 1)),
            let context = CGContext(
                data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
            let buffer = context.data
        else { throw FlowCLIError.setup("alpha sampler") }
        context.setBlendMode(.copy)
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return buffer.load(fromByteOffset: 3, as: UInt8.self)
    }
}
