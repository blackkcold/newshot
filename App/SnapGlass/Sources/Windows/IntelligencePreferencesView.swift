import PlusAPI
import SharedKit
import SwiftUI

/// The capture enhancement page: grouped by local, cloud, and experiment so the
/// working features appear first. Every card pairs its switches with a drawing
/// of the outcome; placeholders never look like enabled features.
struct IntelligencePreferencesView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var router: PreferencesRouter
    @ObservedObject private var flow = FlowPreferences.shared

    @AppStorage(PreferenceKeys.developerMode)
    private var developerMode = PreferenceDefaults.developerMode

    @State private var highlightedCard: String?
    @State private var lastHandledJumpID: UUID?
    @StateObject private var jumpScroll = PreferencesDeferredScroll()

    /// Card titles double as search anchors and as the highlight key.
    private enum Card {
        static let recordingNames = "Recording Names"
        static let speech = "Speech Recognition"
        static let librarySearch = "Library Search"
        static let quickActions = "Quick Actions"
        static let tableRecognition = "Table Recognition"
        static let cloud = "Cloud Comparison"
        static let subscription = "Subscription"
        static let turnOff = "Turn Off"
        static let experiment = "Experiment"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: PreferencesSpacing.cardGap) {
                    Text("Default off. Only processes screenshots and recordings you confirm.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    sectionHeader(
                        title: "Local Enhancements",
                        detail: "Only on this Mac"
                    )

                    IntelligenceTitlesCard(flow: flow, reduceMotion: reduceMotion)
                        .id(Card.recordingNames)
                        .preferencesSearchHighlight(highlightedCard == Card.recordingNames)

                    IntelligenceSpeechCard(flow: flow, reduceMotion: reduceMotion)
                        .id(Card.speech)
                        .preferencesSearchHighlight(highlightedCard == Card.speech)

                    IntelligenceSearchCard(flow: flow, reduceMotion: reduceMotion)
                        .id(Card.librarySearch)
                        .preferencesSearchHighlight(highlightedCard == Card.librarySearch)

                    IntelligenceQuickActionsCard(flow: flow, reduceMotion: reduceMotion)
                        .id(Card.quickActions)
                        .preferencesSearchHighlight(highlightedCard == Card.quickActions)

                    IntelligenceTableRecognitionCard(reduceMotion: reduceMotion)
                        .id(Card.tableRecognition)
                        .preferencesSearchHighlight(highlightedCard == Card.tableRecognition)

                    if FlowCloudStatus.current.isAvailable || FlowPlanHost.isAvailable {
                        sectionHeader(
                            title: "Cloud Enhancements",
                            detail: "Only after you confirm the quote"
                        )

                        if FlowCloudStatus.current.isAvailable {
                            IntelligenceCloudCard(flow: flow, reduceMotion: reduceMotion)
                                .id(Card.cloud)
                                .preferencesSearchHighlight(highlightedCard == Card.cloud)
                        }

                        if FlowPlanHost.isAvailable {
                            IntelligencePlanCard()
                                .id(Card.subscription)
                                .preferencesSearchHighlight(highlightedCard == Card.subscription)
                        }
                    }

                    if developerMode {
                        sectionHeader(
                            title: "Experiment",
                            detail: "Test builds only"
                        )

                        IntelligenceExperimentCard(flow: flow, reduceMotion: reduceMotion)
                            .id(Card.experiment)
                            .preferencesSearchHighlight(highlightedCard == Card.experiment)
                    }

                    IntelligenceTurnOffCard(flow: flow)
                        .id(Card.turnOff)
                        .preferencesSearchHighlight(highlightedCard == Card.turnOff)
                }
                .padding(PreferencesSpacing.pagePadding)
            }
            .onAppear { applyJumpIfNeeded(proxy: proxy) }
            .onChange(of: router.jumpRequest) { _ in applyJumpIfNeeded(proxy: proxy) }
            .task(id: highlightedCard) {
                guard highlightedCard != nil else { return }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    highlightedCard = nil
                }
            }
        }
        .onAppear {
            // A permission withdrawn in System Settings must not leave a switch
            // looking granted while the app happens to be open on this page.
            SpeechRecognitionPermission.shared.refresh()
        }
    }

    private func sectionHeader(title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 2)
        .padding(.top, 2)
    }

    private func applyJumpIfNeeded(proxy: ScrollViewProxy) {
        guard let request = router.jumpRequest,
            request.section == .intelligence,
            request.id != lastHandledJumpID
        else { return }

        lastHandledJumpID = request.id
        highlightedCard = request.cardTitle
        jumpScroll.schedule {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(request.cardTitle, anchor: .center)
            }
            router.jumpRequest = nil
        }
    }
}
