import XCTest
@testable import AudioWorkbench

final class SmartBlendAndMixerTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SmartBlendTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    // MARK: - DSP Filters & Soft Limiter

    func testSoftLimitBoundsAndSymmetry() {
        XCTAssertEqual(SmartBlend.softLimit(0), 0)
        XCTAssertEqual(SmartBlend.softLimit(12_000), 12_000)
        XCTAssertEqual(SmartBlend.softLimit(-12_000), -12_000)
        XCTAssertEqual(SmartBlend.softLimit(28_000), 28_000)

        let loudPos = SmartBlend.softLimit(80_000)
        let loudNeg = SmartBlend.softLimit(-80_000)
        XCTAssertGreaterThan(loudPos, 28_000)
        XCTAssertLessThanOrEqual(loudPos, Int16.max)
        XCTAssertEqual(loudPos, -loudNeg)

        XCTAssertEqual(SmartBlend.softLimit(.nan), 0)
        XCTAssertEqual(SmartBlend.softLimit(.infinity), 0)
    }

    func testHighPassAndPeakingEqStability() {
        var hp = SmartBlend.HighPass(cutoffHz: 85.0, sampleRate: Track.sampleRate)
        var eqBoost = SmartBlend.PeakingEq(freqHz: 2800.0, gainDb: 2.8, q: 0.85, sampleRate: Track.sampleRate)
        var eqCut = SmartBlend.PeakingEq(freqHz: 2400.0, gainDb: -3.0, q: 0.90, sampleRate: Track.sampleRate)

        // DC input should decay toward 0 through high-pass
        var dcOut: Float = 0
        for _ in 0..<4410 {
            dcOut = hp.process(10_000)
        }
        XCTAssertLessThan(abs(dcOut), 50)

        // 2800Hz sine should be boosted by vocalPresence and attenuated by bgmPocket
        var boostEnergy: Double = 0
        var cutEnergy: Double = 0
        var rawEnergy: Double = 0
        for i in 0..<4410 {
            let x = Float(sin(2.0 * .pi * 2800.0 * Double(i) / Double(Track.sampleRate))) * 10_000
            let b = eqBoost.process(x)
            let c = eqCut.process(x)
            XCTAssertTrue(b.isFinite && c.isFinite)
            if i >= 1000 {
                rawEnergy += Double(x * x)
                boostEnergy += Double(b * b)
                cutEnergy += Double(c * c)
            }
        }
        XCTAssertGreaterThan(boostEnergy, rawEnergy * 1.3)
        XCTAssertLessThan(cutEnergy, rawEnergy * 0.8)
    }

    // MARK: - Classification (Keywords, Recording, Acoustics, Manual Override, Tie-Breaker)

    func testSmartBlendClassificationAndManualOverride() throws {
        let sr = Track.sampleRate
        let frames = Int64(sr * 2)

        let vocal = try writeSyntheticTrack(name: "Podcast Voice", kind: .recording, frames: frames, vocalLike: true, role: .auto)
        let bgm = try writeSyntheticTrack(name: "Piano Instrumental", kind: .audio, frames: frames, vocalLike: false, role: .auto)
        let profiles = SmartBlend.analyze(audioDirectory: tempDir, tracks: [vocal, bgm])

        XCTAssertEqual(profiles[vocal.id]?.vocal, true)
        XCTAssertEqual(profiles[bgm.id]?.vocal, false)
        XCTAssertEqual(profiles[vocal.id]?.reason, .microphoneRecording)
        XCTAssertEqual(profiles[bgm.id]?.reason, .bgmFilename)

        // Manual override flips both regardless of acoustics/filename
        let forcedBgm = vocal.withRole(.bgm)
        let forcedVocal = bgm.withRole(.vocal)
        let manual = SmartBlend.analyze(audioDirectory: tempDir, tracks: [forcedBgm, forcedVocal])
        XCTAssertEqual(manual[forcedBgm.id]?.vocal, false)
        XCTAssertEqual(manual[forcedBgm.id]?.reason, .manualBgm)
        XCTAssertEqual(manual[forcedVocal.id]?.vocal, true)
        XCTAssertEqual(manual[forcedVocal.id]?.reason, .manualVocal)
    }

    func testSmartBlendAcousticClassificationWithoutKeywords() throws {
        let frames = Int64(Track.sampleRate * 3)
        // Neutral filenames -> pure acoustic analysis separates mono speech-band paused signal vs dense wide stereo sub-bass
        let t1 = try writeSyntheticTrack(name: "Track_A", kind: .audio, frames: frames, vocalLike: true, role: .auto)
        let t2 = try writeSyntheticTrack(name: "Track_B", kind: .audio, frames: frames, vocalLike: false, role: .auto)

        let profiles = SmartBlend.analyze(audioDirectory: tempDir, tracks: [t1, t2])
        XCTAssertEqual(profiles[t1.id]?.vocal, true)
        XCTAssertEqual(profiles[t2.id]?.vocal, false)
    }

    // MARK: - PcmMixer Multi-Track Summation, Silence Padding & Sidechain Ducking

    func testPcmMixerHeadSilenceAndVolumeScaling() throws {
        let sr = Int64(Track.sampleRate)
        let tone = try writeConstantTrack(name: "Tone", frames: sr, sampleValue: 4000, volume: 100)
        let headFrames = sr / 2 // 0.5s head silence
        let mix = TimelineMix(audible: [tone], headFrames: headFrames, duration: sr * 2, smartBlend: false)

        let mixer = try PcmMixer(audioDirectory: tempDir, mix: mix, startFrame: 0)
        defer { mixer.close() }

        var allSamples: [Int16] = []
        var buf = [Int16](repeating: 0, count: PcmMixer.blockFrames * 2)
        while true {
            let n = try mixer.readInt16(into: &buf)
            if n == 0 { break }
            allSamples.append(contentsOf: buf[0..<(n * 2)])
        }

        XCTAssertEqual(allSamples.count, Int(sr * 2) * 2)
        // First 0.5s must be pure silence
        for i in 0..<(Int(headFrames) * 2) {
            XCTAssertEqual(allSamples[i], 0)
        }
        // Middle 1.0s must equal 4000
        XCTAssertEqual(allSamples[Int(headFrames) * 2 + 100], 4000)
        // Trailing 0.5s must be pure silence
        XCTAssertEqual(allSamples.last, 0)
    }

    func testSmartBlendSidechainActuallyDucksBgmWhenVocalActive() throws {
        let sr = Track.sampleRate
        let frames = Int64(sr * 3) // 3 seconds total
        // BGM plays continuously for all 3 seconds
        let bgm = try writeSineTrack(name: "Music BGM", frames: frames, freqL: 440, freqR: 554, amp: 12_000, role: .bgm)
        // Vocal is silent for 0..1s, loud 1..2s, silent 2..3s
        let vocal = try writeWindowedVocalTrack(name: "Voice Track", frames: frames, activeRange: Int64(sr)..<Int64(sr * 2))

        // Mix ONLY bgm with Smart Blend disabled vs WITH vocal + Smart Blend enabled:
        // Wait: better yet, measure BGM level during quiet window (0.5..0.9s) vs recovery window (2.6..2.9s) vs
        // compare Smart Blend ON (vocal + bgm) minus vocal-only Smart Blend ON to isolate ducked BGM!
        // Simplest deterministic proof: vocal is 1000Hz mono, bgm is 250Hz. Compute 250Hz DFT magnitude in:
        // Segment A (0.3s..0.8s, vocal silent) vs Segment B (1.3s..1.8s, vocal active) vs Segment C (2.5s..2.9s, vocal silent again).
        let mix = TimelineMix(audible: [vocal, bgm], headFrames: 0, duration: frames, smartBlend: true)
        let mixer = try PcmMixer(audioDirectory: tempDir, mix: mix, startFrame: 0)
        defer { mixer.close() }

        var stereo: [Int16] = []
        var buf = [Int16](repeating: 0, count: PcmMixer.blockFrames * 2)
        while true {
            let n = try mixer.readInt16(into: &buf)
            if n == 0 { break }
            stereo.append(contentsOf: buf[0..<(n * 2)])
        }

        func goertzelEnergy(freq: Double, startSec: Double, endSec: Double) -> Double {
            let s0 = Int(startSec * Double(sr))
            let s1 = Int(endSec * Double(sr))
            var re = 0.0, im = 0.0
            for f in s0..<s1 {
                let sample = Double(stereo[f * 2]) / 32768.0
                let phase = 2.0 * .pi * freq * Double(f) / Double(sr)
                re += sample * cos(phase)
                im += sample * sin(phase)
            }
            let n = Double(max(1, s1 - s0))
            return sqrt(re * re + im * im) / n
        }

        let bgmBefore = goertzelEnergy(freq: 440, startSec: 0.3, endSec: 0.8)
        let bgmDuringVocal = goertzelEnergy(freq: 440, startSec: 1.3, endSec: 1.8)
        let bgmRecovered = goertzelEnergy(freq: 440, startSec: 2.5, endSec: 2.9)

        // During vocal activity, BGM must drop dramatically (< 45% of idle amplitude, ~ -10 dB)
        XCTAssertLessThan(bgmDuringVocal, bgmBefore * 0.45)
        // After vocal stops, BGM must smoothly recover (> 80% of original idle amplitude)
        XCTAssertGreaterThan(bgmRecovered, bgmBefore * 0.80)
    }

    // MARK: - Helpers

    private func writeConstantTrack(name: String, frames: Int64, sampleValue: Int16, volume: Int) throws -> Track {
        let id = UUID()
        let url = tempDir.appendingPathComponent("\(id.uuidString).pcm")
        var data = Data(capacity: Int(frames) * Track.frameBytes)
        var le = sampleValue.littleEndian
        let pair = withUnsafeBytes(of: &le) { Data($0) }
        let frameData = pair + pair
        for _ in 0..<Int(frames) { data.append(frameData) }
        try data.write(to: url)
        return try Track(id: id, name: name, kind: .audio, colorIndex: 0, sourceFrames: frames, peakFrames: 256, peaks: [abs(Int(sampleValue))], trimStart: 0, trimEnd: frames, leading: 0, trailing: 0, included: true, volume: volume, role: .auto)
    }

    private func writeSineTrack(name: String, frames: Int64, freqL: Double, freqR: Double, amp: Double, role: TrackRole) throws -> Track {
        let id = UUID()
        let url = tempDir.appendingPathComponent("\(id.uuidString).pcm")
        var samples = [Int16](repeating: 0, count: Int(frames) * 2)
        for f in 0..<Int(frames) {
            let t = Double(f) / Double(Track.sampleRate)
            samples[f * 2] = Int16(sin(2 * .pi * freqL * t) * amp).littleEndian
            samples[f * 2 + 1] = Int16(sin(2 * .pi * freqR * t) * amp).littleEndian
        }
        try samples.withUnsafeBytes { try Data($0).write(to: url) }
        return try Track(id: id, name: name, kind: .audio, colorIndex: 1, sourceFrames: frames, peakFrames: 256, peaks: [Int(amp)], trimStart: 0, trimEnd: frames, leading: 0, trailing: 0, included: true, volume: 100, role: role)
    }

    private func writeWindowedVocalTrack(name: String, frames: Int64, activeRange: Range<Int64>) throws -> Track {
        let id = UUID()
        let url = tempDir.appendingPathComponent("\(id.uuidString).pcm")
        var samples = [Int16](repeating: 0, count: Int(frames) * 2)
        for f in 0..<Int(frames) {
            if activeRange.contains(Int64(f)) {
                let t = Double(f) / Double(Track.sampleRate)
                let v = Int16(sin(2 * .pi * 1000.0 * t) * 16_000).littleEndian
                samples[f * 2] = v
                samples[f * 2 + 1] = v
            }
        }
        try samples.withUnsafeBytes { try Data($0).write(to: url) }
        return try Track(id: id, name: name, kind: .recording, colorIndex: 0, sourceFrames: frames, peakFrames: 256, peaks: [16_000], trimStart: 0, trimEnd: frames, leading: 0, trailing: 0, included: true, volume: 100, role: .vocal)
    }

    private func writeSyntheticTrack(name: String, kind: TrackKind, frames: Int64, vocalLike: Bool, role: TrackRole) throws -> Track {
        let id = UUID()
        let url = tempDir.appendingPathComponent("\(id.uuidString).pcm")
        var samples = [Int16](repeating: 0, count: Int(frames) * 2)
        for f in 0..<Int(frames) {
            let t = Double(f) / Double(Track.sampleRate)
            if vocalLike {
                // Mono, 800Hz speech band, clear syllabic pauses (active half the time)
                let active = (Int(t * 2.0) % 2 == 0) ? 1.0 : 0.01
                let v = Int16(active * sin(2 * .pi * 800.0 * t) * 14_000).littleEndian
                samples[f * 2] = v
                samples[f * 2 + 1] = v
            } else {
                // Wide stereo (L and R phase-inverted/different), heavy 70Hz sub-bass, dense continuous
                let l = 0.7 * sin(2 * .pi * 70.0 * t) + 0.3 * sin(2 * .pi * 200.0 * t)
                let r = -0.7 * sin(2 * .pi * 70.0 * t) + 0.3 * sin(2 * .pi * 310.0 * t)
                samples[f * 2] = Int16(l * 14_000).littleEndian
                samples[f * 2 + 1] = Int16(r * 14_000).littleEndian
            }
        }
        try samples.withUnsafeBytes { try Data($0).write(to: url) }
        return try Track(id: id, name: name, kind: kind, colorIndex: 0, sourceFrames: frames, peakFrames: 256, peaks: [14_000], trimStart: 0, trimEnd: frames, leading: 0, trailing: 0, included: true, volume: 100, role: role)
    }
}
