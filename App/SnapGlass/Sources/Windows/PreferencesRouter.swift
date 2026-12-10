import SwiftUI

/// A one-shot request from the settings search list to a page.
///
/// The page uses it to expand the advanced group the match lives in, scroll to
/// the card, and outline it for a moment. `id` makes a repeat of the same
/// result restart the effect instead of being treated as "already shown".
struct PreferencesJumpRequest: Equatable, Identifiable {
    let id: UUID
    let section: PreferencesSection
    /// The English base string of the matched card, which is also the scroll anchor.
    let cardTitle: String
}

/// Shares the selected Settings section with the app menu and opens windows.
@MainActor
final class PreferencesRouter: ObservableObject {
    @Published var selectedSection: PreferencesSection = .general
    /// Which segment of the combined About & Updates page is showing.
    @Published var aboutSegment: AboutPreferencesSegment = .about
    /// Set by the search list; cleared once a page has shown it, or when the
    /// user navigates on their own.
    @Published var jumpRequest: PreferencesJumpRequest?

    /// Set during app lifecycle; mirrors `CaptureViewModel.openWindow`.
    var openWindow: ((String) -> Void)?

    func present(section: PreferencesSection) {
        jumpRequest = nil
        selectedSection = section
        openWindow?("preferences")
    }

    /// Switches to `section` and asks its page to reveal the matched card.
    func jump(to section: PreferencesSection, cardTitle: String) {
        // About & Updates renders one segment at a time; jumping to an update
        // setting while the About segment is showing lands on the wrong screen.
        if section == .aboutAndUpdates, cardTitle == "Update" {
            aboutSegment = .updates
        }
        selectedSection = section
        jumpRequest = PreferencesJumpRequest(
            id: UUID(),
            section: section,
            cardTitle: cardTitle
        )
    }

    /// Opens Preferences on the About segment of About & Updates.
    func presentAbout() {
        aboutSegment = .about
        present(section: .aboutAndUpdates)
    }

    /// Opens Preferences on the Updates segment of About & Updates.
    func presentUpdates() {
        aboutSegment = .updates
        present(section: .aboutAndUpdates)
    }

    /// Opens Preferences on the General tab.
    func presentSettings() {
        present(section: .general)
    }
}
