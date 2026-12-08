/// 产品名在用户数据路径、文件名与跨进程通知中的固定字面量。
///
/// 这些值必须逐字节保持不变：改动任一常量都会让升级后的应用找不到旧数据，
/// 或让通知的发送方与接收方对不上。集中在此处只是为了消除散落的重复字面量，
/// 不代表这些值可以随产品改名而调整。
public enum ProductPaths {
    /// 录制文件目录：`~/Movies/SnapGlass`
    public static let recordingsDirectoryName = "SnapGlass"

    /// 应用支持目录：`~/Library/Application Support/SnapGlass`
    public static let applicationSupportDirectoryName = "SnapGlass"

    /// 应用缓存目录：`~/Library/Caches/SnapGlass`
    public static let applicationCacheDirectoryName = "SnapGlass"

    /// 会话目录前缀（隐藏目录 `.SnapGlassSessions`）
    public static let sessionsDirectoryName = ".SnapGlassSessions"

    /// 图片导出目录：`~/Pictures/SnapGlass`
    public static let picturesDirectoryName = "SnapGlass"

    /// 截图文件名前缀，如 `SnapGlass_2026-12-07.png`
    public static let screenshotFilePrefix = "SnapGlass_"

    /// 录制文件名前缀，如 `SnapGlass_2026-12-07_10-00-00.mp4`
    public static let recordingFilePrefix = "SnapGlass_"

    /// 录制暂存文件名前缀（隐藏文件 `.SnapGlass-<uuid>.mp4.partial`）
    public static let recordingTemporaryFilePrefix = ".SnapGlass-"

    /// 跨进程通知名
    public static let libraryDidChangeNotification = "SnapGlass.recordingLibraryDidChange"
}
