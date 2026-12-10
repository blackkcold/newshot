import SwiftUI

/// The two segments of the combined About & Updates page.
enum AboutPreferencesSegment: String, CaseIterable, Identifiable {
    case about
    case updates

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .about: "About"
        case .updates: "Updates"
        }
    }
}

/// Combines About and Updates under one navigation target.
///
/// The segment is owned by `PreferencesRouter` so the app menu can open this page
/// directly on either half; each half keeps its own scroll view and update state.
struct AboutAndUpdatesPreferencesPage: View {
    @EnvironmentObject private var router: PreferencesRouter

    var body: some View {
        VStack(spacing: 0) {
            Picker("About & Updates", selection: $router.aboutSegment) {
                ForEach(AboutPreferencesSegment.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, PreferencesSpacing.pagePadding)
            .padding(.top, PreferencesSpacing.pagePadding)
            .padding(.bottom, 4)

            Group {
                switch router.aboutSegment {
                case .about: AboutPreferencesView()
                case .updates: UpdatesPreferencesView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { consumeJumpRequest() }
        .onChange(of: router.jumpRequest) { _ in consumeJumpRequest() }
    }

    /// The page is short and switches to the right segment in the router; it only
    /// has to retire the request so a later navigation does not replay it.
    private func consumeJumpRequest() {
        guard router.jumpRequest?.section == .aboutAndUpdates else { return }
        router.jumpRequest = nil
    }
}
