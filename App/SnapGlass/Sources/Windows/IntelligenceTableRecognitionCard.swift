import OCRCore
import PlusAPI
import SharedKit
import SwiftUI

// MARK: - Table recognition engine

struct IntelligenceTableRecognitionCard: View {
    let reduceMotion: Bool
    @ObservedObject private var capability: PlusCapabilityRegistry
    @AppStorage(PreferenceKeys.tableRecognitionEngine)
    private var engineRawValue = PreferenceDefaults.tableRecognitionEngine

    init(
        reduceMotion: Bool,
        registry: PlusCapabilityRegistry = .shared
    ) {
        self.reduceMotion = reduceMotion
        _capability = ObservedObject(wrappedValue: registry)
    }

    var body: some View {
        let status = capability.status(for: .tableAutomation)
        let settingsStatus = TableAutomationSettingsStatus.resolve(status: status)
        let authorized = status.state == .authorized
        let choices = TableRecognitionPreferences.catalog().choices()
        let selected = TableEnginePreferenceGate.sanitizedSelection(
            engineRawValue,
            choices: choices
        )
        PreferencesCard {
            PreferencesCardHeader(systemImage: "tablecells", title: "Table Recognition")

            PreferencesPreviewCard(
                controls: {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker(
                            "Table recognition engine",
                            selection: binding(for: choices, authorized: authorized)
                        ) {
                            ForEach(choices) { choice in
                                Text(title(for: choice)).tag(choice.rawValue)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .disabled(!authorized)
                        .accessibilityLabel(Text("Table recognition engine"))
                        .accessibilityHint(
                            Text(
                                authorized
                                    ? "Choose the local table recognition engine"
                                    : "Table recognition is locked"
                            )
                        )

                        if authorized {
                            Text(caption(for: selected))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            PreferencesCardCaption(
                                text: "Table recognition runs entirely on this Mac."
                            )
                            if case .authorizedOfflineGrace = settingsStatus {
                                TimelineView(.periodic(from: .now, by: 60)) { context in
                                    let current = capability.status(for: .tableAutomation)
                                    if case .authorizedOfflineGrace(let remaining) =
                                        TableAutomationSettingsStatus.resolve(status: current, now: context.date)
                                    {
                                        offlineNotice(remaining)
                                    }
                                }
                            }
                        } else {
                            lockedState(status, settingsStatus: settingsStatus)
                            PreferencesCardCaption(
                                text: "Other local features continue to work normally."
                            )
                        }
                    }
                },
                preview: {
                    IntelligenceFeatureIllustration(kind: .tableRecognition)
                }
            )
        }
        .onAppear {
            reconcilePreference(choices: choices, authorized: authorized)
        }
        .onChange(of: capability.status(for: .tableAutomation)) { newStatus in
            guard newStatus.state == .authorized else { return }
            reconcilePreference(choices: choices, authorized: true)
        }
        .animation(PreferencesMotion.reveal(reduceMotion), value: selected)
    }

    private func lockedState(
        _ status: PlusCapabilityStatus,
        settingsStatus: TableAutomationSettingsStatus
    ) -> some View {
        statusNotice(
            systemImage: "lock.fill",
            message: lockedMessage(for: status, settingsStatus: settingsStatus)
        )
    }

    private func offlineNotice(_ remaining: TableAutomationRemaining) -> some View {
        statusNotice(systemImage: "clock", message: offlineMessage(for: remaining))
    }

    private func statusNotice(systemImage: String, message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(verbatim: message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text(verbatim: message))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: DS.Corner.c8))
        .accessibilityElement(children: .combine)
    }

    private func lockedMessage(
        for status: PlusCapabilityStatus,
        settingsStatus: TableAutomationSettingsStatus
    ) -> String {
        if let providerMessage = status.providerMessage, !providerMessage.isEmpty {
            return providerMessage
        }
        if case .lockedOfflineExpired = settingsStatus {
            return AppLocalization.string(
                "The offline grace period has ended. Reconnect to restore table automation."
            )
        }
        if case .lockedOffline = settingsStatus {
            return AppLocalization.string(
                "Table automation is offline and currently locked. Reconnect to verify your subscription."
            )
        }
        return AppLocalization.string(TableAutomationCopy.lockedMessageKey(for: status))
    }

    private func offlineMessage(for remaining: TableAutomationRemaining) -> String {
        switch remaining {
        case .unknown:
            return AppLocalization.string(
                "Table automation is offline. Reconnect to verify your subscription."
            )
        case .expired:
            return AppLocalization.string(
                "Offline grace period ends now. Reconnect to keep table automation available."
            )
        case .lessThanMinute:
            return AppLocalization.string(
                "Offline grace remaining: %@",
                AppLocalization.string("less than a minute")
            )
        case .duration(let components):
            let duration =
                components
                .map { component -> String in
                    switch component {
                    case .days(let value):
                        return AppLocalization.string("%d days", value)
                    case .hours(let value):
                        return AppLocalization.string("%d hours", value)
                    case .minutes(let value):
                        return AppLocalization.string("%d minutes", value)
                    }
                }
                .joined(separator: " ")
            return AppLocalization.string("Offline grace remaining: %@", duration)
        }
    }

    private func reconcilePreference(choices: [TableEngineChoice], authorized: Bool) {
        guard
            let value = TableEnginePreferenceGate.reconciledValue(
                engineRawValue: engineRawValue,
                choices: choices,
                authorized: authorized
            )
        else { return }
        engineRawValue = value
    }

    private func binding(for choices: [TableEngineChoice], authorized: Bool) -> Binding<String> {
        Binding(
            get: {
                TableEnginePreferenceGate.sanitizedSelection(engineRawValue, choices: choices)
            },
            set: { newValue in
                guard
                    let value = TableEnginePreferenceGate.acceptedSelection(
                        newValue,
                        choices: choices,
                        authorized: authorized
                    )
                else { return }
                engineRawValue = value
            }
        )
    }

    private func title(for choice: TableEngineChoice) -> LocalizedStringKey {
        switch choice.kind {
        case .automatic:
            return "Automatic (Recommended)"
        case .macDocument:
            return "macOS Document API"
        case .ruledGrid:
            return "Line Grid"
        case .offlineModel:
            if let displayName = choice.displayName, !displayName.isEmpty {
                return LocalizedStringKey(displayName)
            }
            return "Offline Model"
        }
    }

    private func caption(for rawValue: String) -> LocalizedStringKey {
        switch rawValue {
        case TableStructureEngineID.macDocument.rawValue:
            return "Uses Apple Vision document table recognition on this Mac (macOS 26 or later)."
        case TableStructureEngineID.ruledGrid.rawValue:
            return "Uses local grid detection and on-device text recognition. No network is used."
        case let value where value.hasPrefix(TableStructureEngineID.offlineModel.rawValue + ":"):
            return "Runs the installed offline table model on this Mac. No network is used."
        default:
            return LocalizedStringKey(
                "Uses the local grid engine for ruled tables, then the macOS document API "
                    + "and text layout fallbacks. Everything stays on this Mac."
            )
        }
    }
}
