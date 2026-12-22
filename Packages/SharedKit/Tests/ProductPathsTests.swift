import Foundation
import Testing

@testable import SharedKit

/// 锁定产品名相关字面量，避免「顺手改名」悄悄搬走用户数据。
struct ProductPathsTests {
    @Test func pathAndFileNameLiteralsStayByteIdentical() {
        #expect(ProductPaths.recordingsDirectoryName == "SnapGlass")
        #expect(ProductPaths.applicationSupportDirectoryName == "SnapGlass")
        #expect(ProductPaths.applicationCacheDirectoryName == "SnapGlass")
        #expect(ProductPaths.sessionsDirectoryName == ".SnapGlassSessions")
        #expect(ProductPaths.picturesDirectoryName == "SnapGlass")
        #expect(ProductPaths.screenshotFilePrefix == "SnapGlass_")
        #expect(ProductPaths.recordingFilePrefix == "SnapGlass_")
        #expect(ProductPaths.recordingTemporaryFilePrefix == ".SnapGlass-")
        #expect(ProductPaths.libraryDidChangeNotification == "SnapGlass.recordingLibraryDidChange")
    }

    @Test func screenshotPrefixKeepsItsSeparator() {
        #expect(ProductPaths.screenshotFilePrefix.hasSuffix("_"))
    }

    @Test func storageNamespaceStaysLegacyWithoutBooleanTrue() {
        let absent = ProductPaths.storageNamespace(
            infoDictionary: ["CFBundleIdentifier": "com.example.variant"],
            bundleIdentifier: "com.example.variant"
        )
        let falseValue = ProductPaths.storageNamespace(
            infoDictionary: [
                "CFBundleIdentifier": "com.example.variant",
                "IsolateLocalStorage": false,
            ],
            bundleIdentifier: "com.example.variant"
        )
        let stringValue = ProductPaths.storageNamespace(
            infoDictionary: [
                "CFBundleIdentifier": "com.example.variant",
                "IsolateLocalStorage": "YES",
            ],
            bundleIdentifier: "com.example.variant"
        )
        let numberValue = ProductPaths.storageNamespace(
            infoDictionary: [
                "CFBundleIdentifier": "com.example.variant",
                "IsolateLocalStorage": 1,
            ],
            bundleIdentifier: "com.example.variant"
        )

        for namespace in [absent, falseValue, stringValue, numberValue] {
            #expect(namespace == .legacy)
            #expect(!namespace.isIsolated)
            #expect(namespace.recordingsDirectoryName == "SnapGlass")
            #expect(namespace.applicationSupportDirectoryName == "SnapGlass")
            #expect(namespace.applicationCacheDirectoryName == "SnapGlass")
            #expect(namespace.sessionsDirectoryName == ".SnapGlassSessions")
            #expect(namespace.picturesDirectoryName == "SnapGlass")
        }
    }

    @Test func isolatedNamespaceUsesFullBundleIdentifier() {
        let namespace = ProductPaths.storageNamespace(
            infoDictionary: [
                "CFBundleIdentifier": "com.example.variant.2",
                "IsolateLocalStorage": true,
            ],
            bundleIdentifier: "com.example.variant.2"
        )

        #expect(namespace.isIsolated)
        #expect(namespace.recordingsDirectoryName == "SnapGlass-com.example.variant.2")
        #expect(namespace.applicationSupportDirectoryName == "SnapGlass-com.example.variant.2")
        #expect(namespace.applicationCacheDirectoryName == "SnapGlass-com.example.variant.2")
        #expect(namespace.sessionsDirectoryName == ".SnapGlass-com.example.variant.2Sessions")
        #expect(namespace.picturesDirectoryName == "SnapGlass-com.example.variant.2")
    }

    @Test func isolatedSessionsDirectoryNameNeverExceedsPathComponentLimit() {
        let maxIdentifier = String(repeating: "a", count: 236)
        let atLimit = ProductPaths.storageNamespace(
            isolationEnabled: true,
            bundleIdentifier: maxIdentifier
        )
        #expect(atLimit.applicationSupportDirectoryName == "SnapGlass-\(maxIdentifier)")
        #expect(atLimit.sessionsDirectoryName.utf8.count == 255)

        let overLimit = ProductPaths.storageNamespace(
            isolationEnabled: true,
            bundleIdentifier: maxIdentifier + "a"
        )
        #expect(overLimit.applicationSupportDirectoryName.hasPrefix("SnapGlass-~h-"))
        #expect(overLimit.sessionsDirectoryName.utf8.count <= 255)
    }

    @Test func isolatedNamespaceNeverFallsBackForInvalidBundleIdentifiers() {
        let invalidIdentifiers: [String?] = [
            nil,
            "",
            ".",
            "..",
            "com.example/bad",
            "com.example/bad id",
            "com.example.\u{0}x",
            "../escape",
            String(repeating: "a", count: 300),
        ]

        for identifier in invalidIdentifiers {
            let namespace = ProductPaths.storageNamespace(
                isolationEnabled: true,
                bundleIdentifier: identifier
            )
            let name = namespace.applicationSupportDirectoryName

            #expect(namespace.isIsolated)
            #expect(name.hasPrefix("SnapGlass-"))
            #expect(name != "SnapGlass")
            #expect(!name.contains("/"))
            #expect(!name.contains("\u{0}"))
            #expect(name != "." && name != "..")
            #expect(name.utf8.count <= 255)
            #expect(
                URL(fileURLWithPath: "/Users/synthetic")
                    .appendingPathComponent(name)
                    .lastPathComponent == name
            )
            #expect(namespace.recordingsDirectoryName == name)
            #expect(namespace.applicationCacheDirectoryName == name)
            #expect(namespace.picturesDirectoryName == name)
            #expect(namespace.sessionsDirectoryName == ".\(name)Sessions")
            #expect(!namespace.sessionsDirectoryName.contains("/"))
            #expect(namespace.sessionsDirectoryName != ".SnapGlassSessions")
        }

        let slash = ProductPaths.storageNamespace(
            isolationEnabled: true,
            bundleIdentifier: "com.example/bad"
        )
        let underscore = ProductPaths.storageNamespace(
            isolationEnabled: true,
            bundleIdentifier: "com.example_bad"
        )
        let overlong = ProductPaths.storageNamespace(
            isolationEnabled: true,
            bundleIdentifier: String(repeating: "a", count: 300)
        )

        #expect(slash.applicationSupportDirectoryName == "SnapGlass-~com.example%2Fbad")
        #expect(underscore.applicationSupportDirectoryName == "SnapGlass-com.example_bad")
        #expect(slash.applicationSupportDirectoryName != underscore.applicationSupportDirectoryName)
        #expect(overlong.applicationSupportDirectoryName.hasPrefix("SnapGlass-~h-"))
        #expect(overlong.applicationSupportDirectoryName.utf8.count < 255)
    }

    @Test func appSupportDirectoryComposesLegacyAndIsolatedNames() {
        let base = URL(
            fileURLWithPath: "/Users/synthetic/Library/Application Support",
            isDirectory: true
        )
        let isolated = ProductPaths.storageNamespace(
            isolationEnabled: true,
            bundleIdentifier: "com.example.variant"
        )

        #expect(
            URL.appSupportDirectory(for: .legacy, baseDirectory: base)
                == base.appendingPathComponent("SnapGlass", isDirectory: true)
        )
        #expect(
            URL.appSupportDirectory(for: isolated, baseDirectory: base)
                == base.appendingPathComponent(
                    "SnapGlass-com.example.variant",
                    isDirectory: true
                )
        )
    }
}
