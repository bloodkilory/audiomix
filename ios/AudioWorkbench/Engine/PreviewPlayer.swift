import AVFoundation
import Foundation

/// Real-time multi-track audio preview player backed by `AVAudioEngine` + `AVAudioSourceNode`,
/// streaming directly from `PcmMixer` so preview sound matches exported audio identically.
final class PreviewPlayer: @unchecked Sendable {
    private final class RenderCore: @unchecked Sendable {
        private let lock = NSLock()
        private var mixer: PcmMixer?
        private var position: Int64 = 0
        private var active: Bool = false
        private var finishedSent: Bool = false

        var currentPosition: Int64 {
            lock.lock()
            defer { lock.unlock() }
            return position
        }

        var isPlaying: Bool {
            lock.lock()
            defer { lock.unlock() }
            return active
        }

        func configure(mixer: PcmMixer) {
            lock.lock()
            self.mixer = mixer
            self.position = mixer.position
            self.active = true
            self.finishedSent = false
            lock.unlock()
        }

        func teardown() {
            lock.lock()
            active = false
            let toClose = mixer
            mixer = nil
            lock.unlock()
            toClose?.close()
        }

        enum RenderOutcome: Sendable {
            case continuing
            case reachedEOF
            case failed(Error)
        }

        func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) -> RenderOutcome {
            lock.lock()
            defer { lock.unlock() }

            guard active, let activeMixer = mixer else {
                memset(left, 0, frameCount * MemoryLayout<Float>.size)
                memset(right, 0, frameCount * MemoryLayout<Float>.size)
                return .continuing
            }
            do {
                let read = try activeMixer.readFloatDeinterleaved(left: left, right: right, maxFrames: frameCount)
                position = activeMixer.position
                if read < frameCount {
                    let remaining = frameCount - read
                    memset(left.advanced(by: read), 0, remaining * MemoryLayout<Float>.size)
                    memset(right.advanced(by: read), 0, remaining * MemoryLayout<Float>.size)
                    if !finishedSent {
                        finishedSent = true
                        active = false
                        return .reachedEOF
                    }
                }
                return .continuing
            } catch {
                memset(left, 0, frameCount * MemoryLayout<Float>.size)
                memset(right, 0, frameCount * MemoryLayout<Float>.size)
                if !finishedSent {
                    finishedSent = true
                    active = false
                    return .failed(error)
                }
                return .continuing
            }
        }
    }

    private let core = RenderCore()
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var onComplete: (@MainActor @Sendable (Error?) -> Void)?

    var currentPosition: Int64 { core.currentPosition }
    var isPlaying: Bool { core.isPlaying }

    func start(
        audioDirectory: URL,
        mix: TimelineMix,
        startFrame: Int64,
        onComplete: @escaping @MainActor @Sendable (Error?) -> Void
    ) {
        stop()
        self.onComplete = onComplete

        let mixer: PcmMixer
        do {
            mixer = try PcmMixer(audioDirectory: audioDirectory, mix: mix, startFrame: startFrame)
        } catch {
            Task { @MainActor in onComplete(error) }
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            mixer.close()
            Task { @MainActor in onComplete(error) }
            return
        }

        core.configure(mixer: mixer)

        guard let format = AVAudioFormat(
            standardFormatWithSampleRate: Double(Track.sampleRate),
            channels: AVAudioChannelCount(Track.channels)
        ) else {
            stop()
            Task { @MainActor in onComplete(MediaImportError.unreadableFile) }
            return
        }

        let renderCore = self.core
        let completion = onComplete

        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let count = Int(frameCount)
            guard abl.count >= 2,
                  let leftPtr = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let rightPtr = abl[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }

            let outcome = renderCore.render(left: leftPtr, right: rightPtr, frameCount: count)
            switch outcome {
            case .continuing:
                break
            case .reachedEOF:
                Task { @MainActor [weak self] in
                    self?.stopInternal(notify: false)
                    completion(nil)
                }
            case .failed(let err):
                Task { @MainActor [weak self] in
                    self?.stopInternal(notify: false)
                    completion(err)
                }
            }
            return noErr
        }

        let newEngine = AVAudioEngine()
        newEngine.attach(node)
        newEngine.connect(node, to: newEngine.mainMixerNode, format: format)

        do {
            try newEngine.start()
            self.engine = newEngine
            self.sourceNode = node
            installObservers()
        } catch {
            stopInternal(notify: false)
            Task { @MainActor in onComplete(error) }
        }
    }

    func stop() {
        stopInternal(notify: false)
    }

    private func stopInternal(notify: Bool) {
        removeObservers()
        let savedCompletion = onComplete
        if !notify {
            onComplete = nil
        }

        core.teardown()

        if let engine {
            engine.stop()
            if let sourceNode {
                engine.detach(sourceNode)
            }
        }
        engine = nil
        sourceNode = nil

        if notify, let savedCompletion {
            onComplete = nil
            Task { @MainActor in savedCompletion(nil) }
        }
    }

    private func installObservers() {
        removeObservers()
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        interruptionObserver = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw),
                  type == .began else { return }
            self?.stopInternal(notify: true)
        }

        routeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                  reason == .oldDeviceUnavailable else { return }
            self?.stopInternal(notify: true)
        }
    }

    private func removeObservers() {
        if let obs = interruptionObserver {
            NotificationCenter.default.removeObserver(obs)
            interruptionObserver = nil
        }
        if let obs = routeObserver {
            NotificationCenter.default.removeObserver(obs)
            routeObserver = nil
        }
    }
}
