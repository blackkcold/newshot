import SwiftUI

enum PreferencesSection: String, CaseIterable, Identifiable {
    case general
    case appearance
    case capture
    case recording
    case ocr
    case shortcuts
    case history
    case aboutAndUpdates

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .capture: "Capture"
        case .recording: "Recording Settings"
        case .ocr: "OCR"
        case .shortcuts: "Shortcuts"
        case .history: "History"
        case .aboutAndUpdates: "About & Updates"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "circle.lefthalf.filled"
        case .capture: "camera.viewfinder"
        case .recording: "record.circle"
        case .ocr: "text.viewfinder"
        case .shortcuts: "keyboard"
        case .history: "clock.arrow.circlepath"
        case .aboutAndUpdates: "info.circle"
        }
    }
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
                        Text("SnapGlass")
                            .font(.headline)
                        Text("Preferences")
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

struct PreferencesSidebarLabel: View {
    let section: PreferencesSection
    var isSelected: Bool
    var collapsed: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: section.systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isSelected ? DS.Semantic.orbitAccent : Color.secondary)
                .frame(width: 26, height: 26)
                .background(
                    isSelected
                        ? DS.Semantic.orbitAccent.opacity(0.12)
                        : DS.Semantic.orbitAccent.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 7)
                )

            if !collapsed {
                Text(section.title)
                    .lineLimit(1)
                    .font(.body)

                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

/// A single, always-visible page title. It stays in the content column so the
/// current page is identifiable even when the sidebar is collapsed.
struct PreferencesPageHeader: View {
    let section: PreferencesSection

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: section.systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.secondary)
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
}
