import SwiftUI

/// One motion vocabulary for the whole Settings window.
///
/// Settings used to animate each control with its own duration and curve, so two
/// neighbouring changes rarely finished together. Every animated change here comes
/// from this table instead: short state feedback, a slightly longer reveal for rows
/// that appear under a switch, and a page swap that keeps the same rhythm.
///
/// Every entry returns `nil` when the system asks for reduced motion, so the views
/// can pass the value straight to `withAnimation` or `.animation(_:value:)` and the
/// change simply lands without travel.
enum PreferencesMotion {
    /// Press and selection feedback.
    static func state(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.16)
    }

    /// A row that appears because a switch above it changed.
    static func reveal(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88)
    }

    /// Switching pages in the sidebar.
    static func page(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.2)
    }

    /// A one-shot demonstration; callers keep their own run token.
    static func demo(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.26)
    }

    /// The page swap itself: the outgoing page only fades, the incoming one also
    /// settles 8 pt into place. With reduced motion both are a plain cut.
    static func pageTransition(_ reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .identity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 8)),
            removal: .opacity
        )
    }
}
