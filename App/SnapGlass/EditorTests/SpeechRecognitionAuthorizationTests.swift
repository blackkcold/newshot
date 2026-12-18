import Foundation
import Testing

@testable import EditorInteractionTests

struct SpeechRecognitionAuthorizationTests {
    /// The system speech authorization callback arrives on a background TCC queue.
    /// Resuming must not assert that the callback is running on the main actor.
    @MainActor
    @Test func authorizationCallbackFromBackgroundQueueResumesWithoutTrap() async {
        let rawValue = await SpeechRecognitionAuthorization.request { completion in
            DispatchQueue.global(qos: .userInitiated).async {
                completion(3)
            }
        }

        #expect(rawValue == 3)
    }

    @Test func requestPropagatesDeniedStatus() async {
        let rawValue = await SpeechRecognitionAuthorization.request { completion in
            DispatchQueue.global(qos: .utility).async {
                completion(1)
            }
        }

        #expect(rawValue == 1)
    }
}
