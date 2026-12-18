import Foundation
import Speech

/// Bridges callback-based system authorization requests into async code without
/// inheriting the caller's actor isolation.
///
/// TCC callbacks arrive on a background queue. Keeping the continuation and the
/// request closure in a nonisolated context prevents Swift 6 from inserting an
/// actor-executor assertion on that queue.
enum SpeechRecognitionAuthorization {
    /// Runs one authorization request whose callback may arrive on any queue.
    nonisolated static func request(
        _ perform: @escaping @Sendable (@escaping @Sendable (Int) -> Void) -> Void
    ) async -> Int {
        await withCheckedContinuation { continuation in
            perform { rawValue in
                continuation.resume(returning: rawValue)
            }
        }
    }

    /// Asks macOS for speech-recognition authorization.
    nonisolated static func systemAuthorization() async -> Int {
        await request { completion in
            SFSpeechRecognizer.requestAuthorization { status in
                completion(status.rawValue)
            }
        }
    }
}
