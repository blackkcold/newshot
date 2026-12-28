import AppKit
import Foundation

/// 正常启动时按 bundle ID 防重的决策结果。
enum SingleInstanceDecision: Equatable, Sendable {
    /// 允许当前进程继续启动。
    case allow
    /// 激活已有实例后让当前进程退出。
    case activateExisting(pid: pid_t)
}

/// 单实例守卫的纯逻辑，输入显式、可单测。
enum SingleInstancePolicy {
    /// 一个运行中的 App 实例。
    struct RunningInstance: Equatable, Sendable {
        /// 进程号；非正值会被忽略。
        let pid: pid_t
        /// 该实例的 bundle ID。
        let bundleIdentifier: String
    }

    /// 判断当前进程是否应当继续启动。
    ///
    /// AgentMode 通道始终放行，以保留 `open -n` 隔离测试能力。正常启动仅
    /// 比较同 bundle ID、不同且有效的 PID；有多个候选时固定选择最小 PID，
    /// 保证结果确定。
    ///
    /// - Parameters:
    ///   - currentPID: 当前进程的 PID。
    ///   - bundleIdentifier: 当前进程的 bundle ID。
    ///   - runningInstances: 查询到的运行实例列表。
    ///   - isAgent: 是否处于 AgentMode。
    /// - Returns: `.allow` 或需要激活的已有实例 PID。
    static func decide(
        currentPID: pid_t,
        bundleIdentifier: String,
        runningInstances: [RunningInstance],
        isAgent: Bool
    ) -> SingleInstanceDecision {
        if isAgent { return .allow }

        let otherPIDs =
            runningInstances
            .filter { instance in
                instance.bundleIdentifier == bundleIdentifier
                    && instance.pid > 0
                    && instance.pid != currentPID
            }
            .map(\.pid)

        guard let existingPID = otherPIDs.min() else { return .allow }
        return .activateExisting(pid: existingPID)
    }
}

/// AppKit 侧的薄封装：正常启动发现已有同 bundle ID 实例时，激活它并退出。
@MainActor
enum SingleInstanceGuard {
    /// 检查并处理正常启动时的重复实例。
    ///
    /// 不终止、不强杀已有进程；只激活被选中的已有实例，然后以成功状态
    /// 结束当前新进程。
    static func enforceForNormalLaunch() {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier else { return }

        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        let instances = running.map { application in
            SingleInstancePolicy.RunningInstance(
                pid: application.processIdentifier,
                bundleIdentifier: application.bundleIdentifier ?? bundleIdentifier
            )
        }
        let decision = SingleInstancePolicy.decide(
            currentPID: ProcessInfo.processInfo.processIdentifier,
            bundleIdentifier: bundleIdentifier,
            runningInstances: instances,
            isAgent: false
        )

        guard case let .activateExisting(pid) = decision,
            let existing = running.first(where: { $0.processIdentifier == pid })
        else { return }

        existing.activate(options: [.activateIgnoringOtherApps])
        exit(EXIT_SUCCESS)
    }
}
