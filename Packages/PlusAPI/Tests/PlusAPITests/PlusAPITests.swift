import Combine
import SwiftUI
import Testing

@testable import PlusAPI

@MainActor
private final class FakeExtension: PlusExtension {
    private(set) var installCount = 0

    func install() {
        installCount += 1
    }
}

@MainActor
struct PlusAPITests {
    @Test func serviceSnapshotDefaultsToNotConfigured() {
        let snapshot = PlusServiceSnapshot.notConfigured
        #expect(!snapshot.isConfigured)
        #expect(!snapshot.canCharge)
        #expect(!snapshot.isAvailable)

        let configured = PlusServiceSnapshot(isConfigured: true, canCharge: true)
        #expect(configured.isAvailable)
        #expect(configured.canCharge)
    }

    @Test func planHostStartsEmptyAndInstallsBuilder() {
        FlowPlanHost.remove()
        #expect(!FlowPlanHost.isAvailable)

        var built = false
        FlowPlanHost.install {
            built = true
            return AnyView(EmptyView())
        }
        #expect(FlowPlanHost.isAvailable)
        let builder = FlowPlanHost.builder
        #expect(builder != nil)
        _ = builder?()
        #expect(built)
        FlowPlanHost.remove()
        #expect(!FlowPlanHost.isAvailable)
    }

    @Test func compareRegistryStartsEmptyAndInstallsOneEntry() {
        let registry = PlusCompareRegistry()
        #expect(registry.entry == nil)

        registry.install(
            PlusCompareEntry(isAvailable: { true }, makeSheet: { _, _ in AnyView(EmptyView()) })
        )
        #expect(registry.entry?.isAvailable() == true)
        registry.install(nil)
        #expect(registry.entry == nil)
    }

    @Test func lifecycleEventNamesAreStable() {
        #expect(PlusAppEvents.didFinishLaunching.rawValue == "com.snapglass.plus.didFinishLaunching")
        #expect(PlusAppEvents.didBecomeActive.rawValue == "com.snapglass.plus.didBecomeActive")
        #expect(PlusAppEvents.didOpenURL.rawValue == "com.snapglass.plus.didOpenURL")
        #expect(PlusAppEvents.urlKey == "url")
    }

    @Test func compareRegistryRefreshPublishesChange() {
        let registry = PlusCompareRegistry()
        var changes = 0
        let cancellable = registry.objectWillChange.sink { changes += 1 }
        registry.refreshAvailability()
        #expect(changes == 1)
        withExtendedLifetime(cancellable) {}
    }

    @Test func extensionRegistryInstallsRegisteredExtensionsInOrder() {
        PlusExtensionRegistry.resetForTesting()
        #expect(PlusExtensionRegistry.installedCountForTesting == 0)

        let first = FakeExtension()
        var order: [String] = []
        PlusExtensionRegistry.register {
            order.append("first")
            return first
        }
        PlusExtensionRegistry.register {
            order.append("second")
            return FakeExtension()
        }
        PlusExtensionRegistry.installAll()
        #expect(order == ["first", "second"])
        #expect(first.installCount == 1)
        #expect(PlusExtensionRegistry.installedCountForTesting == 2)

        // Installing an empty public registry is a no-op, not a failure.
        PlusExtensionRegistry.installAll()
        #expect(PlusExtensionRegistry.installedCountForTesting == 2)
        PlusExtensionRegistry.resetForTesting()
    }
}
