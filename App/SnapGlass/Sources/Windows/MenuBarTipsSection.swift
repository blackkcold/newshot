import SwiftUI

/// The permanent guide row inside the menu-bar Help submenu.
///
/// The rotating tip row that used to live here was removed by user request: it
/// duplicated an action name while being disabled, so it read as a broken command
/// rather than a hint. Tips still appear in the coach panel; the menu keeps only
/// this row, which re-opens the guide without resetting the completion marker.
struct MenuBarTipsSection: View {
    /// Called when the user asks for the guide again.
    let onShowGuide: () -> Void

    var body: some View {
        Button(LocalizedStringKey("Show the welcome guide again")) {
            onShowGuide()
        }
    }
}
