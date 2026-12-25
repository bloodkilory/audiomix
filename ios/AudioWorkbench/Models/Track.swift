import Foundation

enum TrackKind: String, Codable, Sendable, CaseIterable {
    case recording
    case audio
    case video

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "recording", "录音", "錄音":
            self = .recording
        case "video", "视频", "視頻", "影片":
            self = .video
        default:
            self = .audio
        }
    }

    var localizedLabel: String {
        switch self {
        case .recording: return String(localized: "track.kind.recording", defaultValue: "Recording")
        case .audio: return String(localized: "track.kind.audio", defaultValue: "Audio")
        case .video: return String(localized: "track.kind.video", defaultValue: "Video")
        }
    }
}

enum TrackRole: Int, Codable, Sendable, CaseIterable, Identifiable {
    case auto = 0
    case vocal = 1
    case bgm = 2

    var id: Int { rawValue }

    var localizedTitle: String {
        switch self {
        case .auto: return String(localized: "smartblend.role.auto", defaultValue: "Auto")
        case .vocal: return String(localized: "smartblend.role.vocal", defaultValue: "Vocal")
        case .bgm: return String(localized: "smartblend.role.bgm", defaultValue: "Background")
        }
    }
}

enum TrackError: Error, Equatable, LocalizedError {
    case invalidRange
    case invalidTimeFormat

    var errorDescription: String? {
        switch self {
        case .invalidRange:
            return String(localized: "error.invalid_track_range", defaultValue: "Invalid track range")
        case .invalidTimeFormat:
            return String(localized: "error.invalid_time_format", defaultValue: "Enter a non-negative time with up to 3 decimal places")
        }
    }
}

struct Track: Identifiable, Equatable, Codable, Sendable {
    static let sampleRate: Int = 44_100
    static let channels: Int = 2
    static let frameBytes: Int = channels * MemoryLayout<Int16>.size
    static let maxTimeFrames: Int64 = Int64.max / Int64(frameBytes)
    static let minVolume: Int = 0
    static let defaultVolume: Int = 100
    static let maxVolume: Int = 200

    let id: UUID
    let name: String
    let kind: TrackKind
    let colorIndex: Int
    let sourceFrames: Int64
    let peakFrames: Int
    let peaks: [Int]
    let trimStart: Int64
    let trimEnd: Int64
    let leading: Int64
    let trailing: Int64
    let included: Bool
    let volume: Int
    let role: TrackRole

    init(
        id: UUID = UUID(),
        name: String,
        kind: TrackKind,
        colorIndex: Int,
        sourceFrames: Int64,
        peakFrames: Int,
        peaks: [Int],
        trimStart: Int64,
        trimEnd: Int64,
        leading: Int64,
        trailing: Int64,
        included: Bool = true,
        volume: Int = Track.defaultVolume,
        role: TrackRole = .auto
    ) throws {
        guard sourceFrames > 0,
              sourceFrames <= Self.maxTimeFrames,
              peakFrames > 0,
              trimStart >= 0,
              trimEnd > trimStart,
              trimEnd <= sourceFrames,
              leading >= 0,
              trailing >= 0,
              leading <= Self.maxTimeFrames,
              trailing <= Self.maxTimeFrames else {
            throw TrackError.invalidRange
        }
        let clipLen = trimEnd - trimStart
        let (endWithLead, overflow1) = leading.addingReportingOverflow(clipLen)
        let (totalDur, overflow2) = endWithLead.addingReportingOverflow(trailing)
        guard !overflow1, !overflow2, totalDur <= Self.maxTimeFrames else {
            throw TrackError.invalidRange
        }

        self.id = id
        self.name = name
        self.kind = kind
        self.colorIndex = abs(colorIndex)
        self.sourceFrames = sourceFrames
        self.peakFrames = peakFrames
        self.peaks = peaks
        self.trimStart = trimStart
        self.trimEnd = trimEnd
        self.leading = leading
        self.trailing = trailing
        self.included = included
        self.volume = max(Self.minVolume, min(Self.maxVolume, volume))
        self.role = role
    }

    var clipFrames: Int64 { trimEnd - trimStart }
    var audioEnd: Int64 { leading + clipFrames }
    var duration: Int64 { audioEnd + trailing }

    /// Perceptually smooth amplitude multiplier: 0% -> 0, 100% -> 1.0 (0 dB), 200% -> 2.0 (+6.0 dB).
    var gain: Float { Self.gainFor(volume) }

    static func gainFor(_ volumePercent: Int) -> Float {
        let clamped = max(minVolume, min(maxVolume, volumePercent))
        if clamped == 0 { return 0 }
        if clamped == 100 { return 1 }
        if clamped < 100 {
            return Float(pow(Double(clamped) / 100.0, 1.35))
        }
        return 1.0 + Float(clamped - 100) / 100.0
    }

    static func volumeLabel(_ volumePercent: Int) -> String {
        let clamped = max(minVolume, min(maxVolume, volumePercent))
        if clamped == 0 {
            let muted = String(localized: "volume.muted", defaultValue: "Muted")
            return "0% (\(muted))"
        }
        let db = 20.0 * log10(Double(gainFor(clamped)))
        if abs(db) < 0.05 {
            return "100% (0.0 dB)"
        }
        return String(format: "%d%% (%+.1f dB)", clamped, db)
    }

    func edited(
        name: String? = nil,
        trimStart: Int64? = nil,
        trimEnd: Int64? = nil,
        leading: Int64? = nil,
        trailing: Int64? = nil,
        volume: Int? = nil
    ) -> Track {
        let nextStart = trimStart ?? self.trimStart
        let nextEnd = trimEnd ?? self.trimEnd
        let nextLeading = leading ?? self.leading
        let nextTrailing = trailing ?? self.trailing
        let nextVolume = volume ?? self.volume
        return (try? Track(
            id: id,
            name: name ?? self.name,
            kind: kind,
            colorIndex: colorIndex,
            sourceFrames: sourceFrames,
            peakFrames: peakFrames,
            peaks: peaks,
            trimStart: nextStart,
            trimEnd: nextEnd,
            leading: nextLeading,
            trailing: nextTrailing,
            included: included,
            volume: nextVolume,
            role: role
        )) ?? self
    }

    func withIncluded(_ nextIncluded: Bool) -> Track {
        (try? Track(
            id: id,
            name: name,
            kind: kind,
            colorIndex: colorIndex,
            sourceFrames: sourceFrames,
            peakFrames: peakFrames,
            peaks: peaks,
            trimStart: trimStart,
            trimEnd: trimEnd,
            leading: leading,
            trailing: trailing,
            included: nextIncluded,
            volume: volume,
            role: role
        )) ?? self
    }

    func withRole(_ nextRole: TrackRole) -> Track {
        (try? Track(
            id: id,
            name: name,
            kind: kind,
            colorIndex: colorIndex,
            sourceFrames: sourceFrames,
            peakFrames: peakFrames,
            peaks: peaks,
            trimStart: trimStart,
            trimEnd: trimEnd,
            leading: leading,
            trailing: trailing,
            included: included,
            volume: volume,
            role: nextRole
        )) ?? self
    }

    static func millis(_ frames: Int64) -> Int64 {
        let clamped = max(0, frames)
        let sr = Int64(sampleRate)
        let wholeSeconds = clamped / sr
        let rem = clamped % sr
        return wholeSeconds * 1000 + Int64((Double(rem) * 1000.0 / Double(sampleRate)).rounded())
    }

    static func timecode(_ frames: Int64) -> String {
        let ms = millis(frames)
        let hours = ms / 3_600_000
        let minutes = (ms / 60_000) % 60
        let seconds = (ms / 1_000) % 60
        let frac = ms % 1_000
        if hours > 0 {
            return String(format: "%lld:%02lld:%02lld.%03lld", hours, minutes, seconds, frac)
        }
        return String(format: "%02lld:%02lld.%03lld", ms / 60_000, seconds, frac)
    }

    static func seconds(_ frames: Int64) -> String {
        let ms = millis(frames)
        return String(format: "%lld.%03lld", ms / 1000, ms % 1000)
    }

    /// Accepts decimal seconds (`12.345`), `M:SS.mmm`, and `H:MM:SS.mmm`.
    static func parseFrames(_ field: String) throws -> Int64 {
        let normalized = field
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: ",", with: ".")
        guard !normalized.isEmpty else { throw TrackError.invalidTimeFormat }
        let parts = normalized.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 3 else { throw TrackError.invalidTimeFormat }

        var whole: Int64 = 0
        for i in 0..<(parts.count - 1) {
            let p = parts[i]
            guard !p.isEmpty, p.allSatisfy(\.isASCII), p.allSatisfy(\.isNumber),
                  let unit = Int64(p), unit >= 0, (i == 0 || unit < 60) else {
                throw TrackError.invalidTimeFormat
            }
            let (m, ov1) = whole.multipliedReportingOverflow(by: 60)
            let (sum, ov2) = m.addingReportingOverflow(unit)
            guard !ov1, !ov2 else { throw TrackError.invalidTimeFormat }
            whole = sum
        }

        let secPart = parts[parts.count - 1]
        guard matchesSecondsPattern(secPart), let tail = Double(secPart), tail.isFinite, tail >= 0 else {
            throw TrackError.invalidTimeFormat
        }
        if parts.count > 1 && tail >= 60.0 {
            throw TrackError.invalidTimeFormat
        }
        let framesDouble = (Double(whole) * 60.0 + tail) * Double(sampleRate)
        guard framesDouble.isFinite, framesDouble >= 0, framesDouble <= Double(maxTimeFrames) else {
            throw TrackError.invalidTimeFormat
        }
        return Int64(framesDouble.rounded())
    }

    private static func matchesSecondsPattern(_ s: String) -> Bool {
        guard !s.isEmpty else { return false }
        let pieces = s.split(separator: ".", omittingEmptySubsequences: false)
        if pieces.count == 1 {
            let digits = pieces[0]
            return !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
        } else if pieces.count == 2 {
            let intPart = pieces[0]
            let fracPart = pieces[1]
            let intOk = intPart.allSatisfy { $0.isASCII && $0.isNumber }
            let fracOk = fracPart.allSatisfy { $0.isASCII && $0.isNumber } && fracPart.count <= 3
            if intPart.isEmpty {
                return !fracPart.isEmpty && fracOk
            }
            return intOk && fracOk
        }
        return false
    }
}
