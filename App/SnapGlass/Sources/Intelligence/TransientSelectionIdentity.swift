import CoreGraphics
import Foundation

// MARK: - 屏幕几何版本

/// 当前所有活动显示器的几何指纹。
///
/// 复用方框只对「同一块屏、同一套排列」成立：换屏、改缩放、旋转、把另一块
/// 屏挪到左边都会改变 Quartz 全局坐标。这里把所有活动显示器的边界、旋转与
/// 像素尺寸折成一个整数版本，不一致就要求用户重新框选，而不是猜。
enum DisplayGeometry {
    /// 当前屏幕排列的版本号；取不到显示器时返回 0。
    static func currentRevision() -> UInt64 {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return 0 }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return 0 }

        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for displayID in displays.prefix(Int(count)).sorted() {
            hash = mix(hash, UInt64(displayID))
            let bounds = CGDisplayBounds(displayID)
            for value in [bounds.minX, bounds.minY, bounds.width, bounds.height, CGDisplayRotation(displayID)] {
                hash = mix(hash, Double(value).bitPattern)
            }
            hash = mix(hash, UInt64(CGDisplayPixelsWide(displayID)))
            hash = mix(hash, UInt64(CGDisplayPixelsHigh(displayID)))
        }
        return hash
    }

    /// 显示器当前是否仍然活动。
    static func isDisplayActive(_ displayID: CGDirectDisplayID) -> Bool {
        CGDisplayIsActive(displayID) != 0
    }

    /// 显示器是否仍然连着（可能处于睡眠）。
    static func isDisplayOnline(_ displayID: CGDirectDisplayID) -> Bool {
        CGDisplayIsOnline(displayID) != 0
    }

    private static func mix(_ hash: UInt64, _ value: UInt64) -> UInt64 {
        (hash ^ value) &* 0x100_0000_01b3
    }
}

// MARK: - 冻结选区身份

/// 一次选区在确认那一刻被冻结下来的身份。
///
/// 取图前与成片后各核对一次；任何一项变化都放弃这次成片，而不是退到更大的矩形。
struct TransientSelectionIdentity: Equatable, Sendable {
    /// 本次确认的票号。
    let ticket: SelectionTicket
    /// 选区所在显示器的 Quartz 边界。
    let displayFrame: CGRect
    /// 选区所在显示器的像素尺寸。
    let pixelSize: CGSize
    /// 选区所在显示器的旋转角。
    let rotation: Double

    /// 从票号与当前显示器状态建立身份；显示器缺失时返回 `nil`。
    init?(ticket: SelectionTicket) {
        let frame = CGDisplayBounds(ticket.displayID)
        let pixelWidth = CGDisplayPixelsWide(ticket.displayID)
        let pixelHeight = CGDisplayPixelsHigh(ticket.displayID)
        guard frame.width > 0, frame.height > 0, pixelWidth > 0, pixelHeight > 0 else { return nil }
        self.ticket = ticket
        self.displayFrame = frame
        self.pixelSize = CGSize(width: pixelWidth, height: pixelHeight)
        self.rotation = CGDisplayRotation(ticket.displayID)
    }

    /// 显示器几何是否仍与建立选区时一致。
    var isGeometryCurrent: Bool {
        guard DisplayGeometry.isDisplayActive(ticket.displayID) else { return false }
        guard CGDisplayBounds(ticket.displayID) == displayFrame else { return false }
        guard CGDisplayRotation(ticket.displayID) == rotation else { return false }
        guard CGDisplayPixelsWide(ticket.displayID) == Int(pixelSize.width),
            CGDisplayPixelsHigh(ticket.displayID) == Int(pixelSize.height)
        else { return false }
        return DisplayGeometry.currentRevision() == ticket.geometryRevision
    }

    /// 该身份对应的几何种子。
    func seed(for rect: CGRect) -> LiftSeed {
        LiftSeed(
            displayID: ticket.displayID,
            displayFrame: displayFrame,
            pixelSize: pixelSize,
            rect: rect,
            rotation: rotation
        )
    }
}
