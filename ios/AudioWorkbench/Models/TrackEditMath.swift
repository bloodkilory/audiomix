import Foundation

/// Pure frame-level clamping and trim/slide calculations for timeline and precision editing.
enum TrackEditMath {
    static let minClipFrames: Int64 = Int64(Track.sampleRate) / 10 // 100 ms minimum during drag

    static func minClipFrames(for track: Track) -> Int64 {
        let current = track.trimEnd - track.trimStart
        return max(1, min(minClipFrames, min(track.sourceFrames, current)))
    }

    static func trackLaneFrames(timelineFrames: Int64, projectHead: Int64, projectTail: Int64) -> Int64 {
        max(1, timelineFrames - projectHead - projectTail)
    }

    /// True only when the clip has horizontal room to move within the current track lane.
    static func canSlideBody(_ track: Track, trackLaneFrames: Int64) -> Bool {
        let clipLen = track.trimEnd - track.trimStart
        return track.leading > 0 || clipLen < trackLaneFrames
    }

    static func dragLeft(_ track: Track, rawDelta: Int64, trackLaneFrames: Int64) -> Track {
        let minLen = minClipFrames(for: track)
        let first = track.trimStart
        let last = track.trimEnd
        let offset = track.leading
        let minDelta = -min(first, offset)
        let maxDelta = min(last - first - minLen, max(0, trackLaneFrames - minLen - offset))
        let delta = clamp(rawDelta, minDelta, max(minDelta, maxDelta))
        return track.edited(trimStart: first + delta, trimEnd: last, leading: offset + delta, trailing: track.trailing)
    }

    static func dragRight(_ track: Track, rawDelta: Int64, trackLaneFrames: Int64) -> Track {
        let minLen = minClipFrames(for: track)
        let first = track.trimStart
        let last = track.trimEnd
        let minDelta = first + minLen - last
        let maxExpandSource = track.sourceFrames - last
        let maxExpandLane = max(0, trackLaneFrames - track.audioEnd)
        let maxDelta = min(maxExpandSource, maxExpandLane)
        let delta = clamp(rawDelta, minDelta, max(minDelta, maxDelta))
        let nextEnd = last + delta
        let nextAudioEnd = track.leading + (nextEnd - first)
        let overflow = nextAudioEnd + track.trailing - trackLaneFrames
        let nextTrailing = overflow > 0 ? max(0, track.trailing - overflow) : track.trailing
        return track.edited(trimStart: first, trimEnd: nextEnd, leading: track.leading, trailing: nextTrailing)
    }

    static func dragBody(_ track: Track, rawDelta: Int64, trackLaneFrames: Int64) -> Track {
        let clipLen = track.trimEnd - track.trimStart
        let maxLeading = max(0, trackLaneFrames - clipLen)
        let nextLeading = clamp(track.leading + rawDelta, 0, maxLeading)
        let overflow = nextLeading + clipLen + track.trailing - trackLaneFrames
        let nextTrailing = overflow > 0 ? max(0, track.trailing - overflow) : track.trailing
        return track.edited(trimStart: track.trimStart, trimEnd: track.trimEnd, leading: nextLeading, trailing: nextTrailing)
    }

    static func clampEditStart(requested: Int64, currentEnd: Int64, track: Track) -> Int64 {
        let minLen = minClipFrames(for: track)
        return clamp(requested, 0, max(0, currentEnd - minLen))
    }

    static func clampEditEnd(requested: Int64, currentStart: Int64, track: Track) -> Int64 {
        let minLen = minClipFrames(for: track)
        return clamp(requested, min(track.sourceFrames, currentStart + minLen), track.sourceFrames)
    }

    private static func clamp(_ value: Int64, _ minVal: Int64, _ maxVal: Int64) -> Int64 {
        max(minVal, min(maxVal, value))
    }
}
