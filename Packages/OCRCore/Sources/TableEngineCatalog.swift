import Foundation

/// One selectable local table recognition engine in Settings.
public struct TableEngineChoice: Sendable, Equatable, Identifiable {
    /// Built-in or dynamic offline engine kind.
    public enum Kind: Sendable, Equatable {
        case automatic
        case macDocument
        case ruledGrid
        case offlineModel(id: String)
    }

    /// Stable persisted value (`automatic`, `macDocument`, `ruledGrid`,
    /// `offline:<model-id>`).
    public let rawValue: String
    /// Engine kind used by UI for localized labels.
    public let kind: Kind
    /// Model display name for offline packs; built-ins are localized by the app.
    public let displayName: String?

    /// Identifiable conformance value equal to the persisted raw value.
    public var id: String { rawValue }

    /// Creates a selectable engine choice.
    public init(rawValue: String, kind: Kind, displayName: String? = nil) {
        self.rawValue = rawValue
        self.kind = kind
        self.displayName = displayName
    }
}

/// Resolves the stored engine preference to real available engines and lists
/// only engines that can actually run. Offline models appear only when a
/// verified pack is installed; no fake download/enable state is exposed.
public struct TableEngineCatalog: Sendable {
    private let offlineModels: any OfflineTableModelProviding
    private let documentEngine: (any TableStructureEngine)?
    private let ruledGridEngine: any TableStructureEngine
    private let borderlessEngine: any TableStructureEngine

    /// Creates the default catalog with Apple's local document API (on macOS
    /// 26+), the deterministic grid engines, and no unverified offline packs.
    public init() {
        let document: (any TableStructureEngine)?
        if #available(macOS 26.0, *) {
            document = DocumentTableStructureEngine()
        } else {
            document = nil
        }
        self.init(
            offlineModels: EmptyOfflineTableModelProvider(),
            documentEngine: document,
            ruledGridEngine: RuledGridTableStructureEngine(),
            borderlessEngine: BorderlessTableStructureEngine()
        )
    }

    init(
        offlineModels: any OfflineTableModelProviding,
        documentEngine: (any TableStructureEngine)?,
        ruledGridEngine: any TableStructureEngine,
        borderlessEngine: any TableStructureEngine
    ) {
        self.offlineModels = offlineModels
        self.documentEngine = documentEngine
        self.ruledGridEngine = ruledGridEngine
        self.borderlessEngine = borderlessEngine
    }

    /// Available choices in display order.
    public func choices() -> [TableEngineChoice] {
        var result: [TableEngineChoice] = [
            TableEngineChoice(rawValue: TableStructureEngineID.automatic.rawValue, kind: .automatic)
        ]
        if let documentEngine, documentEngine.isAvailable {
            result.append(
                TableEngineChoice(
                    rawValue: TableStructureEngineID.macDocument.rawValue,
                    kind: .macDocument
                )
            )
        }
        result.append(
            TableEngineChoice(
                rawValue: TableStructureEngineID.ruledGrid.rawValue,
                kind: .ruledGrid
            )
        )
        let osMajor = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        for model in offlineModels.installedModels where (model.minimumOSMajor ?? 0) <= osMajor {
            result.append(
                TableEngineChoice(
                    rawValue: "offline:\(model.id)",
                    kind: .offlineModel(id: model.id),
                    displayName: model.displayName
                )
            )
        }
        return result
    }

    /// Resolves a stored preference; unknown or unavailable values fall back
    /// to the automatic local chain rather than failing the scan.
    public func makeEngine(for rawValue: String) -> any TableStructureEngine {
        switch rawValue {
        case TableStructureEngineID.macDocument.rawValue:
            if let documentEngine, documentEngine.isAvailable {
                return documentEngine
            }
        case TableStructureEngineID.ruledGrid.rawValue:
            return AutomaticTableStructureEngine(
                primary: nil,
                ruled: ruledGridEngine,
                borderless: borderlessEngine,
                descriptor: .ruledGrid
            )
        case let value where value.hasPrefix("offline:"):
            let modelID = String(value.dropFirst("offline:".count))
            if let engine = try? offlineModels.makeEngine(for: modelID), engine.isAvailable {
                return engine
            }
        default:
            break
        }
        return AutomaticTableStructureEngine(
            primary: documentEngine,
            ruled: ruledGridEngine,
            borderless: borderlessEngine,
            descriptor: .automatic
        )
    }
}
