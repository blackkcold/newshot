import AppKit
import SwiftUI

/// 运行中 App 的应用图标。
///
/// 关于页与权限引导需要和 Dock、Finder 中看到的应用图标一致，因此读取
/// bundle 的 `AppIcon.icns`，而不是再画一枚图标。图标仅表示“这是 SnapGlass”，
/// 不承担交互，故对辅助技术隐藏，由相邻的标题文本承担语义。
struct AppIdentityMark: View {
    /// 图标的边长（pt）。
    var size: CGFloat = 80

    var body: some View {
        Image(nsImage: NSApplication.shared.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// 菜单栏空闲态使用的 Orbit 单色标识。
///
/// 与 `MenuBarStatusLabel` 使用同一份 `MenuBarOrbitMark.svg`。引导示意图和
/// 菜单栏提示都要指出“菜单栏里的哪个图标”，因此这里只在资源可用时显示
/// 模板图；资源缺失或解码失败时回退到 `camera.viewfinder`，即
/// `RecordingMenuBarIndicator.camera.systemImage`，与菜单栏本身实际显示的
/// 空闲态符号一致，避免文案指向一个实际不存在的图标。
struct MenuBarOrbitMarkView: View {
    /// 图标的边长（pt）。
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let image = Self.templateImage {
                Image(nsImage: image)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
            } else {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: size, weight: .regular))
                    .frame(width: size, height: size)
            }
        }
        .foregroundStyle(DS.Semantic.orbitAccent)
        .accessibilityHidden(true)
    }

    @MainActor
    private static let templateImage: NSImage? = {
        guard
            let url = Bundle.main.url(forResource: "MenuBarOrbitMark", withExtension: "svg"),
            let image = NSImage(contentsOf: url)
        else {
            return nil
        }
        image.isTemplate = true
        return image
    }()
}
