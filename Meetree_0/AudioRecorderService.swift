import AVFoundation
import Combine
import Foundation
import UIKit

struct RecoveredAudioRecording: Identifiable, Hashable {
    let id: String
    let fileURL: URL
    let fileName: String
    let createdAt: Date
    let fileSizeBytes: Int64
}

@MainActor
final class AudioRecorderService: NSObject, ObservableObject {
    static let shared = AudioRecorderService()

    @Published var isRecording = false
    @Published var isPaused = false
    @Published var durationSeconds: Int = 0
    @Published var audioLevels: [CGFloat] = Array(repeating: 0.12, count: 24)
    @Published var averagePower: CGFloat = 0.12
    @Published var currentLevelDescription: String = "Quiet"
    @Published var currentAudioFileName: String?
    @Published var currentRecordingURL: URL?
    @Published var permissionGranted = false
    @Published var errorMessage: String?
    @Published var statusBanner: String?

    private var audioEngine: AVAudioEngine?
    private var outputFile: AVAudioFile?
    private var durationTimer: Timer?
    private var storageTimer: Timer?
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var activeFormat: AVAudioFormat?

    private let minStartBytes: Int64 = 100 * 1024 * 1024 // 100 MB
    private let minRuntimeBytes: Int64 = 50 * 1024 * 1024 // 50 MB

    private override init() {
        super.init()
        setupObservers()
        refreshPermissionStatus()
    }

    deinit {
        if let obs = interruptionObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = routeObserver { NotificationCenter.default.removeObserver(obs) }
    }

    func refreshPermissionStatus() {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            permissionGranted = true
        case .denied:
            permissionGranted = false
        case .undetermined:
            permissionGranted = false
        @unknown default:
            permissionGranted = false
        }
    }

    func requestPermissionIfNeeded() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            permissionGranted = true
            return true
        case .denied:
            permissionGranted = false
            errorMessage = "Microphone access is denied. Enable it in iOS Settings > Meetree."
            return false
        case .undetermined:
            let granted = await withCheckedContinuation { cont in
                AVAudioApplication.requestRecordPermission { allowed in
                    cont.resume(returning: allowed)
                }
            }
            permissionGranted = granted
            if !granted {
                errorMessage = "Microphone permission is required to record meetings."
            }
            return granted
        @unknown default:
            return false
        }
    }

    func availableDiskBytes() -> Int64 {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let vals = try? docs.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return vals?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    func startRecording(meetingId: String) async -> Bool {
        errorMessage = nil
        statusBanner = nil

        let allowed = await requestPermissionIfNeeded()
        guard allowed else { return false }

        let freeBytes = availableDiskBytes()
        if freeBytes > 0 && freeBytes < minStartBytes {
            errorMessage = "Low device storage (< 100 MB free). Free up space before recording."
            return false
        }

        let fileName = "ease_\(meetingId).wav"
        let fileURL = DataProtectionService.audioDirectoryURL().appendingPathComponent(fileName)
        currentAudioFileName = fileName
        currentRecordingURL = fileURL

        do {
            try configureAudioSession()
            try startAudioEngine(writingTo: fileURL)
            DataProtectionService.protectFile(fileURL, excludeFromBackup: true)
            isRecording = true
            isPaused = false
            durationSeconds = 0
            startTimers()
            WatchConnectivityManager.shared.updateRecordingState(isRecording: true, timerText: formattedDuration)
            return true
        } catch {
            errorMessage = "Could not start recording: \(error.localizedDescription)"
            cleanupEngine()
            return false
        }
    }

    func pauseRecording() {
        guard isRecording, !isPaused else { return }
        audioEngine?.pause()
        isPaused = true
        statusBanner = "Recording paused"
        WatchConnectivityManager.shared.updateRecordingState(isRecording: true, timerText: formattedDuration)
    }

    func resumeRecording() {
        guard isRecording, isPaused else { return }
        do {
            try configureAudioSession()
            try audioEngine?.start()
            isPaused = false
            statusBanner = nil
            WatchConnectivityManager.shared.updateRecordingState(isRecording: true, timerText: formattedDuration)
        } catch {
            errorMessage = "Could not resume recording: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func stopRecording() -> URL? {
        stopTimers()
        cleanupEngine()
        isRecording = false
        isPaused = false
        statusBanner = nil
        WatchConnectivityManager.shared.updateRecordingState(isRecording: false, timerText: "00:00")
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        return currentRecordingURL
    }

    func findOrphanedRecordings(knownFileNames: Set<String>) -> [RecoveredAudioRecording] {
        let dir = DataProtectionService.audioDirectoryURL()
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        return urls.compactMap { url in
            let name = url.lastPathComponent
            if name == currentAudioFileName && isRecording { return nil }
            guard !knownFileNames.contains(name) else { return nil }
            let vals = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
            let size = Int64(vals?.fileSize ?? 0)
            guard size > 4096 else { return nil }
            return RecoveredAudioRecording(
                id: name,
                fileURL: url,
                fileName: name,
                createdAt: vals?.creationDate ?? Date(),
                fileSizeBytes: size
            )
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    // -------------------------------------------------------------
    // AVAudioEngine Pipeline (Crash-safe progressive WAV writes)
    // -------------------------------------------------------------
    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .spokenAudio,
            options: [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP]
        )
        try session.setActive(true)
    }

    private func startAudioEngine(writingTo url: URL) throws {
        cleanupEngine()
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)

        guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else {
            throw NSError(domain: "EASE.Audio", code: 2, userInfo: [NSLocalizedDescriptionKey: "No active audio input route."])
        }

        // Write 16-bit mono WAV progressively so app kills never corrupt the file container
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        ) else {
            throw NSError(domain: "EASE.Audio", code: 3, userInfo: [NSLocalizedDescriptionKey: "Unsupported PCM format."])
        }

        let wavSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let audioFile = try AVAudioFile(
            forWriting: url,
            settings: wavSettings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        let converter = AVAudioConverter(from: hwFormat, to: targetFormat)

        self.outputFile = audioFile
        self.activeFormat = targetFormat

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: hwFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let rms = Self.computeRMS(buffer: buffer)
            Task { @MainActor [weak self] in
                self?.updateMeter(rms: rms)
            }

            guard let converter else {
                try? audioFile.write(from: buffer)
                return
            }

            let ratio = targetFormat.sampleRate / hwFormat.sampleRate
            let cap = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: cap) else { return }

            var consumed = false
            var convErr: NSError?
            let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return buffer
            }
            converter.convert(to: outBuf, error: &convErr, withInputFrom: inputBlock)
            if convErr == nil, outBuf.frameLength > 0 {
                try? audioFile.write(from: outBuf)
            }
        }

        engine.prepare()
        try engine.start()
        self.audioEngine = engine
    }

    private func cleanupEngine() {
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        audioEngine = nil
        outputFile = nil
    }

    nonisolated private static func computeRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<frameLength {
            let s = channelData[i]
            sum += s * s
        }
        return sqrt(sum / Float(frameLength))
    }

    private func updateMeter(rms: Float) {
        guard isRecording, !isPaused else { return }
        let db = 20.0 * log10(max(rms, 0.0001))
        let normalized = max(0.08, min(1.0, CGFloat((db + 55.0) / 55.0)))
        averagePower = normalized
        audioLevels.removeFirst()
        audioLevels.append(normalized)
        if normalized > 0.65 {
            currentLevelDescription = "Strong speech level"
        } else if normalized > 0.25 {
            currentLevelDescription = "Normal speech level"
        } else {
            currentLevelDescription = "Quiet"
        }
    }

    private func startTimers() {
        stopTimers()
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording, !self.isPaused else { return }
                self.durationSeconds += 1
                WatchConnectivityManager.shared.updateRecordingState(isRecording: true, timerText: self.formattedDuration)
            }
        }
        storageTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording, !self.isPaused else { return }
                let free = self.availableDiskBytes()
                if free > 0 && free < self.minRuntimeBytes {
                    self.pauseRecording()
                    self.errorMessage = "Recording paused: device storage critically low (< 50 MB)."
                }
            }
        }
    }

    private func stopTimers() {
        durationTimer?.invalidate()
        durationTimer = nil
        storageTimer?.invalidate()
        storageTimer = nil
    }

    // -------------------------------------------------------------
    // Interruption & Route Change Observers (Calls, Siri, AirPods)
    // -------------------------------------------------------------
    private func setupObservers() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let rawType = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }

            Task { @MainActor [weak self] in
                guard let self else { return }
                if type == .began {
                    self.pauseRecording()
                    self.statusBanner = "Paused during audio interruption (call or Siri)"
                } else if type == .ended {
                    let optsRaw = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let opts = AVAudioSession.InterruptionOptions(rawValue: optsRaw)
                    if opts.contains(.shouldResume) {
                        self.resumeRecording()
                    }
                }
            }
        }

        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let rawReason = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else { return }

            Task { @MainActor [weak self] in
                guard let self, self.isRecording, !self.isPaused else { return }
                if reason == .newDeviceAvailable || reason == .oldDeviceUnavailable {
                    // Re-attach engine smoothly if hardware sample rate changed
                    if let url = self.currentRecordingURL {
                        self.statusBanner = "Audio route changed — re-syncing mic"
                        try? self.configureAudioSession()
                        if self.audioEngine?.isRunning == false {
                            try? self.startAudioEngine(writingTo: url)
                        }
                    }
                }
            }
        }
    }

    var formattedDuration: String {
        let hrs = durationSeconds / 3600
        let mins = (durationSeconds % 3600) / 60
        let secs = durationSeconds % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}
