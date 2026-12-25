import AVFoundation
import Foundation

enum RecordingError: Error, LocalizedError {
    case permissionDenied
    case failedToStart
    case tooShort

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return String(localized: "error.mic_permission", defaultValue: "Allow Microphone access in Settings to record voice tracks.")
        case .failedToStart:
            return String(localized: "error.recording_start", defaultValue: "Could not start recording. Check microphone availability and storage.")
        case .tooShort:
            return String(localized: "error.recording_too_short", defaultValue: "Recording is too short. Please record a little longer.")
        }
    }
}

@MainActor
final class AudioRecorderService: NSObject {
    private var recorder: AVAudioRecorder?
    private var fileURL: URL?
    private var startedAt: Date?
    private var meterTimer: Timer?
    private var interruptionObserver: NSObjectProtocol?

    var onMeterUpdate: ((TimeInterval, Float) -> Void)?
    var onInterrupted: ((URL?) -> Void)?

    var isRecording: Bool { recorder?.isRecording ?? false }

    func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func start() throws {
        guard recorder == nil else { return }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            throw RecordingError.failedToStart
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("record-\(UUID().uuidString).caf")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: Double(Track.sampleRate),
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false
        ]

        let newRecorder: AVAudioRecorder
        do {
            newRecorder = try AVAudioRecorder(url: tempURL, settings: settings)
        } catch {
            throw RecordingError.failedToStart
        }
        newRecorder.isMeteringEnabled = true
        guard newRecorder.prepareToRecord(), newRecorder.record() else {
            try? FileManager.default.removeItem(at: tempURL)
            throw RecordingError.failedToStart
        }

        self.recorder = newRecorder
        self.fileURL = tempURL
        self.startedAt = Date()
        startMonitoring()
        observeInterruptions()
    }

    func stop() throws -> URL {
        guard let current = recorder, let url = fileURL else {
            throw RecordingError.tooShort
        }
        let elapsed = Date().timeIntervalSince(startedAt ?? Date())
        let recorderDuration = current.currentTime
        cleanupTimersAndObservers()
        current.stop()
        self.recorder = nil
        self.fileURL = nil
        self.startedAt = nil

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        let effectiveDuration = max(elapsed, recorderDuration)
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        if effectiveDuration < 0.15 || size < Track.sampleRate / 10 {
            try? FileManager.default.removeItem(at: url)
            throw RecordingError.tooShort
        }
        return url
    }

    func cancel() {
        cleanupTimersAndObservers()
        recorder?.stop()
        recorder = nil
        if let url = fileURL {
            try? FileManager.default.removeItem(at: url)
        }
        fileURL = nil
        startedAt = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startMonitoring() {
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let rec = self.recorder, rec.isRecording else { return }
                rec.updateMeters()
                let power = rec.averagePower(forChannel: 0) // -160...0 dB
                let normalized = max(0, min(1, (power + 52) / 52))
                let elapsed = Date().timeIntervalSince(self.startedAt ?? Date())
                self.onMeterUpdate?(elapsed, normalized)
            }
        }
    }

    private func observeInterruptions() {
        if let obs = interruptionObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let typeVal = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal),
                  type == .began else { return }
            Task { @MainActor [weak self] in
                guard let self, self.recorder != nil else { return }
                let saved = try? self.stop()
                self.onInterrupted?(saved)
            }
        }
    }

    private func cleanupTimersAndObservers() {
        meterTimer?.invalidate()
        meterTimer = nil
        if let obs = interruptionObserver {
            NotificationCenter.default.removeObserver(obs)
            interruptionObserver = nil
        }
    }
}
