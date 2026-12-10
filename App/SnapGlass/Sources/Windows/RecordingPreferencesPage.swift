import SwiftUI

/// The two kinds of recording kept apart by the settings pages.
enum RecordingPreferencesSegment: String, CaseIterable, Identifiable {
    case screen
    case audio

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .screen: "Screen Recording"
        case .audio: "Audio Recording"
        }
    }
}

/// Combines the screen and audio recording pages under one navigation target.
///
/// The selected segment is view state only: every control on both pages still
/// writes its own `@AppStorage` key, and switching segments does not persist a
/// preference. Screen stays first so the page opens on the more common case.
struct RecordingPreferencesPage: View {
    @State private var segment: RecordingPreferencesSegment = .screen
    @EnvironmentObject private var router: PreferencesRouter

    var body: some View {
        VStack(spacing: 0) {
            Picker("Recording Settings", selection: $segment) {
                ForEach(RecordingPreferencesSegment.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, PreferencesSpacing.pagePadding)
            .padding(.top, PreferencesSpacing.pagePadding)
            .padding(.bottom, 4)
            .onChange(of: router.jumpRequest) { request in
                // The search index only covers screen-recording cards; a jump
                // must not leave the audio segment showing.
                guard let request, request.section == .recording else { return }
                segment = .screen
            }

            Group {
                switch segment {
                case .screen: RecordingPreferencesView()
                case .audio: AudioRecordingPreferencesView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
