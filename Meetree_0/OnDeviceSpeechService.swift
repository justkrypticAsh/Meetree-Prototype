import AVFoundation
import CoreMedia
import Foundation
import Speech

enum OnDeviceSpeechOutcome {
    case transcribed(segments: [TranscriptSegmentDTO], durationMs: Int, localeIdentifier: String)
    case fallbackToGemini(reason: String)
}

@MainActor
final class OnDeviceSpeechService {
    static let shared = OnDeviceSpeechService()
    private init() {}

    func checkLocaleSupport(_ locale: Locale = .current) async -> Locale? {
        guard SpeechTranscriber.isAvailable else { return nil }
        return await SpeechTranscriber.supportedLocale(equivalentTo: locale)
    }

    /// Resolves transcription using Apple's on-device SpeechAnalyzer (with millisecond timestamps)
    /// when supported and appropriate, cleanly falling back to Gemini Audio when needed.
    func resolveTranscription(
        audioURL: URL?,
        engineChoice: TranscriptionEngineChoice,
        languageChoice: SpeechLanguageChoice,
        speakerLabellingEnabled: Bool
    ) async -> (engine: String, segments: [TranscriptSegmentDTO]?, durationMs: Int) {
        guard let audioURL else {
            return ("gemini", nil, 0)
        }

        // Fast Gemini transcription is default for EN, Hindi, and Hinglish accuracy & speed.
        // Apple SpeechAnalyzer runs when explicitly selected in Debug/Eval.
        guard engineChoice == .appleSpeechAnalyzer else {
            return ("gemini", nil, 0)
        }

        let preferredLocale: Locale
        switch languageChoice {
        case .hindi:
            preferredLocale = Locale(identifier: "hi-IN")
        case .englishIndia, .auto, .hinglishGemini:
            preferredLocale = Locale(identifier: "en-IN")
        }

        let outcome = await transcribeAudioIfSupported(audioURL: audioURL, preferredLocale: preferredLocale)
        switch outcome {
        case .transcribed(let segs, let durMs, _):
            return ("apple_speech_analyzer", segs, durMs)
        case .fallbackToGemini:
            return ("gemini", nil, 0)
        }
    }

    func transcribeAudioIfSupported(
        audioURL: URL,
        preferredLocale: Locale = Locale(identifier: "en-IN")
    ) async -> OnDeviceSpeechOutcome {
        guard SpeechTranscriber.isAvailable else {
            return .fallbackToGemini(reason: "SpeechTranscriber unavailable on this device.")
        }

        // Request permission gracefully if needed before reading local speech assets
        let authStatus = await requestSpeechAuthorizationIfNeeded()
        guard authStatus == .authorized else {
            return .fallbackToGemini(reason: "Speech recognition permission not granted; falling back to Gemini.")
        }

        // Check runtime locale support via official Speech API (EN-IN, HI-IN, EN-US, current)
        let candidateLocales = [
            preferredLocale,
            Locale(identifier: "en-IN"),
            Locale(identifier: "hi-IN"),
            Locale(identifier: "en-US"),
            Locale.current,
        ]
        var supportedLocale: Locale?
        for cand in candidateLocales {
            if let match = await SpeechTranscriber.supportedLocale(equivalentTo: cand) {
                supportedLocale = match
                break
            }
        }

        guard let locale = supportedLocale else {
            return .fallbackToGemini(reason: "Locale unsupported by on-device SpeechTranscriber; falling back to Gemini.")
        }

        do {
            let transcriber = SpeechTranscriber(
                locale: locale,
                preset: .timeIndexedProgressiveTranscription
            )

            let assetStatus = await AssetInventory.status(forModules: [transcriber])
            if assetStatus == .unsupported {
                return .fallbackToGemini(reason: "Speech model unsupported on device; falling back to Gemini.")
            }
            if assetStatus != .installed {
                if let installReq = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                    try await installReq.downloadAndInstall()
                }
            }

            let audioFile = try AVAudioFile(forReading: audioURL)
            let analyzer = SpeechAnalyzer(modules: [transcriber])

            let readerTask = Task {
                var collected: [TranscriptSegmentDTO] = []
                for try await result in transcriber.results {
                    guard result.isFinal else { continue }
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    let startMs = max(0, Int(CMTimeGetSeconds(result.range.start) * 1000.0))
                    let endMs = max(startMs + 400, Int(CMTimeGetSeconds(result.range.end) * 1000.0))
                    collected.append(
                        TranscriptSegmentDTO(
                            speaker_label: "Speaker 1",
                            start_ms: startMs,
                            end_ms: endMs,
                            text: text
                        )
                    )
                }
                return collected
            }

            let finalCMTime = try await analyzer.analyzeSequence(from: audioFile)
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            let segments = try await readerTask.value

            guard !segments.isEmpty else {
                return .fallbackToGemini(reason: "On-device SpeechTranscriber produced empty transcript; falling back to Gemini.")
            }

            let durationMs = finalCMTime.map { max(0, Int(CMTimeGetSeconds($0) * 1000.0)) }
                ?? (segments.last?.end_ms ?? 0)

            return .transcribed(
                segments: segments,
                durationMs: durationMs,
                localeIdentifier: locale.identifier
            )
        } catch {
            return .fallbackToGemini(reason: "SpeechAnalyzer error (\(error.localizedDescription)); falling back to Gemini.")
        }
    }

    private func requestSpeechAuthorizationIfNeeded() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current != .notDetermined {
            return current
        }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }
}
