import SwiftUI

/// The Intelligence page: twelve independent choices, all off by default.
///
/// The page is the only place these switches live, so a user can always find the
/// one that allowed something. Cards follow the order of the pipeline — what runs
/// at capture time, what names a recording, what makes the library searchable, and
/// what would leave the Mac — and the last card can turn everything off again.
struct IntelligencePreferencesView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var router: PreferencesRouter
    @ObservedObject private var flow = FlowPreferences.shared

    /// The card a search result asked for, outlined until it fades.
    @State private var highlightedCard: String?
    @State private var lastHandledJumpID: UUID?
    @StateObject private var jumpScroll = PreferencesDeferredScroll()

    /// Card titles double as search anchors and as the highlight key.
    private enum Card {
        static let howItWorks = "How It Works"
        static let suggestions = "Suggestions"
        static let lift = "Lift"
        static let titles = "Titles"
        static let search = "Content Search"
        static let cloud = "Cloud"
        static let subscription = "Subscription"
        static let runs = "Where It Runs"
        static let turnOff = "Turn Off"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                PreferencesCardGrid {
                    IntelligenceHowItWorksCard(flow: flow, reduceMotion: reduceMotion)
                        .id(Card.howItWorks)
                        .preferencesSearchHighlight(highlightedCard == Card.howItWorks)

                    IntelligenceSuggestionsCard(flow: flow, reduceMotion: reduceMotion)
                        .id(Card.suggestions)
                        .preferencesSearchHighlight(highlightedCard == Card.suggestions)

                    IntelligenceLiftCard(flow: flow, reduceMotion: reduceMotion)
                        .id(Card.lift)
                        .preferencesSearchHighlight(highlightedCard == Card.lift)

                    IntelligenceTitlesCard(flow: flow, reduceMotion: reduceMotion)
                        .id(Card.titles)
                        .preferencesSearchHighlight(highlightedCard == Card.titles)

                    IntelligenceSearchCard(flow: flow, reduceMotion: reduceMotion)
                        .id(Card.search)
                        .preferencesSearchHighlight(highlightedCard == Card.search)

                    IntelligenceCloudCard(flow: flow, reduceMotion: reduceMotion)
                        .id(Card.cloud)
                        .preferencesSearchHighlight(highlightedCard == Card.cloud)

                    IntelligencePlanCard()
                        .id(Card.subscription)
                        .preferencesSearchHighlight(highlightedCard == Card.subscription)

                    IntelligenceWhereItRunsCard()
                        .id(Card.runs)
                        .preferencesSearchHighlight(highlightedCard == Card.runs)

                    IntelligenceTurnOffCard(flow: flow)
                        .id(Card.turnOff)
                        .preferencesSearchHighlight(highlightedCard == Card.turnOff)
                }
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
