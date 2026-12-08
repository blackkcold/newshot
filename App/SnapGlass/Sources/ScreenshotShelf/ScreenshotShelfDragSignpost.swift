import os

/// Signposts for the shelf's drag path.
///
/// The drag has three costs that are easy to confuse: the local ghost update, the native
/// hand-off, and the artifact preparation. Recording a trace with
///
///     log stream --predicate 'subsystem == "com.snapglass.app" AND category == "ShelfDrag"'
///
/// or Instruments' "Points of Interest" instrument separates them. Signposts are free when no
/// recording is active.
enum ScreenshotShelfDragSignpost {
    static let signposter = OSSignposter(
        subsystem: "com.snapglass.app",
        category: "ShelfDrag"
    )

    static func begin(_ name: StaticString) -> OSSignpostIntervalState {
        signposter.beginInterval(name, id: signposter.makeSignpostID())
    }

    static func end(_ name: StaticString, _ state: OSSignpostIntervalState) {
        signposter.endInterval(name, state)
    }

    static func emit(_ name: StaticString) {
        signposter.emitEvent(name)
    }
}
