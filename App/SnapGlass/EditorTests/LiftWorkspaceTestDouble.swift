import Combine
import CoreGraphics
import Foundation

// 测试专用替身。真实的 `LiftWorkspace` / `FlowPreferences` 位于 App 目标的
// `Sources/Intelligence/`，EditorInteractionTests 不测试 Lift 行为；截图架的
// 少量源文件被编进本测试 target，只为满足它们对这两个类型的引用。
//
// 替身默认关闭（`lift = false`、`hasContent = false`），因此截图架现有的
// 非 Lift 测试行为不变。真实类型一进入本 target，就应删除本文件而不是让两套
// 定义并存。

/// 一次摘取的来源。替身只保留截图架实际构造的 `.shelf`。
enum LiftSource: Equatable {
    case shelf(UUID)
}

/// 复用摘取时传回的种子。截图架传 `nil` 并忽略回调，替身只需一个可比较的空类型。
struct LiftSeed: Equatable {}

/// 智能能力开关的最小替身：只有一个截图架会读的 `lift`。
@MainActor
final class FlowPreferences: ObservableObject {
    static let shared = FlowPreferences()

    @Published var lift = false
}

/// 摘取工作区的最小替身：截图架只判断有无内容、重新展示、失效来源和提交图片。
@MainActor
final class LiftWorkspace {
    static let shared = LiftWorkspace()

    var hasContent = false

    @discardableResult
    func showCurrent() -> Bool { hasContent }

    func invalidateSource(_ source: LiftSource) {}

    func present(
        _ image: CGImage,
        source: LiftSource,
        seed: LiftSeed?,
        collect: Bool,
        onReuse: @escaping (LiftSeed) -> Void
    ) {}
}
