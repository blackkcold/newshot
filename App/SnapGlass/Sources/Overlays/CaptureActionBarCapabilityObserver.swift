import Combine
import Foundation
import PlusAPI

/// Keeps the capture action bar's table-action lock metadata in sync with the
/// public capability registry while the bar is visible.
@MainActor
final class CaptureActionBarCapabilityObserver {
    private var cancellable: AnyCancellable?

    init(onChange: @escaping @MainActor () -> Void) {
        cancellable = PlusCapabilityRegistry.shared.objectWillChange.sink { _ in
            Task { @MainActor in onChange() }
        }
    }
}
