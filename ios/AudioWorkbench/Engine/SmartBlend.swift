import Foundation

/// Local offline vocal/BGM classification and studio DSP filters for Smart Blend.
/// Combines source metadata, multilingual filename cues, and strided PCM acoustic analysis
/// (stereo width, speech-band energy ratio, and syllabic pause modulation).
enum SmartBlend {
    private static let vocalKeywords: [String] = [
        "人声", "人聲", "配音", "旁白", "朗诵", "朗誦", "口播", "解说", "解說", "念白",
        "讲话", "講話", "说话", "說話", "干声", "乾聲", "录音", "錄音",
        "通话", "通話", "语音", "語音", "会议", "會議", "采访", "採訪", "对话", "對話",
        "vocal", "voice", "speech", "talk", "mic", "narrat", "podcast", "dialog",
        "singer", "call", "meeting", "interview", "commentary",
        "ボーカル", "ボイス", "音声", "ナレーション", "録音",
        "보컬", "음성", "목소리", "녹음", "내레이션",
        "stimme", "sprache", "voix", "voz", "fala"
    ]

    private static let bgmKeywords: [String] = [
        "bgm", "伴奏", "背景", "配乐", "配樂", "纯音乐", "純音樂", "音乐", "音樂",
        "旋律", "钢琴", "鋼琴", "吉他", "鼓点", "鼓點", "曲子",
        "beat", "inst", "instrumental", "music", "ost", "song", "loop",
        "piano", "guitar", "backing", "soundtrack", "ambient", "lofi", "melody",
        "音楽", "メロディ", "ピアノ", "ギター",
        "반주", "배경음", "음악", "피아노", "기타",
        "musik", "musique", "música", "musica"
    ]

    private static let sliceCount = 12
    private static let sliceFrames = 2048

    enum Reason: Equatable, Sendable {
        case manualVocal
        case manualBgm
        case microphoneRecording
        case vocalFilename
        case bgmFilename
        case vocalAcoustics
        case bgmAcoustics
        case relativeVocal
        case relativeBgm

        var localizedDescription: String {
            switch self {
            case .manualVocal:
                return String(localized: "smartblend.reason.manual_vocal", defaultValue: "Set as Vocal")
            case .manualBgm:
                return String(localized: "smartblend.reason.manual_bgm", defaultValue: "Set as Background")
            case .microphoneRecording:
                return String(localized: "smartblend.reason.mic", defaultValue: "Microphone recording")
            case .vocalFilename:
                return String(localized: "smartblend.reason.vocal_name", defaultValue: "Vocal filename cue")
            case .bgmFilename:
                return String(localized: "smartblend.reason.bgm_name", defaultValue: "Music filename cue")
            case .vocalAcoustics:
                return String(localized: "smartblend.reason.vocal_acoustic", defaultValue: "Voice acoustic profile")
            case .bgmAcoustics:
                return String(localized: "smartblend.reason.bgm_acoustic", defaultValue: "Music acoustic profile")
            case .relativeVocal:
                return String(localized: "smartblend.reason.rel_vocal", defaultValue: "Stronger voice profile")
            case .relativeBgm:
                return String(localized: "smartblend.reason.rel_bgm", defaultValue: "Stronger backing profile")
            }
        }
    }

    struct Profile: Equatable, Sendable {
        let vocal: Bool
        let autoDetected: Bool
        let vocalScore: Float
        let activeRms: Float
        let makeupGain: Float
        let reason: Reason
    }

    private struct Candidate {
        let track: Track
        var vocal: Bool
        let score: Float
        let activeRms: Float
        var reason: Reason
    }

    private struct Acoustic {
        static let empty = Acoustic(valid: false, activeRms: 0, sideRatio: 0, voiceShare: 0, subShare: 0, pauseRatio: 0)
        let valid: Bool
        let activeRms: Float
        let sideRatio: Float
        let voiceShare: Float
        let subShare: Float
        let pauseRatio: Float
    }

    static func analyze(audioDirectory: URL?, tracks: [Track]) -> [UUID: Profile] {
        guard !tracks.isEmpty else { return [:] }
        var candidates: [Candidate] = tracks.map { track in
            let metrics = measurePcm(audioDirectory: audioDirectory, track: track)
            return scoreTrack(track, acoustic: metrics)
        }

        // Relative tie-breaker when multiple tracks all auto-classify into a single side.
        if candidates.count >= 2 {
            let vocalCount = candidates.filter(\.vocal).count
            let bgmCount = candidates.count - vocalCount
            if vocalCount == 0 {
                if let bestIdx = candidates.indices
                    .filter({ candidates[$0].track.role == .auto })
                    .max(by: { candidates[$0].score < candidates[$1].score }) {
                    candidates[bestIdx].vocal = true
                    candidates[bestIdx].reason = .relativeVocal
                }
            } else if bgmCount == 0 {
                if let lowIdx = candidates.indices
                    .filter({ candidates[$0].track.role == .auto && candidates[$0].track.kind != .recording })
                    .min(by: { candidates[$0].score < candidates[$1].score }) {
                    candidates[lowIdx].vocal = false
                    candidates[lowIdx].reason = .relativeBgm
                }
            }
        }

        var result: [UUID: Profile] = [:]
        result.reserveCapacity(candidates.count)
        for c in candidates {
            let makeup = c.vocal ? vocalMakeup(activeRms: c.activeRms) : bgmBaseGain(activeRms: c.activeRms)
            result[c.track.id] = Profile(
                vocal: c.vocal,
                autoDetected: c.track.role == .auto,
                vocalScore: c.score,
                activeRms: c.activeRms,
                makeupGain: makeup,
                reason: c.reason
            )
        }
        return result
    }

    static func vocalMakeup(activeRms: Float) -> Float {
        if activeRms <= 0.004 { return 1.15 }
        return clamp(0.18 / activeRms, 0.92, 1.80)
    }

    static func bgmBaseGain(activeRms: Float) -> Float {
        if activeRms <= 0.004 { return 0.90 }
        return clamp(0.14 / activeRms, 0.58, 1.12)
    }

    private static func scoreTrack(_ track: Track, acoustic: Acoustic) -> Candidate {
        if track.role == .vocal {
            return Candidate(track: track, vocal: true, score: 10, activeRms: acoustic.activeRms, reason: .manualVocal)
        }
        if track.role == .bgm {
            return Candidate(track: track, vocal: false, score: -10, activeRms: acoustic.activeRms, reason: .manualBgm)
        }

        var score: Float = 0
        var primaryReason: Reason?

        if track.kind == .recording {
            score += 3.2
            primaryReason = .microphoneRecording
        }

        let lower = track.name.lowercased()
        let matchedVocal = vocalKeywords.contains { lower.contains($0) }
        let matchedBgm = bgmKeywords.contains { lower.contains($0) }
        if matchedVocal && !matchedBgm {
            score += 2.6
            if primaryReason == nil { primaryReason = .vocalFilename }
        } else if matchedBgm && !matchedVocal {
            score -= 2.6
            primaryReason = .bgmFilename
        }

        if acoustic.valid {
            // Stereo width: mono/center-locked audio leans strongly vocal; wide stereo leans music.
            if acoustic.sideRatio < 0.05 { score += 1.5 }
            else if acoustic.sideRatio > 0.22 { score -= 1.5 }

            // Frequency distribution: voice sits mainly in 160Hz-3600Hz without heavy sub-bass.
            if acoustic.voiceShare > 0.56 && acoustic.subShare < 0.22 { score += 1.4 }
            else if acoustic.subShare > 0.34 || acoustic.voiceShare < 0.40 { score -= 1.4 }

            // Speech envelope modulation: natural phrasing has pauses; mastered BGM is dense.
            if acoustic.pauseRatio >= 0.12 && acoustic.pauseRatio <= 0.72 { score += 0.9 }
            else if acoustic.pauseRatio < 0.05 { score -= 0.9 }
        }

        let vocal = score >= 0.5
        let reason = primaryReason ?? (vocal ? .vocalAcoustics : .bgmAcoustics)
        return Candidate(track: track, vocal: vocal, score: score, activeRms: acoustic.activeRms, reason: reason)
    }

    private static func measurePcm(audioDirectory: URL?, track: Track) -> Acoustic {
        guard let audioDirectory else { return .empty }
        let fileURL = audioDirectory.appendingPathComponent("\(track.id.uuidString).pcm")
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return .empty }
        defer { try? handle.close() }

        guard let fileSize = try? handle.seekToEnd() else { return .empty }
        let fileFrames = Int64(fileSize) / Int64(Track.frameBytes)
        guard fileFrames > 0 else { return .empty }

        let clipFrames = max(Int64(1), track.trimEnd - track.trimStart)
        let slices = max(1, min(sliceCount, Int(max(1, clipFrames / Int64(sliceFrames)))))

        var midEnergy: Double = 0
        var sideEnergy: Double = 0
        var subEnergy: Double = 0
        var voiceEnergy: Double = 0
        var highEnergy: Double = 0
        var sliceRms: [Float] = []
        sliceRms.reserveCapacity(slices)

        let alphaSub = 1.0 - exp(-2.0 * Double.pi * 160.0 / Double(Track.sampleRate))
        let alphaVoice = 1.0 - exp(-2.0 * Double.pi * 3600.0 / Double(Track.sampleRate))

        for s in 0..<slices {
            let span = clipFrames - min(clipFrames, Int64(sliceFrames))
            let offsetFrames: Int64 = track.trimStart + (slices == 1 ? 0 : Int64(Double(span) * Double(s) / Double(slices - 1)))
            if offsetFrames >= fileFrames { continue }
            let framesToRead = Int(min(Int64(sliceFrames), fileFrames - offsetFrames))
            if framesToRead <= 0 { continue }

            let byteOffset = UInt64(offsetFrames * Int64(Track.frameBytes))
            let byteCount = framesToRead * Track.frameBytes
            do {
                try handle.seek(toOffset: byteOffset)
                guard let data = try handle.read(upToCount: byteCount), data.count >= Track.frameBytes else { continue }
                let actualFrames = data.count / Track.frameBytes
                var lpSub = 0.0
                var lpVoice = 0.0
                var localMid = 0.0

                data.withUnsafeBytes { rawBuf in
                    let samples = rawBuf.bindMemory(to: Int16.self)
                    for f in 0..<actualFrames {
                        let l = Double(Int16(littleEndian: samples[f * 2])) / 32768.0
                        let r = Double(Int16(littleEndian: samples[f * 2 + 1])) / 32768.0
                        let mid = 0.5 * (l + r)
                        let side = 0.5 * (l - r)
                        localMid += mid * mid
                        midEnergy += mid * mid
                        sideEnergy += side * side

                        lpSub += alphaSub * (mid - lpSub)
                        lpVoice += alphaVoice * (mid - lpVoice)
                        let voice = lpVoice - lpSub
                        let high = mid - lpVoice
                        subEnergy += lpSub * lpSub
                        voiceEnergy += voice * voice
                        highEnergy += high * high
                    }
                }
                sliceRms.append(Float(sqrt(localMid / Double(actualFrames))))
            } catch {
                return .empty
            }
        }

        guard !sliceRms.isEmpty else { return .empty }
        let peakSlice = sliceRms.max() ?? 0
        guard peakSlice >= 1e-4 else { return .empty }

        var quietCount = 0
        var activeSumSq = 0.0
        var activeCount = 0
        let quietThreshold = peakSlice * 0.22
        for rms in sliceRms {
            if rms < quietThreshold {
                quietCount += 1
            } else {
                activeSumSq += Double(rms) * Double(rms)
                activeCount += 1
            }
        }

        let activeRms = activeCount > 0 ? Float(sqrt(activeSumSq / Double(activeCount))) : peakSlice
        let sideRatio = Float(sqrt(sideEnergy / (midEnergy + 1e-12)))
        let totalBand = subEnergy + voiceEnergy + highEnergy + 1e-12
        let voiceShare = Float(voiceEnergy / totalBand)
        let subShare = Float(subEnergy / totalBand)
        let pauseRatio = Float(quietCount) / Float(sliceRms.count)

        return Acoustic(
            valid: true,
            activeRms: activeRms,
            sideRatio: sideRatio,
            voiceShare: voiceShare,
            subShare: subShare,
            pauseRatio: pauseRatio
        )
    }

    static func softLimit(_ sample: Float) -> Int16 {
        guard sample.isFinite else { return 0 }
        let knee: Float = 28_000
        let maxShort = Float(Int16.max)
        let headroom = maxShort - knee
        let magnitude = abs(sample)
        if magnitude <= knee {
            return Int16(sample.rounded())
        }
        let shaped = knee + headroom * tanh((magnitude - knee) / headroom)
        let clamped = min(maxShort, shaped)
        let signed = sample < 0 ? -clamped : clamped
        return Int16(max(Float(Int16.min), min(maxShort, signed.rounded())))
    }

    private static func clamp(_ value: Float, _ minVal: Float, _ maxVal: Float) -> Float {
        max(minVal, min(maxVal, value))
    }

    /// 1st-order high-pass filter for removing low microphone rumble (~85 Hz).
    struct HighPass: Sendable {
        private let alpha: Double
        private var prevX: Double = 0
        private var prevY: Double = 0

        init(cutoffHz: Double, sampleRate: Int) {
            let rc = 1.0 / (2.0 * Double.pi * cutoffHz)
            let dt = 1.0 / Double(sampleRate)
            self.alpha = rc / (rc + dt)
        }

        mutating func process(_ x: Float) -> Float {
            let xd = Double(x)
            let y = alpha * (prevY + xd - prevX)
            prevX = xd
            prevY = y
            return Float(y)
        }
    }

    /// Direct Form II Transposed biquad peaking EQ filter.
    struct PeakingEq: Sendable {
        private let b0: Double
        private let b1: Double
        private let b2: Double
        private let a1: Double
        private let a2: Double
        private var z1: Double = 0
        private var z2: Double = 0

        init(freqHz: Double, gainDb: Double, q: Double, sampleRate: Int) {
            let a = pow(10.0, gainDb / 40.0)
            let w0 = 2.0 * Double.pi * freqHz / Double(sampleRate)
            let cosW0 = cos(w0)
            let alpha = sin(w0) / (2.0 * q)
            let a0 = 1.0 + alpha / a
            self.b0 = (1.0 + alpha * a) / a0
            self.b1 = (-2.0 * cosW0) / a0
            self.b2 = (1.0 - alpha * a) / a0
            self.a1 = (-2.0 * cosW0) / a0
            self.a2 = (1.0 - alpha / a) / a0
        }

        mutating func process(_ x: Float) -> Float {
            let xd = Double(x)
            let y = b0 * xd + z1
            z1 = b1 * xd - a1 * y + z2
            z2 = b2 * xd - a2 * y
            return Float(y)
        }
    }
}
