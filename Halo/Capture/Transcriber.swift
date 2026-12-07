import AVFoundation
import HaloKit
import Speech

/// On-device transcript of a recording (F-22). Runs after recording, never during, and never uses the network:
/// a recognizer without on-device support is skipped rather than sending audio away.
enum Transcriber {
    enum Outcome {
        case done(Transcript)
        case noSpeech
        case unavailable(String)
    }

    static func transcribe(_ url: URL) async -> Outcome {
        guard await hasAccess() else { return .unavailable("Speech recognition is off for Halo.") }
        guard let recognizer = SFSpeechRecognizer() ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.supportsOnDeviceRecognition else {
            return .unavailable("This Mac can't make transcripts on device for this language.")
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true

        let collector = Collector()
        let pieces: [SpeechPiece]? = await withCheckedContinuation { continuation in
            collector.done = { continuation.resume(returning: $0) }
            collector.task = recognizer.recognitionTask(with: request, delegate: collector)
        }
        guard let pieces else { return .noSpeech }
        let transcript = Transcript(pieces: pieces.sorted { $0.start < $1.start })
        return transcript.isEmpty ? .noSpeech : .done(transcript)
    }

    /// Collects the words of every final result until the task says it has finished.
    private final class Collector: NSObject, SFSpeechRecognitionTaskDelegate, @unchecked Sendable {
        var task: SFSpeechRecognitionTask?
        var done: ((_ pieces: [SpeechPiece]?) -> Void)?
        private var pieces: [SpeechPiece] = []

        func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didFinishRecognition result: SFSpeechRecognitionResult) {
            pieces += result.bestTranscription.segments.map {
                SpeechPiece(text: $0.substring, start: $0.timestamp, duration: $0.duration)
            }
        }

        func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didFinishSuccessfully successfully: Bool) {
            let result = successfully || !pieces.isEmpty ? pieces : nil
            done?(result)
            done = nil
            self.task = nil
        }
    }

    private static func hasAccess() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            }
        default: return false
        }
    }

    /// Writes "<name>.txt" and "<name>.vtt" next to the recording.
    static func save(_ transcript: Transcript, nextTo url: URL) {
        let base = url.deletingPathExtension()
        try? transcript.plainText.write(to: base.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
        try? transcript.vtt.write(to: base.appendingPathExtension("vtt"), atomically: true, encoding: .utf8)
    }
}
