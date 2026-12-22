import Foundation

// MARK: - Foundation 扩展
// 共享的 Foundation 类型扩展，供各模块使用

// MARK: - Data 扩展

extension Data {

    /// 安全清零内存中的敏感数据
    /// 使用后确保敏感数据（如 OCR 识别结果）不被残留在内存中
    public mutating func zeroize() {
        let count = self.count
        self.withUnsafeMutableBytes { pointer in
            guard let baseAddress = pointer.baseAddress else { return }
            memset_s(baseAddress, count, 0, count)
        }
    }
}

// MARK: - UserDefaults 扩展

/// Property wrapper that reads and writes a value in `UserDefaults.standard`.
///
/// Reading returns the stored value when present and the declared default otherwise, so a wrapper
/// can be used as a plain property without a separate lookup.
@propertyWrapper
public struct UserDefault<T: Sendable>: Sendable {
    /// `UserDefaults` key the wrapper reads and writes.
    public let key: String
    /// Value returned while the key has no stored object.
    public let defaultValue: T

    /// Creates a wrapper for `key` that falls back to `defaultValue`.
    ///
    /// - Parameters:
    ///   - key: The `UserDefaults` key to read and write.
    ///   - defaultValue: The value returned while the key is unset.
    public init(_ key: String, defaultValue: T) {
        self.key = key
        self.defaultValue = defaultValue
    }

    /// The stored value, or `defaultValue` while the key is unset.
    ///
    /// Assigning writes the new value to `UserDefaults.standard`.
    public var wrappedValue: T {
        get {
            UserDefaults.standard.object(forKey: key) as? T ?? defaultValue
        }
        nonmutating set {
            UserDefaults.standard.set(newValue, forKey: key)
        }
    }
}

// MARK: - URL 扩展

extension URL {

    /// 应用支持目录 (Application Support)
    public static var appSupportDirectory: URL {
        let paths = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )
        return appSupportDirectory(
            for: ProductPaths.currentStorageNamespace,
            baseDirectory: paths[0]
        )
    }

    /// 指定命名空间下的应用支持目录。
    ///
    /// - Parameter namespace: 解析后的本机存储命名空间。
    /// - Returns: 位于系统 Application Support 下的命名空间目录。
    public static func appSupportDirectory(
        for namespace: ProductPaths.StorageNamespace
    ) -> URL {
        let paths = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )
        return appSupportDirectory(for: namespace, baseDirectory: paths[0])
    }

    /// 在给定 Application Support 根目录下组合命名空间目录。
    ///
    /// - Parameters:
    ///   - namespace: 解析后的本机存储命名空间。
    ///   - baseDirectory: Application Support 根目录，测试可传入合成路径。
    /// - Returns: 追加命名空间目录名后的 URL。
    public static func appSupportDirectory(
        for namespace: ProductPaths.StorageNamespace,
        baseDirectory: URL
    ) -> URL {
        baseDirectory.appendingPathComponent(
            namespace.applicationSupportDirectoryName,
            isDirectory: true
        )
    }

    /// 确保目录存在
    public func ensureDirectoryExists() throws {
        try FileManager.default.createDirectory(
            at: self,
            withIntermediateDirectories: true,
            attributes: nil
        )
    }
}
