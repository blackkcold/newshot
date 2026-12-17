import CoreGraphics
import Foundation

// MARK: - 临时意图

/// 一次选区确认后的临时去向。
///
/// 这三种意图只在 `performAreaSelection` 的最前面分流，绝不进入旧的
/// `performCapture`：不写截图架、不写历史、不写剪贴板、不跑自动 OCR。
/// 普通截图仍然由 `AreaCaptureAction` 的原发布路径负责。
enum TransientIntent: String, Sendable, CaseIterable {
    /// 摘取：临时使用，关闭后不保留。
    case lift
    /// 收一组：显式确认摘取并直接加入当前临时组。
    case collect
    /// 问选区：只用于一次提问，不产出可拖动的原图。
    case askOnly

    /// 本版是否已有对应的宿主表面。
    ///
    /// 问答表面属于后续切片（`askOnly` 由 `LiftWorkspace` 之外的宿主承担）。
    /// 在它真正可用之前，动作栏不展示这一项，而不是给一个按了没反应的入口。
    var hasAvailableHost: Bool {
        self != .askOnly
    }
}

/// 绑定一次选区的票号。
///
/// 任何异步等待之后都要用票号复核：会话已关闭、几何已变、来源已换代时，
/// 迟到的成片不得写进任何表面。跨线程只传值，不把 `NSEvent` 或视图带进任务。
struct SelectionTicket: Equatable, Sendable {
    /// 本次选区会话的身份。
    let sessionID: UUID
    /// 选区所在显示器。
    let displayID: CGDirectDisplayID
    /// 会话内单调递增的确认代次。
    let generation: UInt64
    /// 选区建立时的屏幕几何版本；变化后旧选区不再可信。
    let geometryRevision: UInt64
    /// 选区内容版本；重新框选或改变形状后递增。
    let contentRevision: UInt64
}

// MARK: - 摘取种子

/// 交给临时表面的几何种子（Quartz 全局坐标）。
///
/// 只记几何，不记内容：表面不得据此重拍或回填上一张的像素。
struct LiftSeed: Equatable, Sendable {
    /// 选区所在显示器。
    let displayID: CGDirectDisplayID
    /// 该显示器的 Quartz 全局边界（`CGDisplayBounds`）。
    let displayFrame: CGRect
    /// 该显示器的像素尺寸。
    let pixelSize: CGSize
    /// 选区在该显示器上的 Quartz 全局矩形。
    let rect: CGRect
    /// 该显示器的旋转角（度）。
    let rotation: Double

    /// 逐项构造种子。
    init(
        displayID: CGDirectDisplayID,
        displayFrame: CGRect,
        pixelSize: CGSize,
        rect: CGRect,
        rotation: Double
    ) {
        self.displayID = displayID
        self.displayFrame = displayFrame
        self.pixelSize = pixelSize
        self.rect = rect
        self.rotation = rotation
    }

    /// 从显示器与 Quartz 矩形推导种子；显示器不可用时返回 `nil`。
    init?(displayID: CGDirectDisplayID, quartzRect: CGRect) {
        let displayFrame = CGDisplayBounds(displayID)
        let pixelWidth = CGDisplayPixelsWide(displayID)
        let pixelHeight = CGDisplayPixelsHigh(displayID)
        guard displayFrame.width > 0, displayFrame.height > 0,
            pixelWidth > 0, pixelHeight > 0
        else { return nil }
        self.init(
            displayID: displayID,
            displayFrame: displayFrame,
            pixelSize: CGSize(width: pixelWidth, height: pixelHeight),
            rect: quartzRect,
            rotation: CGDisplayRotation(displayID)
        )
    }

    /// 选区是否落在显示器边界内（允许 1 pt 的换算误差）。
    var isInsideDisplay: Bool {
        displayFrame.insetBy(dx: -1, dy: -1).contains(rect)
    }
}

/// 「再摘同处」复用的几何。
///
/// 只存上一张手动确认过的显示器、屏幕几何版本与 Quartz 逻辑框；
/// 组 ID 由持有组的表面传入，取图侧只知道几何。
struct ReuseSeed: Equatable, Sendable {
    /// 请求复用的临时组；表面未提供时为 `nil`，由表面在收到结果时复核。
    let groupID: UUID?
    /// 该组最近一次确认的代次。
    let generation: UInt64
    /// 目标显示器。
    let displayID: CGDirectDisplayID
    /// 建立该方框时的屏幕几何版本。
    let geometryRevision: UInt64
    /// 目标显示器的 Quartz 全局矩形。
    let quartzRect: CGRect
    /// 这一张会是组内第几张（1 起）；表面不知道时传 `nil`。
    let memberOrdinal: Int?

    /// 逐项构造复用种子。
    init(
        groupID: UUID?,
        generation: UInt64,
        displayID: CGDirectDisplayID,
        geometryRevision: UInt64,
        quartzRect: CGRect,
        memberOrdinal: Int? = nil
    ) {
        self.groupID = groupID
        self.generation = generation
        self.displayID = displayID
        self.geometryRevision = geometryRevision
        self.quartzRect = quartzRect
        self.memberOrdinal = memberOrdinal
    }

    /// 只由几何建立复用种子（工作区回调只提供 `LiftSeed`）。
    init(geometry seed: LiftSeed) {
        self.init(
            groupID: nil,
            generation: 0,
            displayID: seed.displayID,
            geometryRevision: DisplayGeometry.currentRevision(),
            quartzRect: seed.rect,
            memberOrdinal: nil
        )
    }

    /// 该种子对应的摘取几何；显示器已消失时返回 `nil`。
    var liftSeed: LiftSeed? {
        LiftSeed(displayID: displayID, quartzRect: quartzRect)
    }
}

// MARK: - 错误

/// 临时取图失败的原因，用于给用户一句可解释的话。
enum TransientCaptureError: Error, Equatable {
    /// 冻结帧缺失，且不允许为此重拍。
    case missingFrozenFrame
    /// 选区超出了显示器边界。
    case selectionOutsideDisplay
    /// 显示器在当前时刻不可用。
    case displayUnavailable
    /// 严格裁切或独立缓冲创建失败。
    case payloadUnavailable
    /// 选区太小，不构成一次取图。
    case selectionTooSmall
}
