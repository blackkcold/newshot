import Foundation

/// Metadata for one verified offline table model pack.
///
/// The app never treats a pack as installed just because a file exists: its
/// manifest, version, licence, size, and digest are part of the descriptor that
/// future download/inference code must validate before offering an engine.
public struct OfflineTableModelDescriptor: Codable, Sendable, Equatable, Identifiable {
    /// Stable model identifier (for example `slanet-plus`).
    public let id: String
    /// Model/pack version string.
    public let version: String
    /// Name shown in the settings model picker.
    public let displayName: String
    /// License identifier, such as `Apache-2.0`.
    public let license: String
    /// Model source or documentation URL.
    public let source: String
    /// Expected SHA-256 digest for the downloaded model file.
    public let sha256: String
    /// Expected model file size in bytes.
    public let byteSize: Int64
    /// Minimum required macOS major version, if any.
    public let minimumOSMajor: Int?

    /// Creates an offline model descriptor.
    public init(
        id: String,
        version: String,
        displayName: String,
        license: String,
        source: String,
        sha256: String,
        byteSize: Int64,
        minimumOSMajor: Int? = nil
    ) {
        self.id = id
        self.version = version
        self.displayName = displayName
        self.license = license
        self.source = source
        self.sha256 = sha256
        self.byteSize = byteSize
        self.minimumOSMajor = minimumOSMajor
    }
}

/// Reserved local-model provider contract. Only genuinely installed, verified
/// packs may be returned here; the settings UI lists only `installedModels`.
public protocol OfflineTableModelProviding: Sendable {
    /// Verified model packs currently installed on this Mac.
    var installedModels: [OfflineTableModelDescriptor] { get }
    /// Returns a ready local engine for an installed model id.
    func makeEngine(for modelID: String) throws -> any TableStructureEngine
}

/// Default provider for builds with no verified offline model pack/runtime.
///
/// It intentionally exposes no models and no download/enable UI, so the app
/// never ships a fake offline model option.
public struct EmptyOfflineTableModelProvider: OfflineTableModelProviding {
    /// Creates an empty provider.
    public init() {}

    /// Verified model packs currently installed on this Mac.
    public var installedModels: [OfflineTableModelDescriptor] { [] }

    /// Rejects any model lookup because no offline pack/runtime is installed.
    public func makeEngine(for modelID: String) throws -> any TableStructureEngine {
        throw TableStructureEngineError.offlineModelUnavailable(modelID)
    }
}
