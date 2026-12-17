import Foundation

/// A closed extension that can be installed into the open app at startup.
///
/// The public core knows nothing about concrete paid features. The official
/// build compiles a private bootstrap adapter that registers one or more
/// extensions; community builds link only the empty registry and remain fully
/// functional as the free edition.
@MainActor
public protocol PlusExtension: AnyObject {
    /// Installs the extension. Called once from the app entry point.
    func install()
}

/// Generic registration point for optional closed extensions.
///
/// Registration is intentionally explicit rather than name-based so the public
/// source contains no private module names. Contract tests inject a fake
/// extension and verify ordering and default no-op behaviour.
@MainActor
public enum PlusExtensionRegistry {
    /// Creates a fresh extension instance when the app starts.
    public typealias Factory = () -> any PlusExtension

    private static var factories: [Factory] = []
    private static var instances: [any PlusExtension] = []

    /// Registers a factory. Calling installAll later creates and installs each one.
    public static func register(_ factory: @escaping Factory) {
        factories.append(factory)
    }

    /// Installs every registered extension in registration order.
    public static func installAll() {
        let pending = factories
        factories.removeAll()
        for factory in pending {
            let instance = factory()
            instances.append(instance)
            instance.install()
        }
    }

    /// Removes all registrations and instances; used by contract tests.
    public static func resetForTesting() {
        factories.removeAll()
        instances.removeAll()
    }

    /// Number of installed extensions; used by contract tests.
    public static var installedCountForTesting: Int { instances.count }
}
