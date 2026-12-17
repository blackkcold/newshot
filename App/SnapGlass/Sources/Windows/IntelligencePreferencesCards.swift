import SharedKit
import SwiftUI

// The Intelligence page is one card per stage of the pipeline. Each card owns its
// own copy and its own switches, so a change to one stage never reshapes another.

/// One Intelligence switch, its caption, and why it may be unavailable.
///
/// The reason is shown as text, not only as a disabled control: a greyed switch
/// with no explanation is the most common complaint about permission pages.
struct IntelligenceFeatureRow: View {
    @ObservedObject var flow: FlowPreferences
    let feature: FlowFeature
    let title: LocalizedStringKey
    var caption: LocalizedStringKey?
    var reason: LocalizedStringKey?
    var isIndented = false
    var reduceMotion = false
    var onSet: ((Bool) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Group {
                if isAvailable {
                    toggle
                } else {
                    toggle.help(Text(reason ?? "Unavailable"))
                }
            }

            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let reason, !isAvailable {
                IntelligenceStatusLine(
                    systemImage: "lock",
                    text: reason,
                    tint: .secondary
                )
            }
        }
        .padding(.leading, isIndented ? 2 : 0)
        .animation(PreferencesMotion.state(reduceMotion), value: isAvailable)
    }

    private var toggle: some View {
        Toggle(isOn: binding) {
            Text(title)
        }
        .disabled(!isAvailable)
        .accessibilityHint(isAvailable ? Text(caption ?? "") : Text(reason ?? ""))
    }

    /// A requirement is satisfied only by its own switch, never by a child.
    ///
    /// A switch this build does not implement is never available, whatever its
    /// parents say, so no parent can cascade a placeholder into existence.
    private var isAvailable: Bool {
        guard feature.isOfferedInThisBuild else { return false }
        if feature.isCloud {
            return FlowCloudStatus.current.isAvailable
        }
        return feature.requirements.allSatisfy { flow.isOn($0) }
    }

    private var binding: Binding<Bool> {
        Binding(
            get: { flow.isOn(feature) },
            set: { newValue in
                if let onSet {
                    onSet(newValue)
                } else {
                    flow.set(feature, to: newValue)
                }
            }
        )
    }
}

/// A quiet marker for a card whose switch this build cannot honour.
///
/// It repeats what the disabled row says, in the place the eye lands first, so a
/// card is never read as "available, just off".
struct IntelligenceBuildBadge: View {
    var body: some View {
        Text("Not in this build")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.secondary.opacity(0.10), in: Capsule())
            .accessibilityLabel(Text("Not available in this build yet"))
    }
}

/// A small icon-and-sentence line used for facts and permission states.
struct IntelligenceStatusLine: View {
    let systemImage: String
    let text: LocalizedStringKey
    var tint: Color = .secondary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)

            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - How it works

/// The page's opening card: one picture, three promises, and the current count.
struct IntelligenceHowItWorksCard: View {
    @ObservedObject var flow: FlowPreferences
    let reduceMotion: Bool

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "lightbulb", title: "How It Works")

            PreferencesPreviewCard(
                controls: {
                    VStack(alignment: .leading, spacing: 8) {
                        PreferencesCardCaption(
                            text: """
                                NewShot reads only a capture you have already confirmed. Nothing on \
                                this page runs until you turn it on, and each switch is its own choice.
                                """
                        )

                        IntelligenceStatusLine(
                            systemImage: "switch.2",
                            text: activeSummary,
                            tint: isAnythingOn ? DS.Semantic.orbitAccent : .secondary
                        )

                        if let unavailableSummary {
                            IntelligenceStatusLine(
                                systemImage: "wrench.and.screwdriver",
                                text: unavailableSummary,
                                tint: .secondary
                            )
                        }

                        IntelligenceStatusLine(
                            systemImage: "laptopcomputer",
                            text: "Runs on this Mac",
                            tint: DS.Semantic.orbitAccent
                        )
                        IntelligenceStatusLine(
                            systemImage: "wifi.slash",
                            text: "Works without a network",
                            tint: DS.Semantic.orbitAccent
                        )
                        IntelligenceStatusLine(
                            systemImage: "hand.raised",
                            text: "Off until you choose it",
                            tint: DS.Semantic.orbitAccent
                        )
                    }
                },
                preview: {
                    IntelligencePreviewCard(reduceMotion: reduceMotion)
                }
            )
        }
    }

    private var isAnythingOn: Bool {
        offeredActiveCount > 0
    }

    /// Placeholders are never counted: "N of 12" would claim eleven real choices
    /// plus two that cannot be turned on at all.
    private var offeredActiveCount: Int {
        flow.activeFeatures.filter(\.isOfferedInThisBuild).count
    }

    private var offeredTotal: Int {
        FlowFeature.offeredInThisBuild.count
    }

    private var unavailableTotal: Int {
        FlowFeature.allCases.count - offeredTotal
    }

    private var activeSummary: LocalizedStringKey {
        isAnythingOn
            ? "\(offeredActiveCount) of \(offeredTotal) choices available in this build are on."
            : "Nothing is on yet."
    }

    private var unavailableSummary: LocalizedStringKey? {
        unavailableTotal > 0
            ? "\(unavailableTotal) choices are not available in this build yet."
            : nil
    }
}

// MARK: - Suggestions

/// One suggestion, offered only where the user already is.
struct IntelligenceSuggestionsCard: View {
    @ObservedObject var flow: FlowPreferences
    let reduceMotion: Bool

    @AppStorage(PreferenceKeys.flowSuggestionsIntroSeen)
    private var introSeen = PreferenceDefaults.flowSuggestionsIntroSeen

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "sparkles", title: "Suggestions") {
                IntelligenceBuildBadge()
            }

            IntelligenceFeatureRow(
                flow: flow,
                feature: .suggestions,
                title: "Suggest a next step after a capture",
                caption: """
                    For example, a table with a unit that does not add up is marked \
                    for review instead of being filled in for you.
                    """,
                reason: "Not available in this build yet — it has no local engine here.",
                reduceMotion: reduceMotion
            )

            if flow.suggestions, !introSeen {
                FeatureIntroCard(
                    title: "Suggestions stay on this Mac",
                    message: """
                        Only the capture you just confirmed is read — not other windows, \
                        your clipboard, or older screenshots. Nothing is uploaded.
                        """,
                    content: { EmptyView() },
                    onDismiss: {
                        withAnimation(PreferencesMotion.reveal(reduceMotion)) {
                            introSeen = true
                        }
                    }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            PreferencesCardCaption(
                text: """
                    A suggestion appears only in a surface you already opened. It never takes \
                    focus, moves the button under the pointer, or interrupts a drag.
                    """
            )
        }
        .animation(PreferencesMotion.reveal(reduceMotion), value: flow.suggestions)
    }
}

// MARK: - Lift

/// Temporary capture work, with its dependent choices under one rail.
struct IntelligenceLiftCard: View {
    @ObservedObject var flow: FlowPreferences
    let reduceMotion: Bool

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "rectangle.dashed", title: "Lift")

            IntelligenceFeatureRow(
                flow: flow,
                feature: .lift,
                title: "Lift a capture without saving it",
                caption: """
                    A lifted copy stays in memory and is gone when you close it or quit. \
                    It is never added to the library.
                    """,
                reduceMotion: reduceMotion
            )

            HStack(alignment: .top, spacing: 10) {
                Rectangle()
                    .fill(Color.secondary.opacity(0.20))
                    .frame(width: 1)
                    .padding(.leading, 6)

                VStack(alignment: .leading, spacing: 10) {
                    IntelligenceFeatureRow(
                        flow: flow,
                        feature: .reuse,
                        title: "Reuse the same area",
                        caption: "Offers the last confirmed area again on the same display.",
                        reason: "Turn on Lift first.",
                        isIndented: true,
                        reduceMotion: reduceMotion
                    )
                    IntelligenceFeatureRow(
                        flow: flow,
                        feature: .parts,
                        title: "Pick parts of an image",
                        caption: "Selects regions inside the capture you just confirmed.",
                        reason: "Turn on Lift first.",
                        isIndented: true,
                        reduceMotion: reduceMotion
                    )
                    IntelligenceFeatureRow(
                        flow: flow,
                        feature: .batch,
                        title: "Collect several captures in a group",
                        caption: "Keeps up to eight captures together until you finish with them.",
                        reason: "Turn on Lift first.",
                        isIndented: true,
                        reduceMotion: reduceMotion
                    )
                }
            }
            .opacity(flow.lift ? 1 : 0.62)
            .animation(PreferencesMotion.state(reduceMotion), value: flow.lift)

            PreferencesCardCaption(
                text: "Turning the first switch off also turns off the options below it."
            )
        }
        .animation(PreferencesMotion.reveal(reduceMotion), value: flow.lift)
    }
}

// MARK: - Titles

/// Naming new recordings without touching the files or the manual name field.
struct IntelligenceTitlesCard: View {
    @ObservedObject var flow: FlowPreferences
    let reduceMotion: Bool

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "textformat", title: "Titles")

            IntelligenceFeatureRow(
                flow: flow,
                feature: .autoTitle,
                title: "Name new recordings on this Mac",
                caption: """
                    Your own title always wins. Clearing a title keeps it empty instead of \
                    filling it again.
                    """,
                reduceMotion: reduceMotion
            )

            IntelligenceStatusLine(
                systemImage: flow.speech ? "waveform" : "text.viewfinder",
                text: flow.speech
                    ? "Uses speech and what is on the screen."
                    : "Speech is off, so titles use what is on the screen.",
                tint: flow.autoTitle ? DS.Semantic.orbitAccent : .secondary
            )
            .animation(PreferencesMotion.state(reduceMotion), value: flow.speech)

            PreferencesCardCaption(
                text: """
                    A title is a suggestion until you keep it. It never renames the file, \
                    the folder, or a name you typed yourself.
                    """
            )
        }
    }
}

// MARK: - Content search

/// The local index and the two signals it may keep.
struct IntelligenceSearchCard: View {
    @ObservedObject var flow: FlowPreferences
    @ObservedObject private var speech = SpeechRecognitionPermission.shared
    let reduceMotion: Bool

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "magnifyingglass", title: "Content Search")

            IntelligenceFeatureRow(
                flow: flow,
                feature: .localIndex,
                title: "Search inside this library",
                caption: """
                    Search stays on this Mac and never goes to the internet. Ordinary \
                    search keeps working exactly as it does today.
                    """,
                reduceMotion: reduceMotion
            )

            HStack(alignment: .top, spacing: 10) {
                Rectangle()
                    .fill(Color.secondary.opacity(0.20))
                    .frame(width: 1)
                    .padding(.leading, 6)

                VStack(alignment: .leading, spacing: 10) {
                    IntelligenceFeatureRow(
                        flow: flow,
                        feature: .searchableText,
                        title: "Keep searchable transcripts",
                        caption: "Stores the words and where they were said.",
                        reason: "Turn on search first.",
                        isIndented: true,
                        reduceMotion: reduceMotion
                    )
                    IntelligenceFeatureRow(
                        flow: flow,
                        feature: .visualIndex,
                        title: "Compare images by appearance",
                        caption: "Stores a small feature set, not the original image.",
                        reason: "Not available in this build yet — it produces no visual features.",
                        isIndented: true,
                        reduceMotion: reduceMotion
                    )
                }
            }
            .opacity(flow.localIndex ? 1 : 0.62)
            .animation(PreferencesMotion.state(reduceMotion), value: flow.localIndex)

            Divider()

            speechRow

            PreferencesCardCaption(
                text: """
                    Turning search off hides the text and features it produced. Your files, \
                    recordings, and titles are not changed.
                    """
            )
        }
        .animation(PreferencesMotion.reveal(reduceMotion), value: flow.localIndex)
    }

    private var speechRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: speechBinding) {
                Text("Use speech recognition on this Mac")
            }
            .accessibilityHint(Text("macOS asks for permission only when you turn this on."))

            Text("Also used for automatic titles when both are on.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if flow.speech || speech.access != .notDetermined {
                speechStatus
            }
        }
        .animation(PreferencesMotion.state(reduceMotion), value: speech.access)
        .animation(PreferencesMotion.reveal(reduceMotion), value: flow.speech)
    }

    @ViewBuilder private var speechStatus: some View {
        switch speech.access {
        case .allowed:
            IntelligenceStatusLine(
                systemImage: "checkmark.seal.fill",
                text: "Allowed in System Settings.",
                tint: .green
            )
        case .notDetermined:
            IntelligenceStatusLine(
                systemImage: "questionmark.circle",
                text: "macOS asks for permission the first time you turn this on."
            )
        case .denied, .restricted:
            VStack(alignment: .leading, spacing: 4) {
                IntelligenceStatusLine(
                    systemImage: "exclamationmark.triangle.fill",
                    text: "Not allowed in System Settings.",
                    tint: .orange
                )
                Button("Open System Settings") {
                    speech.openSystemSettings()
                }
                .controlSize(.small)
            }
        }
    }

    /// The system prompt is requested from this switch only, never on appear.
    private var speechBinding: Binding<Bool> {
        Binding(
            get: { flow.speech },
            set: { isOn in
                guard isOn else {
                    flow.set(.speech, to: false)
                    return
                }
                guard flow.set(.speech, to: true) else { return }
                Task { await SpeechRecognitionPermission.shared.requestIfNeeded() }
            }
        )
    }
}

// MARK: - Cloud

/// Cloud choices stay off and unpurchasable until a service is configured.
struct IntelligenceCloudCard: View {
    @ObservedObject var flow: FlowPreferences
    let reduceMotion: Bool

    private var isConfigured: Bool { FlowCloudStatus.current.isAvailable }

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "cloud", title: "Cloud")

            if !isConfigured {
                IntelligenceStatusLine(
                    systemImage: "cloud.slash",
                    text: "No cloud service is configured in this build.",
                    tint: .secondary
                )
            }

            IntelligenceFeatureRow(
                flow: flow,
                feature: .hostedText,
                title: "Send chosen evidence for cloud text",
                caption: "One request at a time, only for the evidence you select.",
                reason: "Needs a configured service and a subscription.",
                reduceMotion: reduceMotion
            )
            IntelligenceFeatureRow(
                flow: flow,
                feature: .hostedImage,
                title: "Send chosen evidence for cloud image analysis",
                caption: "Never runs as a background job or from a search.",
                reason: "Needs a configured service and a subscription.",
                reduceMotion: reduceMotion
            )

            PreferencesCardCaption(
                text: """
                    Everything that runs on this Mac keeps working without a service. \
                    Nothing is purchased or charged from this page.
                    """
            )
        }
    }
}

// MARK: - Where it runs

/// One glance at what stays local and what would need a service.
struct IntelligenceWhereItRunsCard: View {
    var body: some View {
        let cloudReady = FlowCloudStatus.current.isAvailable

        return PreferencesCard {
            PreferencesCardHeader(systemImage: "map", title: "Where It Runs")

            row(
                tint: .green,
                title: "Lift, reuse, titles, and content search",
                detail: "On this Mac"
            )
            row(
                tint: .secondary,
                title: "Suggestions and visual similarity",
                detail: "Not in this build yet"
            )
            row(
                tint: cloudReady ? Color(nsColor: .systemBlue) : Color.secondary,
                title: "Cloud text and image requests",
                detail: cloudReady ? "Only when you ask" : "Not available in this build"
            )

            PreferencesCardCaption(
                text: """
                    No usage data and no questions leave this Mac. Nothing on this page is \
                    counted, sampled, or shared for research.
                    """
            )
        }
    }

    private func row(tint: Color, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)

            Text(title)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Turn everything off

/// One action for "stop using this", without deleting anything the user owns.
struct IntelligenceTurnOffCard: View {
    @ObservedObject var flow: FlowPreferences

    private var hasAnyChoice: Bool {
        FlowFeature.allCases.contains { flow.isOn($0) }
    }

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "power", title: "Turn Off")

            Button("Turn all Intelligence features off") {
                flow.turnEverythingOff()
            }
            .disabled(!hasAnyChoice)

            PreferencesCardCaption(
                text: """
                    This only turns the choices off. Titles you wrote, files, and captures \
                    already saved stay where they are.
                    """
            )
        }
    }
}
