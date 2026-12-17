import AppKit
import SwiftUI

/// Host for the sibling review board.
///
/// The board reads the group's current images only. When a source is revoked, or the group ends,
/// the workspace closes this surface instead of showing a stale or substituted picture.
///
/// `onEnd` is the board's own destructive exit: the board asks for confirmation and shows what
/// clearing means, then calls back so the workspace can drop the group without asking twice.
struct LiftBoardRootView: View {
    let images: [CGImage]
    let onClose: () -> Void
    let onEnd: () -> Void

    var body: some View {
        ReviewBoard(images: images, onClose: onClose, onEnd: onEnd)
            // A group change while the board is open rebuilds the model instead of leaving the
            // previous member set under the new count.
            .id(images.count)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// Host for the sibling part picker.
///
/// The picker opens directly in the mode the user chose: 主体 lands on subject selection, 局部
/// lands on multi-block selection. There is no intermediate "original" screen to confirm, and the
/// card keeps its original until the picker returns one confirmed output.
///
/// The title and the Cancel button belong to `PartPicker`; this host must not duplicate them.
struct LiftPickerRootView: View {
    let image: CGImage
    let kind: LiftContentKind
    let onOutput: (CGImage) -> Void
    let onCancel: () -> Void

    var body: some View {
        PartPicker(
            image: image,
            onOutput: onOutput,
            onCancel: onCancel,
            initialMode: initialMode
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// `.subject` goes straight to foreground segmentation, `.region` straight to multi-block
    /// selection. Other kinds never open this picker.
    private var initialMode: PartPickerModel.Mode {
        switch kind {
        case .subject: .subject
        case .region: .blocks
        case .original, .text: .original
        }
    }
}
