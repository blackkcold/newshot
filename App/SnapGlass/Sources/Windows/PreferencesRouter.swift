import SwiftUI

/// Shares the selected Settings section with the app menu and opens windows.
@MainActor
final class PreferencesRouter: ObservableObject {
    @Published var selectedSection: PreferencesSection = .general
    /// Which segment of the combined About & Updates page is showing.
    @Published var aboutSegment: AboutPreferencesSegment = .about

    /// Set during app lifecycle; mirrors `CaptureViewModel.openWindow`.
    var openWindow: ((String) -> Void)?

    func present(section: PreferencesSection) {
        selectedSection = section
        openWindow?("preferences")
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
