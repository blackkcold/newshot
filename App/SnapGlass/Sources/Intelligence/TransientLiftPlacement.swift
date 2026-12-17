import CoreGraphics

// MARK: - 动作栏布局

/// 动作栏贴靠在哪一侧。
enum LiftActionBarSide: Equatable {
    /// 选区下方。
    case below
    /// 选区上方。
    case above
}

/// 动作栏一次布局的结果。
struct LiftActionBarPlacement: Equatable {
    /// 动作栏在遮罩内的矩形。
    let frame: CGRect
    /// 「摘取」是否能在栏内原位向右展开。
    let showsLiftInline: Bool
    /// 实际贴靠方向。
    let side: LiftActionBarSide
}

/// 动作栏一次布局的输入。
struct LiftActionBarLayoutInput {
    /// 不含「摘取」时动作栏的实测宽度。
    let ordinaryWidth: CGFloat
    /// 动作栏实测高度。
    let height: CGFloat
    /// 本次是否允许出现「摘取」。
    let liftRequested: Bool
    /// 当前选区（遮罩本地坐标）。
    let selection: CGRect
    /// 遮罩边界。
    let bounds: CGRect
    /// 拖动期间锁定的贴靠方向；`nil` 时重新选边。
    let lockedSide: LiftActionBarSide?
}

/// 动作栏的位置与「摘取」展开策略。
///
/// 旧栏先按 `max(400, fittingWidth) × max(44, fittingHeight)` 算，新增位向右扩
/// 72 pt。向右扩之后如果会压到选框手柄，就把「摘取」退回原下拉菜单，而不是
/// 缩窄按钮、挪整条栏，或先居中再把按钮挪到鼠标下面。
enum LiftActionBarLayout {
    /// 新增位占的宽度（64 pt 按钮 + 8 pt 间隔）。
    static let liftSlotWidth: CGFloat = 72
    /// 「摘取」按钮的目标尺寸。
    static let liftButtonSize = CGSize(width: 64, height: 32)
    /// 旧栏的最小宽高。
    static let minimumWidth: CGFloat = 400
    static let minimumHeight: CGFloat = 44
    /// 栏与选区之间的间隔。
    static let anchorGap: CGFloat = 12
    /// 与安全边之间的距离。
    static let edgeInset: CGFloat = 8
    /// 与 AreaTrackingView.hitHandle 的 22 pt 命中直径一致。
    static let handleClearance: CGFloat = 11

    /// 计算动作栏矩形。
    ///
    /// - Parameter input: 本次布局的实测尺寸、选区与安全边。
    /// - Returns: 栏矩形与「摘取」是否留在栏内。
    static func resolve(_ input: LiftActionBarLayoutInput) -> LiftActionBarPlacement {
        let ordinary = place(
            width: max(minimumWidth, input.ordinaryWidth),
            height: max(minimumHeight, input.height),
            selection: input.selection,
            bounds: input.bounds,
            lockedSide: input.lockedSide
        )
        var expanded = ordinary.frame
        expanded.size.width += liftSlotWidth
        let inline =
            input.liftRequested
            && input.bounds.insetBy(dx: edgeInset, dy: edgeInset).contains(expanded)
            && !expanded.intersects(input.selection.insetBy(dx: -handleClearance, dy: -handleClearance))
        return LiftActionBarPlacement(
            frame: inline ? expanded : ordinary.frame,
            showsLiftInline: inline,
            side: ordinary.side
        )
    }

    private static func place(
        width: CGFloat,
        height: CGFloat,
        selection: CGRect,
        bounds: CGRect,
        lockedSide: LiftActionBarSide?
    ) -> LiftActionBarPlacement {
        let size = CGSize(width: width, height: height)
        let proposedX = selection.midX - width / 2
        let originX = min(
            max(proposedX, bounds.minX + edgeInset),
            max(bounds.minX + edgeInset, bounds.maxX - width - edgeInset)
        )

        let belowFit = selection.minY - height - anchorGap >= bounds.minY + edgeInset
        let aboveFit = selection.maxY + anchorGap + height <= bounds.maxY - edgeInset

        let side: LiftActionBarSide
        if let lockedSide {
            side = lockedSide
        } else if belowFit {
            side = .below
        } else if aboveFit {
            side = .above
        } else {
            side = .below
        }

        let originY: CGFloat
        if lockedSide == nil && !belowFit && !aboveFit {
            // 两侧都放不下：贴在中线，让栏尽可能可读；「摘取」此时由调用方退回菜单。
            originY = bounds.midY - height / 2
        } else {
            originY = side == .above ? selection.maxY + anchorGap : selection.minY - height - anchorGap
        }
        let clampedY = min(
            max(originY, bounds.minY + edgeInset),
            max(bounds.minY + edgeInset, bounds.maxY - height - edgeInset)
        )
        return LiftActionBarPlacement(
            frame: CGRect(origin: CGPoint(x: originX, y: clampedY), size: size),
            showsLiftInline: false,
            side: side
        )
    }
}
