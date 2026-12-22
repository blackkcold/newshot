import CryptoKit
import Foundation

/// 产品名在用户数据路径、文件名与跨进程通知中的固定字面量。
///
/// 目录名默认逐字节保持旧值；仅当应用主 Bundle 的 Info.plist 布尔键
/// `IsolateLocalStorage` 为 `true` 时，目录名中的 `SnapGlass` 片段会替换为
/// `SnapGlass-<完整 bundleIdentifier>`。文件名前缀与跨进程通知名不参与目录隔离。
public enum ProductPaths {
    static let isolationInfoPlistKey = "IsolateLocalStorage"
    fileprivate static let legacyDirectoryName = "SnapGlass"

    /// 解析后的本机存储命名空间。
    public struct StorageNamespace: Sendable, Equatable {
        /// 未开启隔离的旧版命名空间。
        public static let legacy = StorageNamespace(safeIdentifier: nil)

        let safeIdentifier: String?

        /// 是否使用独立于旧版 `SnapGlass` 的目录命名空间。
        public var isIsolated: Bool { safeIdentifier != nil }

        var baseDirectoryName: String {
            guard let safeIdentifier else { return "SnapGlass" }
            return "SnapGlass-\(safeIdentifier)"
        }

        /// 录制目录名，隔离后替换其中的 `SnapGlass` 片段。
        public var recordingsDirectoryName: String {
            replacingLegacyName(ProductPaths.legacyDirectoryName)
        }

        /// 应用支持目录名，隔离后替换其中的 `SnapGlass` 片段。
        public var applicationSupportDirectoryName: String {
            replacingLegacyName(ProductPaths.legacyDirectoryName)
        }

        /// 应用缓存目录名，隔离后替换其中的 `SnapGlass` 片段。
        public var applicationCacheDirectoryName: String {
            replacingLegacyName(ProductPaths.legacyDirectoryName)
        }

        /// 会话目录名（默认 `.SnapGlassSessions`），隔离后替换其中的 `SnapGlass` 片段。
        public var sessionsDirectoryName: String {
            replacingLegacyName(".SnapGlassSessions")
        }

        /// 图片导出目录名，隔离后替换其中的 `SnapGlass` 片段。
        public var picturesDirectoryName: String {
            replacingLegacyName(ProductPaths.legacyDirectoryName)
        }

        private func replacingLegacyName(_ legacyName: String) -> String {
            legacyName.replacingOccurrences(
                of: ProductPaths.legacyDirectoryName,
                with: baseDirectoryName
            )
        }
    }

    /// 当前应用主 Bundle 解析出的存储命名空间。
    public static let currentStorageNamespace: StorageNamespace = storageNamespace(
        infoDictionary: Bundle.main.infoDictionary,
        bundleIdentifier: Bundle.main.bundleIdentifier
    )

    /// 从 Info.plist 与 bundle identifier 解析存储命名空间。
    public static func storageNamespace(
        infoDictionary: [String: Any]?,
        bundleIdentifier: String? = nil
    ) -> StorageNamespace {
        let identifier =
            bundleIdentifier
            ?? (infoDictionary?["CFBundleIdentifier"] as? String)
        return storageNamespace(
            isolationEnabled: isIsolationEnabled(in: infoDictionary),
            bundleIdentifier: identifier
        )
    }

    static func storageNamespace(
        isolationEnabled: Bool,
        bundleIdentifier: String?
    ) -> StorageNamespace {
        guard isolationEnabled else { return .legacy }
        return StorageNamespace(safeIdentifier: safeIdentifier(for: bundleIdentifier))
    }

    /// 录制文件目录：`~/Movies/SnapGlass`
    public static var recordingsDirectoryName: String {
        currentStorageNamespace.recordingsDirectoryName
    }

    /// 应用支持目录：`~/Library/Application Support/SnapGlass`
    public static var applicationSupportDirectoryName: String {
        currentStorageNamespace.applicationSupportDirectoryName
    }

    /// 应用缓存目录：`~/Library/Caches/SnapGlass`
    public static var applicationCacheDirectoryName: String {
        currentStorageNamespace.applicationCacheDirectoryName
    }

    /// 会话目录前缀（隐藏目录 `.SnapGlassSessions`）
    public static var sessionsDirectoryName: String {
        currentStorageNamespace.sessionsDirectoryName
    }

    /// 图片导出目录：`~/Pictures/SnapGlass`
    public static var picturesDirectoryName: String {
        currentStorageNamespace.picturesDirectoryName
    }

    /// 截图文件名前缀，如 `SnapGlass_2026-12-07.png`
    public static let screenshotFilePrefix = "SnapGlass_"

    /// 录制文件名前缀，如 `SnapGlass_2026-12-07_10-00-00.mp4`
    public static let recordingFilePrefix = "SnapGlass_"

    /// 录制暂存文件名前缀（隐藏文件 `.SnapGlass-<uuid>.mp4.partial`）
    public static let recordingTemporaryFilePrefix = ".SnapGlass-"

    /// 跨进程通知名
    public static let libraryDidChangeNotification = "SnapGlass.recordingLibraryDidChange"

    // MARK: - Storage namespace helpers

    // Leave room for `.SnapGlass-<identifier>Sessions` in one path component.
    // With 236 bytes the longest isolated sessions name is exactly 255 bytes.
    private static let maxIdentifierByteCount = 236

    private static func isIsolationEnabled(in infoDictionary: [String: Any]?) -> Bool {
        guard let value = infoDictionary?[isolationInfoPlistKey] else { return false }
        if let number = value as? NSNumber {
            return CFGetTypeID(number as CFTypeRef) == CFBooleanGetTypeID()
                && number.boolValue
        }
        return value as? Bool ?? false
    }

    /// Returns a safe single path component for the bundle identifier.
    ///
    /// Valid ASCII bundle identifiers are kept in full. Invalid identifiers are
    /// percent-encoded with a leading `~`; overlong values use `~h-<sha256>`.
    /// Missing identifiers use `~empty`, never the legacy `SnapGlass` name.
    private static func safeIdentifier(for bundleIdentifier: String?) -> String {
        guard let raw = bundleIdentifier, !raw.isEmpty, raw != ".", raw != ".." else {
            return "~empty"
        }
        let bytes = Array(raw.utf8)
        if bytes.count <= maxIdentifierByteCount,
            bytes.allSatisfy({ isAllowedIdentifierByte($0) })
        {
            return raw
        }
        let encoded = percentEncoded(raw)
        if encoded.utf8.count <= maxIdentifierByteCount {
            return encoded.isEmpty ? "~empty" : "~\(encoded)"
        }
        let digest =
            SHA256.hash(data: Data(raw.utf8))
            .map { String(format: "%02x", Int($0)) }
            .joined()
        return "~h-\(digest)"
    }

    private static func percentEncoded(_ raw: String) -> String {
        var bytes: [UInt8] = []
        for byte in raw.utf8 {
            if isAllowedIdentifierByte(byte) {
                bytes.append(byte)
            } else {
                bytes.append(contentsOf: String(format: "%%%02X", Int(byte)).utf8)
            }
        }
        return String(bytes: bytes, encoding: .utf8) ?? "~empty"
    }

    private static func isAllowedIdentifierByte(_ byte: UInt8) -> Bool {
        switch byte {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2E, 0x2D, 0x5F:
            return true
        default:
            return false
        }
    }
}
