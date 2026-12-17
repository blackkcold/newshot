import AppKit
import SwiftUI
import Testing

@MainActor
struct TransientSurfaceRegistryTests {
    private func makeWindow(visible: Bool) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: CGRect(x: -4000, y: -4000, width: 120, height: 80),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        if visible {
            window.orderFrontRegardless()
            #expect(window.isVisible)
        }
        return window
    }

    @Test func confirmedCaptureIsNotBlockedByPressedMouseButton() throws {
        let registry = TransientSurfaceRegistry(isPointerPressed: { true })
        let window = makeWindow(visible: true)
        defer {
            registry.unregister(window)
            window.close()
        }
        registry.register(window)

        let suspension = try #require(
            registry.suspend(isNativeDragActive: false, requiresIdlePointer: false)
        )

        #expect(!window.isVisible)
        #expect(registry.verifyAllHidden())
        registry.resume(suspension)
        #expect(window.isVisible)
    }

    @Test func backgroundPreviewWaitsForIdlePointerWithoutHidingSurfaces() {
        let registry = TransientSurfaceRegistry(isPointerPressed: { true })
        let window = makeWindow(visible: true)
        defer {
            registry.unregister(window)
            window.close()
        }
        registry.register(window)

        #expect(
            registry.suspend(isNativeDragActive: false, requiresIdlePointer: true) == nil
        )
        #expect(window.isVisible)
        #expect(!registry.isSuspended)
        #expect(registry.registeredSurfaceCount == 1)
    }

    @Test func nativeDragDefersWithoutHidingTheSourceWindow() {
        let registry = TransientSurfaceRegistry(isPointerPressed: { false })
        let window = makeWindow(visible: true)
        defer {
            registry.unregister(window)
            window.close()
        }
        registry.register(window)

        #expect(
            registry.suspend(isNativeDragActive: true, requiresIdlePointer: false) == nil
        )
        #expect(window.isVisible)
        #expect(!registry.isSuspended)
    }

    @Test func nestedSuspensionsRestoreOnlyAfterLastResume() throws {
        let registry = TransientSurfaceRegistry(isPointerPressed: { false })
        let window = makeWindow(visible: true)
        defer {
            registry.unregister(window)
            window.close()
        }
        registry.register(window)

        let first = try #require(
            registry.suspend(isNativeDragActive: false, requiresIdlePointer: false)
        )
        #expect(!window.isVisible)
        let second = try #require(
            registry.suspend(isNativeDragActive: false, requiresIdlePointer: false)
        )
        #expect(!window.isVisible)

        registry.resume(first)
        #expect(registry.isSuspended)
        #expect(!window.isVisible)

        registry.resume(second)
        #expect(!registry.isSuspended)
        #expect(window.isVisible)
    }

    @Test func ownerManagedSurfaceIsNotRestoredByTheRegistry() throws {
        let registry = TransientSurfaceRegistry(isPointerPressed: { false })
        let window = makeWindow(visible: true)
        defer {
            registry.unregister(window)
            window.close()
        }
        registry.register(window, privacy: .neverShared, restoresOnResume: false)

        let suspension = try #require(
            registry.suspend(isNativeDragActive: false, requiresIdlePointer: false)
        )
        #expect(!window.isVisible)
        registry.resume(suspension)
        #expect(!window.isVisible)
    }

    @Test func neverSharedPrivacyIsNotRelaxedByEnforcePrivacy() {
        let registry = TransientSurfaceRegistry(isPointerPressed: { false })
        let window = makeWindow(visible: false)
        defer {
            registry.unregister(window)
            window.close()
        }
        registry.register(window, privacy: .neverShared)
        window.sharingType = .readOnly

        registry.enforcePrivacy()

        #expect(window.sharingType == .none)
    }

    @Test func liftPanelPresenterRegistersAndUnregistersItsSurface() {
        let initialCount = TransientSurfaceRegistry.shared.registeredSurfaceCount
        let presenter = LiftPanelPresenter<Text>()
        presenter.present(
            root: Text("Synthetic surface"),
            frame: CGRect(x: -4000, y: -4000, width: 120, height: 80),
            acceptsKeyboard: false,
            reduceMotion: true
        )
        #expect(TransientSurfaceRegistry.shared.registeredSurfaceCount == initialCount + 1)
        presenter.close()
        #expect(TransientSurfaceRegistry.shared.registeredSurfaceCount == initialCount)
    }
}
