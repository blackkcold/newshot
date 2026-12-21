import OCRCore
import SharedKit
import SwiftUI

// The capture enhancement page is grouped by what the user gains. Every card
// keeps its controls on the left and one concrete picture of the result on the
// right, so an unfamiliar switch never has to be imagined from prose alone.

/// One enhancement switch, its short caption, and the reason it is unavailable.
struct IntelligenceFeatureRow: View {
    @ObservedObject var flow: FlowPreferences
    let feature: FlowFeature
    let title: LocalizedStringKey
    var caption: LocalizedStringKey?
    var systemImage: String?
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
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
        .disabled(!isAvailable)
        .accessibilityHint(isAvailable ? Text(caption ?? "") : Text(reason ?? ""))
    }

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

struct IntelligenceBuildBadge: View {
    var body: some View {
        Text("Test")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.secondary.opacity(0.10), in: Capsule())
            .accessibilityLabel(Text("Not available in this build yet"))
    }
}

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

/// A small native drawing for each card. Shapes stay crisp in light/dark mode,
/// scale with the preview frame, and never depend on bitmap assets.
struct IntelligenceFeatureIllustration: View {
    enum Kind {
        case temporaryLift
        case recordingNames
        case speech
        case librarySearch
        case quickActions
        case tableRecognition
        case cloud
        case experiment
    }

    let kind: Kind

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))

            switch kind {
            case .temporaryLift:
                temporaryLift
            case .recordingNames:
                recordingNames
            case .speech:
                speech
            case .librarySearch:
                librarySearch
            case .quickActions:
                quickActions
            case .tableRecognition:
                tableRecognition
            case .cloud:
                cloud
            case .experiment:
                experiment
            }
        }
        .frame(width: 260, height: 160)
        .clipped()
        .accessibilityHidden(true)
    }

    private var accent: Color { DS.Semantic.orbitAccent }

    private var temporaryLift: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(
                    accent,
                    style: StrokeStyle(lineWidth: 1.4, dash: [4, 3])
                )
                .frame(width: 104, height: 62)
                .offset(x: -40, y: -20)

            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.08))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                }
                .frame(width: 98, height: 58)
                .offset(x: 28, y: 14)

            Image(systemName: "arrow.up.right.square")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accent)
                .offset(x: 60, y: -18)

            Image(systemName: "xmark.circle")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
                .offset(x: 72, y: 24)
        }
    }

    private var recordingNames: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 72, height: 46)
                    .overlay {
                        Image(systemName: "waveform")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(accent)
                    }
                VStack(alignment: .leading, spacing: 5) {
                    Capsule().fill(Color.primary.opacity(0.22)).frame(width: 68, height: 5)
                    Capsule().fill(Color.primary.opacity(0.12)).frame(width: 46, height: 5)
                    HStack(spacing: 4) {
                        Image(systemName: "tag")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(accent)
                        Capsule().fill(accent.opacity(0.24)).frame(width: 44, height: 6)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 4)
                    .background(accent.opacity(0.12), in: Capsule())
                }
            }
            Text("Auto-named")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var speech: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 4) {
                ForEach([8, 18, 28, 14, 24, 12, 20, 9], id: \.self) { height in
                    Capsule()
                        .fill(accent.opacity(0.75))
                        .frame(width: 4, height: CGFloat(height))
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 4) {
                    Capsule().fill(Color.primary.opacity(0.22)).frame(width: 80, height: 5)
                    Capsule().fill(Color.primary.opacity(0.12)).frame(width: 58, height: 5)
                }
            }
        }
    }

    private var librarySearch: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(accent)
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .frame(width: 134, height: 24)
                    .overlay {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                    }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(0..<3, id: \.self) { index in
                    HStack(spacing: 6) {
                        Image(systemName: index == 1 ? "text.magnifyingglass" : "doc.text")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(index == 1 ? accent : .secondary)
                        Capsule()
                            .fill(index == 1 ? accent.opacity(0.35) : Color.primary.opacity(0.12))
                            .frame(width: index == 1 ? 112 : 86, height: 5)
                    }
                }
            }
            .padding(10)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
        }
    }

    private var quickActions: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "viewfinder")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                Capsule().fill(Color.primary.opacity(0.18)).frame(width: 66, height: 5)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(width: 184, height: 28)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 6) {
                previewChip("tablecells", title: "Table")
                previewChip("qrcode", title: "QR")
                previewChip("link", title: "Link")
            }
        }
    }

    private func previewChip(_ symbol: String, title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
            Text(title)
                .font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(accent)
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(accent.opacity(0.12), in: Capsule())
        .overlay {
            Capsule().strokeBorder(accent.opacity(0.35), lineWidth: 0.6)
        }
    }

    private var tableRecognition: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                previewChip("tablecells", title: "Table")
                previewChip("lock.shield", title: "On-device")
            }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { row in
                        HStack(spacing: 0) {
                            Rectangle()
                                .fill(accent.opacity(0.16))
                                .frame(width: 44, height: 15)
                            ForEach(0..<2, id: \.self) { column in
                                Rectangle()
                                    .fill(row == 1 && column == 0 ? accent.opacity(0.24) : Color.clear)
                                    .frame(width: 50, height: 15)
                            }
                        }
                        .overlay {
                            Rectangle()
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                        }
                    }
                }
                .padding(5)
            }
            .frame(width: 154, height: 60)
        }
    }

    private var cloud: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "cloud")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(accent)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                VStack(spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "text.alignleft")
                        Text("Text")
                    }
                    HStack(spacing: 5) {
                        Image(systemName: "photo")
                        Text("Image")
                    }
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            }
            HStack(spacing: 5) {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(accent)
                Capsule().fill(Color.primary.opacity(0.18)).frame(width: 80, height: 5)
                Capsule().fill(accent.opacity(0.24)).frame(width: 50, height: 5)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color.primary.opacity(0.04), in: Capsule())
        }
    }

    private var experiment: some View {
        VStack(spacing: 10) {
            Image(systemName: "flask")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(.secondary)
            Capsule().fill(Color.primary.opacity(0.14)).frame(width: 86, height: 5)
            Capsule().fill(Color.primary.opacity(0.08)).frame(width: 58, height: 5)
        }
        .padding(20)
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
    }
}

// MARK: - Temporary lift

struct IntelligenceLiftCard: View {
    @ObservedObject var flow: FlowPreferences
    let reduceMotion: Bool

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "rectangle.dashed", title: "Temporary Lift")

            PreferencesPreviewCard(
                controls: {
                    VStack(alignment: .leading, spacing: 10) {
                        IntelligenceFeatureRow(
                            flow: flow,
                            feature: .lift,
                            title: "Enable temporary lift",
                            caption: "Captures stay in a temporary card and are not saved after closing.",
                            systemImage: "rectangle.dashed",
                            reduceMotion: reduceMotion
                        )

                        VStack(alignment: .leading, spacing: 10) {
                            IntelligenceFeatureRow(
                                flow: flow,
                                feature: .reuse,
                                title: "Reuse last selection",
                                caption: "Use the same selection area as last time.",
                                systemImage: "rectangle.dashed.and.paperclip",
                                reason: "Turn on Temporary Lift first.",
                                isIndented: true,
                                reduceMotion: reduceMotion
                            )
                            IntelligenceFeatureRow(
                                flow: flow,
                                feature: .parts,
                                title: "Pick parts",
                                caption: "Take only part of a capture.",
                                systemImage: "crop",
                                reason: "Turn on Temporary Lift first.",
                                isIndented: true,
                                reduceMotion: reduceMotion
                            )
                            IntelligenceFeatureRow(
                                flow: flow,
                                feature: .batch,
                                title: "Collect captures",
                                caption: "Keep up to 8 captures in one temporary group.",
                                systemImage: "square.stack.3d.up",
                                reason: "Turn on Temporary Lift first.",
                                isIndented: true,
                                reduceMotion: reduceMotion
                            )
                        }
                        .opacity(flow.lift ? 1 : 0.62)
                        .animation(PreferencesMotion.state(reduceMotion), value: flow.lift)
                    }
                },
                preview: {
                    IntelligenceFeatureIllustration(kind: .temporaryLift)
                }
            )
        }
        .animation(PreferencesMotion.reveal(reduceMotion), value: flow.lift)
    }
}

// MARK: - Recording names

struct IntelligenceTitlesCard: View {
    @ObservedObject var flow: FlowPreferences
    let reduceMotion: Bool

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "textformat", title: "Recording Names")

            PreferencesPreviewCard(
                controls: {
                    IntelligenceFeatureRow(
                        flow: flow,
                        feature: .autoTitle,
                        title: "Name new recordings",
                        caption: "Names are only suggestions and never change the original file.",
                        systemImage: "tag",
                        reduceMotion: reduceMotion
                    )
                },
                preview: {
                    IntelligenceFeatureIllustration(kind: .recordingNames)
                }
            )
        }
    }
}

// MARK: - Speech

struct IntelligenceSpeechCard: View {
    @ObservedObject var flow: FlowPreferences
    @ObservedObject private var speech = SpeechRecognitionPermission.shared
    let reduceMotion: Bool

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "waveform", title: "Speech Recognition")

            PreferencesPreviewCard(
                controls: {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: speechBinding) {
                            Label("Enable on-device speech recognition", systemImage: "waveform")
                        }
                        .accessibilityHint(Text("Turns speech in recordings into text for naming and search."))

                        Text("Turns speech in recordings into text for naming and search.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if flow.speech || speech.access != .notDetermined {
                            speechStatus
                        }
                    }
                },
                preview: {
                    IntelligenceFeatureIllustration(kind: .speech)
                }
            )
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
                    text: "System permission not granted.",
                    tint: .orange
                )
                Button("Open System Settings") {
                    speech.openSystemSettings()
                }
                .controlSize(.small)
            }
        }
    }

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

// MARK: - Library search

struct IntelligenceSearchCard: View {
    @ObservedObject var flow: FlowPreferences
    let reduceMotion: Bool

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "magnifyingglass", title: "Library Search")

            PreferencesPreviewCard(
                controls: {
                    VStack(alignment: .leading, spacing: 10) {
                        IntelligenceFeatureRow(
                            flow: flow,
                            feature: .localIndex,
                            title: "Search screenshots and recordings",
                            caption: "Builds the text index only on this Mac.",
                            systemImage: "magnifyingglass",
                            reduceMotion: reduceMotion
                        )

                        IntelligenceFeatureRow(
                            flow: flow,
                            feature: .searchableText,
                            title: "Keep searchable text",
                            caption: "Used for later searches.",
                            systemImage: "doc.text.magnifyingglass",
                            reason: "Turn on Library Search first.",
                            isIndented: true,
                            reduceMotion: reduceMotion
                        )
                        .opacity(flow.localIndex ? 1 : 0.62)
                        .animation(PreferencesMotion.state(reduceMotion), value: flow.localIndex)
                    }
                },
                preview: {
                    IntelligenceFeatureIllustration(kind: .librarySearch)
                }
            )
        }
        .animation(PreferencesMotion.reveal(reduceMotion), value: flow.localIndex)
    }
}

// MARK: - Quick actions (formerly Suggestions)

struct IntelligenceQuickActionsCard: View {
    @ObservedObject var flow: FlowPreferences
    let reduceMotion: Bool

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "sparkles", title: "Quick Actions")

            PreferencesPreviewCard(
                controls: {
                    IntelligenceFeatureRow(
                        flow: flow,
                        feature: .suggestions,
                        title: "Enable quick actions after a screenshot",
                        caption:
                            "Shows actions from the screenshot content; nothing is shown when nothing is recognized.",
                        systemImage: "sparkles",
                        reduceMotion: reduceMotion
                    )
                },
                preview: {
                    IntelligenceFeatureIllustration(kind: .quickActions)
                }
            )
        }
        .animation(PreferencesMotion.reveal(reduceMotion), value: flow.suggestions)
    }
}

// MARK: - Cloud comparison

struct IntelligenceCloudCard: View {
    @ObservedObject var flow: FlowPreferences
    let reduceMotion: Bool

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "cloud", title: "Cloud Comparison")

            PreferencesPreviewCard(
                controls: {
                    VStack(alignment: .leading, spacing: 10) {
                        IntelligenceFeatureRow(
                            flow: flow,
                            feature: .hostedText,
                            title: "Cloud text analysis",
                            caption: "Allow selected text to be sent for cloud analysis.",
                            systemImage: "text.alignleft",
                            reason: "Needs a configured service and a subscription.",
                            reduceMotion: reduceMotion
                        )
                        IntelligenceFeatureRow(
                            flow: flow,
                            feature: .hostedImage,
                            title: "Cloud image analysis",
                            caption: "Allow selected images to be sent for cloud analysis.",
                            systemImage: "photo",
                            reason: "Needs a configured service and a subscription.",
                            reduceMotion: reduceMotion
                        )
                        PreferencesCardCaption(
                            text: "Only runs after you confirm the quote; text and image must both be on."
                        )
                    }
                },
                preview: {
                    IntelligenceFeatureIllustration(kind: .cloud)
                }
            )
        }
    }
}

// MARK: - Experiment

struct IntelligenceExperimentCard: View {
    @ObservedObject var flow: FlowPreferences
    let reduceMotion: Bool

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "flask", title: "Experiment") {
                IntelligenceBuildBadge()
            }

            PreferencesPreviewCard(
                controls: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Not released yet; not part of the shipping feature set.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        IntelligenceFeatureRow(
                            flow: flow,
                            feature: .visualIndex,
                            title: "Find similar images by appearance",
                            caption: "Test — not available yet",
                            reason: "Not available in this build yet.",
                            reduceMotion: reduceMotion
                        )
                    }
                },
                preview: {
                    IntelligenceFeatureIllustration(kind: .experiment)
                }
            )
        }
    }
}

// MARK: - Turn everything off

struct IntelligenceTurnOffCard: View {
    @ObservedObject var flow: FlowPreferences

    private var hasAnyChoice: Bool {
        FlowFeature.allCases.contains { flow.isOn($0) }
    }

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "power", title: "Turn Off")

            Button("Turn off all enhancements") {
                flow.turnEverythingOff()
            }
            .disabled(!hasAnyChoice)

            PreferencesCardCaption(
                text: "This only turns switches off. Existing screenshots, recordings, and titles are kept."
            )
        }
    }
}
