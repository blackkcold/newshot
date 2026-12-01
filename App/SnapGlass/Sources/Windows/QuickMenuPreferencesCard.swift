import AppKit
import Combine
import CoreGraphics
import KeyboardShortcuts
import SharedKit
import SwiftUI

/// Settings card for the fog quick menu.
///
/// The card owns the whole preference surface: enable flag, shortcut with its
/// conflict badge, action count, action order, the desktop-blur opt-in, and
/// reset. Every change is saved immediately so the menu bar entry and the global
/// hot key follow without a restart.
struct QuickMenuPreferencesCard: View {
    /// The card's working copy; changes are persisted by `onChange`.
    @State private var configuration = FogMenuPreferences.load()
    /// The current shortcut, read back from `KeyboardShortcuts`.
    @State private var shortcut: KeyboardShortcuts.Shortcut?
    /// Conflict detected for the current shortcut, if any.
    @State private var conflict: ShortcutConflict?
    /// The explicit desktop-blur opt-in, off by default.
    @State private var blursDesktop = FogMenuPreferences.isBackdropBlurEnabled()
    /// The stored fallback material, applied on the next opening.
    @State private var material = FogMenuPreferences.material()
    /// The stored overall size, applied on the next opening.
    @State private var size = FogMenuPreferences.size()
    /// The stored live-blur radius, applied on the next opening.
    @State private var blurRadius = FogMenuPreferences.blurRadius()

    /// Explains that the blur is composited live and no pixels are captured.
    private static let blurCaption: LocalizedStringKey =
        """
        The desktop behind the menu is blurred live by the system. \
        Nothing is captured, saved, or uploaded.
        """

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "circle.hexagongrid", title: "Quick Menu") {
                Button("Reset Quick Menu") {
                    reset()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Toggle("Enable Quick Menu", isOn: $configuration.isEnabled)

            PreferencesCardCaption(text: "Show a quick menu of actions at the pointer.")

            HStack(spacing: 12) {
                Label {
                    Text("Shortcut")
                        .font(.body)
                        .foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "command")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 18)
                }
                .frame(width: 200, alignment: .leading)

                Spacer(minLength: 0)

                KeyboardShortcuts.Recorder(
                    for: .fogQuickMenu,
                    onChange: { _ in
                        syncShortcutAndConflict()
                    }
                )
                .fixedSize()
            }

            shortcutStatus

            Divider()

            HStack(spacing: 12) {
                Label {
                    Text("Actions")
                        .font(.body)
                        .foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "circle.grid.3x3")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 18)
                }
                .frame(width: 200, alignment: .leading)

                Spacer(minLength: 0)

                Stepper(
                    "\(configuration.itemCount)",
                    value: $configuration.itemCount,
                    in: FogMenuConfiguration.minimumItemCount...FogMenuConfiguration.maximumItemCount
                )
                .fixedSize()
            }

            VStack(spacing: 0) {
                ForEach(Array(configuration.order.enumerated()), id: \.element) { index, action in
                    actionRow(action: action, index: index)
                    if index < configuration.order.count - 1 {
                        Divider()
                    }
                }
            }

            PreferencesCardCaption(
                text: "Unavailable actions keep their position and appear dimmed."
            )

            Divider()

            HStack(spacing: 12) {
                Label {
                    Text("Ring Size")
                        .font(.body)
                        .foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "circle.dashed")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 18)
                }
                .frame(width: 200, alignment: .leading)

                Spacer(minLength: 0)

                Picker("Ring Size", selection: sizeBinding) {
                    ForEach(FogMenuSize.allCases, id: \.self) { option in
                        Text(LocalizedStringKey(option.localizationKey)).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }

            PreferencesCardCaption(
                text: "The whole menu scales with the ring; small screens fit it automatically."
            )

            Divider()

            Toggle(
                "Blur the desktop behind the quick menu",
                isOn: $blursDesktop
            )
            .onChange(of: blursDesktop) { _ in
                applyBackdropBlurPreference()
            }

            PreferencesCardCaption(text: Self.blurCaption)

            HStack(spacing: 12) {
                Label {
                    Text("Blur Amount")
                        .font(.body)
                        .foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "camera.filters")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 18)
                }
                .frame(width: 200, alignment: .leading)

                Spacer(minLength: 0)

                Text("\(Int(blurRadius.rounded()))")
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)
            .opacity(blursDesktop ? 1 : 0.5)
            .accessibilityHidden(true)

            Slider(
                value: blurRadiusBinding,
                in: FogMenuPreferences.minimumBlurRadius...FogMenuPreferences.maximumBlurRadius,
                step: 1
            ) {
                Text("Blur Amount")
            }
            .labelsHidden()
            .disabled(!blursDesktop)

            PreferencesCardCaption(
                text: "Applies the next time the menu opens. Only the live blur is affected."
            )
            .opacity(blursDesktop ? 1 : 0.5)

            Divider()

            HStack(spacing: 12) {
                Label {
                    Text("Material")
                        .font(.body)
                        .foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "square.on.square")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 18)
                }
                .frame(width: 200, alignment: .leading)

                Spacer(minLength: 0)

                Picker("Material", selection: materialBinding) {
                    ForEach(FogMenuMaterial.allCases, id: \.self) { option in
                        Text(LocalizedStringKey(option.localizationKey)).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }

            PreferencesCardCaption(
                text: "Used when the live blur is off or unavailable."
            )
        }
        .onChange(of: configuration) { _ in
            persist()
        }
        .onAppear {
            syncShortcutAndConflict()
        }
    }

    // MARK: - Shortcut status

    /// Shows the conflict badge and explanation, or that no shortcut is set.
    @ViewBuilder
    private var shortcutStatus: some View {
        if shortcut == nil {
            PreferencesCardCaption(text: "No shortcut set.")
        } else if let badge = ShortcutConflictPresentation.badge(for: conflict) {
            HStack(spacing: 6) {
                Image(systemName: badge.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(badge.tint)
                Text(LocalizedStringKey(badge.labelKey))
                    .font(.caption)
                    .foregroundStyle(badge.tint)
                Spacer(minLength: 0)
            }

            if let message = ShortcutConflictPresentation.message(for: conflict) {
                Text(message.text)
                    .font(.caption)
                    .foregroundStyle(message.tint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Action rows

    /// One configurable action with reorder buttons.
    ///
    /// Hidden rows keep their buttons: a hidden action must still be movable into
    /// view, otherwise the order would be half-editable.
    ///
    /// - Parameters:
    ///   - action: The action shown in this row.
    ///   - index: Its position in the full order.
    /// - Returns: The row view.
    private func actionRow(action: FogMenuActionID, index: Int) -> some View {
        let isHidden = index >= configuration.itemCount

        return HStack(spacing: 10) {
            Image(systemName: action.systemImageName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 18)

            Text(LocalizedStringKey(action.localizationKey))
                .font(.body)
                .foregroundStyle(.primary)

            if isHidden {
                Text("Hidden")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.quaternary.opacity(0.4), in: Capsule())
            }

            Spacer(minLength: 0)

            Button {
                move(action, by: -1)
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .disabled(index == 0)
            .accessibilityLabel(Text(verbatim: moveLabel(for: action, upward: true)))

            Button {
                move(action, by: 1)
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .disabled(index == configuration.order.count - 1)
            .accessibilityLabel(Text(verbatim: moveLabel(for: action, upward: false)))
        }
        .padding(.vertical, 4)
        .opacity(isHidden ? 0.55 : 1)
    }

    // MARK: - Actions

    /// Moves an action by one slot, keeping every other action in place.
    ///
    /// - Parameters:
    ///   - action: The action to move.
    ///   - offset: `-1` up, `1` down.
    private func move(_ action: FogMenuActionID, by offset: Int) {
        guard let index = configuration.order.firstIndex(of: action) else { return }
        let target = index + offset
        guard configuration.order.indices.contains(target) else { return }
        configuration.order.swapAt(index, target)
    }

    /// Writes the working copy and re-applies the hot key registration.
    private func persist() {
        FogMenuPreferences.save(configuration)
        HotKeyManager.shared.refreshFogMenuRegistration()
    }

    /// Writes the size only for a user change, never for a Reset restore.
    private var sizeBinding: Binding<FogMenuSize> {
        Binding(
            get: { size },
            set: { newValue in
                size = newValue
                FogMenuPreferences.setSize(newValue)
            }
        )
    }

    /// Writes the blur radius only for a user change, never for a Reset restore.
    private var blurRadiusBinding: Binding<CGFloat> {
        Binding(
            get: { blurRadius },
            set: { newValue in
                blurRadius = newValue
                FogMenuPreferences.setBlurRadius(newValue)
            }
        )
    }

    /// Writes the material only for a user change, never for a Reset restore.
    private var materialBinding: Binding<FogMenuMaterial> {
        Binding(
            get: { material },
            set: { newValue in
                material = newValue
                FogMenuPreferences.setMaterial(newValue)
            }
        )
    }

    /// Stores the blur opt-in; the next opening reads it.
    ///
    /// Only this one boolean is written. The live backdrop needs no capture
    /// permission, so enabling it never raises a system prompt.
    private func applyBackdropBlurPreference() {
        FogMenuPreferences.setBackdropBlurEnabled(blursDesktop)
    }

    /// Re-reads the shortcut and re-probes it for conflicts.
    ///
    /// The probe temporarily releases the app's own registration, so it runs only
    /// on appearance and after a recording change, never on every redraw.
    private func syncShortcutAndConflict() {
        shortcut = KeyboardShortcuts.getShortcut(for: .fogQuickMenu)
        conflict = ShortcutConflictProbe.probe(shortcut, for: .fogQuickMenu)
        HotKeyManager.shared.refreshFogMenuRegistration()
    }

    /// Restores the default order, count, enable flag, and shortcut.
    private func reset() {
        FogMenuPreferences.reset()
        KeyboardShortcuts.reset(.fogQuickMenu)
        configuration = FogMenuPreferences.load()
        material = FogMenuPreferences.material()
        size = FogMenuPreferences.size()
        blurRadius = FogMenuPreferences.blurRadius()
        syncShortcutAndConflict()
    }

    /// VoiceOver label for a reorder button.
    ///
    /// - Parameters:
    ///   - action: The action being moved.
    ///   - upward: Whether the button moves the action up.
    /// - Returns: A localized sentence naming the action.
    private func moveLabel(for action: FogMenuActionID, upward: Bool) -> String {
        let name = AppLocalization.string(action.localizationKey)
        return AppLocalization.string(upward ? "Move %@ up" : "Move %@ down", name)
    }
}
