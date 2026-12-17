import SwiftUI

/// The Settings pages, in sidebar order.
///
/// The raw values are persisted window navigation identifiers (`history` is kept
/// even though the page reads "Library"), so renaming a case must never change
/// its raw value.
enum PreferencesSection: String, CaseIterable, Identifiable {
    case general
    case capture
    case shelf
    case recording
    case ocr
    case intelligence
    case shortcuts
    case history
    /// Hidden from the sidebar unless Developer Mode is on.
    case developer
    case aboutAndUpdates

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .capture: "Capture"
        case .shelf: "Screenshot Shelf"
        case .recording: "Recording Settings"
        case .ocr: "OCR"
        case .intelligence: "Intelligence"
        case .shortcuts: "Shortcuts"
        case .history: "Library"
        case .developer: "Developer"
        case .aboutAndUpdates: "About & Updates"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .capture: "camera.viewfinder"
        case .shelf: "rectangle.stack"
        case .recording: "record.circle"
        case .ocr: "text.viewfinder"
        case .intelligence: "sparkles"
        case .shortcuts: "keyboard"
        case .history: "books.vertical"
        case .developer: "hammer"
        case .aboutAndUpdates: "info.circle"
        }
    }

    /// How this page's glyph is coloured in the sidebar and the page header.
    ///
    /// Every other page keeps a quiet system colour; Intelligence is the one page
    /// whose identity is carried by a gradient, because it is the only page whose
    /// switches change what the app is allowed to do.
    var iconStyle: PreferencesIconStyle {
        switch self {
        case .general: .tint(Color(nsColor: .systemGray))
        case .capture: .tint(Color(nsColor: .systemBlue))
        case .shelf: .tint(Color(nsColor: .systemPurple))
        case .recording: .tint(Color(nsColor: .systemRed))
        case .ocr: .tint(Color(nsColor: .systemGreen))
        case .intelligence: .gradient(DS.Semantic.orbitAccent, Color(nsColor: .systemTeal))
        case .shortcuts: .tint(Color(nsColor: .systemIndigo))
        case .history: .tint(Color(nsColor: .systemOrange))
        case .developer: .tint(Color(nsColor: .systemBrown))
        case .aboutAndUpdates: .tint(Color(nsColor: .systemCyan))
        }
    }
}

/// The two ways a sidebar glyph is painted.
///
/// A system colour adapts to light and dark appearance on its own, which is what
/// every page except Intelligence needs. Intelligence gets a two-stop gradient so
/// the page that asks for new permissions is recognisable at a glance.
enum PreferencesIconStyle {
    /// One appearance-aware system colour.
    case tint(Color)
    /// A gradient drawn through the glyph.
    case gradient(Color, Color)
}

struct PreferencesSidebarHeader: View {
    var collapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        Group {
            if collapsed {
                Button(action: onToggle) {
                    logoView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Expand sidebar")
                .accessibilityLabel(Text("Expand sidebar"))
            } else {
                HStack(spacing: 10) {
                    logoView

                    VStack(alignment: .leading, spacing: 1) {
                        Text("NewShot")
                            .font(.headline)
                        Text("Settings")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)

                    Button(action: onToggle) {
                        Image(systemName: "sidebar.left")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help("Collapse sidebar")
                }
            }
        }
        .padding(.horizontal, collapsed ? 0 : 12)
        .padding(.vertical, 12)
    }

    private var logoView: some View {
        AppIdentityMark(size: 30)
            .frame(width: 32, height: 32)
    }
}

/// A single, always-visible page title. It stays in the content column so the
/// current page is identifiable even when the sidebar is collapsed.
struct PreferencesPageHeader: View {
    let section: PreferencesSection

    var body: some View {
        HStack(spacing: 10) {
            sectionGlyph
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)

            Text(section.title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .zIndex(1)
    }

    /// The same palette the sidebar uses, so a page keeps one identity across the
    /// window instead of switching colour when it becomes the selected row.
    @ViewBuilder private var sectionGlyph: some View {
        switch section.iconStyle {
        case let .tint(color):
            Image(systemName: section.systemImage)
                .font(.system(size: 17, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(color, color.opacity(0.5))
        case let .gradient(first, second):
            Image(systemName: section.systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [first, second],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
    }
}
