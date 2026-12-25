import Foundation

/// Floating-point multi-track PCM mixer with optional Smart Blend sidechain auto-ducking,
/// bus EQ, and soft limiting. Shared identically between real-time preview playback and export.
final class PcmMixer {
    static let blockFrames = 2048

    // Smart Blend sidechain auto-ducking constants (44.1 kHz)
    private static let bgmIdleGain: Float = 0.72
    private static let bgmDuckGain: Float = 0.22
    private static let vocalFloor: Float = 0.016
    private static let vocalFullDuck: Float = 0.052
    private static let holdFrames: Int = Int(0.140 * Double(Track.sampleRate)) // 140 ms syllable hold
    private static let envAttack: Float = Float(1.0 - exp(-1.0 / (0.010 * Double(Track.sampleRate))))
    private static let envRelease: Float = Float(1.0 - exp(-1.0 / (0.045 * Double(Track.sampleRate))))
    private static let duckAttack: Float = Float(1.0 - exp(-1.0 / (0.022 * Double(Track.sampleRate))))
    private static let duckRelease: Float = Float(1.0 - exp(-1.0 / (0.260 * Double(Track.sampleRate))))

    private final class Source {
        let track: Track
        let handle: FileHandle
        let vocal: Bool
        let gain: Float
        var currentOffset: UInt64 = 0

        init(track: Track, handle: FileHandle, vocal: Bool, gain: Float) {
            self.track = track
            self.handle = handle
            self.vocal = vocal
            self.gain = gain
        }
    }

    private var sources: [Source] = []
    private var vocalBus: [Float]
    private var bgmBus: [Float]
    private var int16Scratch: [Int16]

    let end: Int64
    private let headFrames: Int64
    private let smartBlend: Bool
    private let hasVocal: Bool
    private let hasBgm: Bool
    private(set) var position: Int64

    // Sidechain ducking state carried continuously across blocks
    private var vocalEnv: Float = 0
    private var holdRemaining: Int = 0
    private var duckGain: Float = bgmIdleGain

    // Bus EQ filters when Smart Blend is active
    private var vocalHpL = SmartBlend.HighPass(cutoffHz: 85.0, sampleRate: Track.sampleRate)
    private var vocalHpR = SmartBlend.HighPass(cutoffHz: 85.0, sampleRate: Track.sampleRate)
    private var vocalPresenceL = SmartBlend.PeakingEq(freqHz: 2800.0, gainDb: 2.8, q: 0.85, sampleRate: Track.sampleRate)
    private var vocalPresenceR = SmartBlend.PeakingEq(freqHz: 2800.0, gainDb: 2.8, q: 0.85, sampleRate: Track.sampleRate)
    private var bgmPocketL = SmartBlend.PeakingEq(freqHz: 2400.0, gainDb: -3.0, q: 0.90, sampleRate: Track.sampleRate)
    private var bgmPocketR = SmartBlend.PeakingEq(freqHz: 2400.0, gainDb: -3.0, q: 0.90, sampleRate: Track.sampleRate)

    init(audioDirectory: URL, mix: TimelineMix, startFrame: Int64) throws {
        self.end = mix.duration
        self.headFrames = mix.headFrames
        self.smartBlend = mix.smartBlend
        self.position = max(0, min(startFrame, mix.duration))
        self.vocalBus = [Float](repeating: 0, count: Self.blockFrames * Track.channels)
        self.bgmBus = [Float](repeating: 0, count: Self.blockFrames * Track.channels)
        self.int16Scratch = [Int16](repeating: 0, count: Self.blockFrames * Track.channels)

        let profiles = smartBlend ? SmartBlend.analyze(audioDirectory: audioDirectory, tracks: mix.audible) : [:]
        var foundVocal = false
        var foundBgm = false
        var opened: [Source] = []
        do {
            for track in mix.audible {
                let profile = profiles[track.id]
                let isVocal = profile?.vocal ?? false
                let autoGain = profile?.makeupGain ?? 1.0
                if smartBlend {
                    if isVocal { foundVocal = true } else { foundBgm = true }
                }
                let url = audioDirectory.appendingPathComponent("\(track.id.uuidString).pcm")
                let handle = try FileHandle(forReadingFrom: url)
                opened.append(Source(track: track, handle: handle, vocal: isVocal, gain: track.gain * autoGain))
            }
        } catch {
            for s in opened { try? s.handle.close() }
            throw error
        }
        self.sources = opened
        self.hasVocal = foundVocal
        self.hasBgm = foundBgm
    }

    deinit {
        close()
    }

    /// Reads up to `maxFrames` (capped at `blockFrames`) interleaved stereo `Int16` samples.
    /// Returns the number of stereo frames written (0 at EOF).
    func readInt16(into output: inout [Int16], maxFrames: Int = blockFrames) throws -> Int {
        let frames = Int(min(end - position, Int64(min(maxFrames, Self.blockFrames))))
        if frames <= 0 { return 0 }
        let samples = frames * Track.channels
        if output.count < samples {
            output = [Int16](repeating: 0, count: samples)
        }

        try mixBlock(frames: frames) { index, left, right in
            output[index] = SmartBlend.softLimit(left)
            output[index + 1] = SmartBlend.softLimit(right)
        }
        return frames
    }

    /// Reads up to `maxFrames` deinterleaved normalized Float32 stereo samples (`-1.0...1.0`) for `AVAudioSourceNode`.
    func readFloatDeinterleaved(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, maxFrames: Int) throws -> Int {
        var written = 0
        while written < maxFrames {
            let chunk = Int(min(end - position, Int64(min(maxFrames - written, Self.blockFrames))))
            if chunk <= 0 { break }
            let base = written
            try mixBlock(frames: chunk) { index, l, r in
                let f = index / 2
                left[base + f] = Float(SmartBlend.softLimit(l)) / 32768.0
                right[base + f] = Float(SmartBlend.softLimit(r)) / 32768.0
            }
            written += chunk
        }
        return written
    }

    private func mixBlock(frames: Int, sink: (Int, Float, Float) -> Void) throws {
        let samples = frames * Track.channels
        vocalBus.withUnsafeMutableBufferPointer { buf in
            for i in 0..<samples { buf[i] = 0 }
        }
        if smartBlend {
            bgmBus.withUnsafeMutableBufferPointer { buf in
                for i in 0..<samples { buf[i] = 0 }
            }
        }

        let local = position - headFrames
        for source in sources {
            guard source.gain > 0 else { continue }
            let track = source.track
            let first = max(local, track.leading)
            let last = min(local + Int64(frames), track.audioEnd)
            guard last > first else { continue }

            let sourceOffset = UInt64((track.trimStart + first - track.leading) * Int64(Track.frameBytes))
            let readFrames = Int(last - first)
            let byteCount = readFrames * Track.frameBytes
            if source.currentOffset != sourceOffset {
                try source.handle.seek(toOffset: sourceOffset)
                source.currentOffset = sourceOffset
            }
            guard let data = try source.handle.read(upToCount: byteCount), !data.isEmpty else { continue }
            source.currentOffset += UInt64(data.count)

            let sampleCount = min(readFrames * Track.channels, data.count / MemoryLayout<Int16>.size)
            let targetOffset = Int(first - local) * Track.channels
            let gain = source.gain
            let toVocal = !smartBlend || source.vocal

            data.withUnsafeBytes { rawBuf in
                let pcm = rawBuf.bindMemory(to: Int16.self)
                if toVocal {
                    for i in 0..<sampleCount {
                        vocalBus[targetOffset + i] += Float(Int16(littleEndian: pcm[i])) * gain
                    }
                } else {
                    for i in 0..<sampleCount {
                        bgmBus[targetOffset + i] += Float(Int16(littleEndian: pcm[i])) * gain
                    }
                }
            }
        }

        if !smartBlend {
            for f in 0..<frames {
                let idx = f * 2
                sink(idx, vocalBus[idx], vocalBus[idx + 1])
            }
        } else {
            for f in 0..<frames {
                let idx = f * 2
                var vL: Float = 0
                var vR: Float = 0
                if hasVocal {
                    vL = vocalPresenceL.process(vocalHpL.process(vocalBus[idx]))
                    vR = vocalPresenceR.process(vocalHpR.process(vocalBus[idx + 1]))
                }

                var bL: Float = 0
                var bR: Float = 0
                if hasBgm {
                    let rawBL = bgmBus[idx]
                    let rawBR = bgmBus[idx + 1]
                    if hasVocal {
                        let vocalLevel = max(abs(vL), abs(vR)) / 32768.0
                        if vocalLevel > vocalEnv {
                            vocalEnv += Self.envAttack * (vocalLevel - vocalEnv)
                        } else {
                            vocalEnv += Self.envRelease * (vocalLevel - vocalEnv)
                        }

                        if vocalLevel >= Self.vocalFloor {
                            holdRemaining = Self.holdFrames
                        } else if holdRemaining > 0 {
                            holdRemaining -= 1
                        }

                        let targetDuck: Float
                        if vocalEnv >= Self.vocalFullDuck {
                            targetDuck = Self.bgmDuckGain
                        } else if vocalEnv > Self.vocalFloor {
                            let t = (vocalEnv - Self.vocalFloor) / (Self.vocalFullDuck - Self.vocalFloor)
                            targetDuck = Self.bgmIdleGain + t * (Self.bgmDuckGain - Self.bgmIdleGain)
                        } else if holdRemaining > 0 {
                            targetDuck = duckGain
                        } else {
                            targetDuck = Self.bgmIdleGain
                        }

                        let rate = targetDuck < duckGain ? Self.duckAttack : Self.duckRelease
                        duckGain += rate * (targetDuck - duckGain)

                        bL = bgmPocketL.process(rawBL) * duckGain
                        bR = bgmPocketR.process(rawBR) * duckGain
                    } else {
                        bL = rawBL
                        bR = rawBR
                    }
                }

                sink(idx, vL + bL, vR + bR)
            }
        }
        position += Int64(frames)
    }

    func close() {
        for source in sources {
            try? source.handle.close()
        }
        sources.removeAll()
    }
}
