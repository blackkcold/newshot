import Foundation

/// Pure visibility rule for the screenshot editor's inspector. Kept in a
/// standalone file so the CLI can verify the exact rule the view uses.
enum EditorInspectorRule {
    static func shouldShow(
        isPinned: Bool,
        hasSelectedNode: Bool,
        isSelectTool: Bool,
        isEnteringText: Bool
    ) -> Bool {
        isPinned || hasSelectedNode || !isSelectTool || isEnteringText
    }
}
