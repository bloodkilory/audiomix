package com.yinguifang.editor;

/** Pure frame-level clamping and trim/slide calculations for timeline and precision editing. */
final class TrackEditMath {
    static final long MIN_CLIP_FRAMES = Track.SAMPLE_RATE / 10L; // 100ms minimum during drag

    private TrackEditMath() {}

    static long minClipFrames(Track track) {
        long current = track.trimEnd - track.trimStart;
        return Math.max(1L, Math.min(MIN_CLIP_FRAMES, Math.min(track.sourceFrames, current)));
    }

    static long trackLaneFrames(long timelineFrames, long projectHead, long projectTail) {
        return Math.max(1L, timelineFrames - projectHead - projectTail);
    }

    /** True only when the clip has horizontal room to move within the current track lane. */
    static boolean canSlideBody(Track track, long trackLaneFrames) {
        long clipLen = track.trimEnd - track.trimStart;
        return track.leading > 0 || clipLen < trackLaneFrames;
    }

    static Track dragLeft(Track track, long rawDelta, long trackLaneFrames) {
        long minLen = minClipFrames(track);
        long first = track.trimStart;
        long last = track.trimEnd;
        long offset = track.leading;
        long minDelta = -Math.min(first, offset);
        long maxDelta = Math.min(last - first - minLen, Math.max(0L, trackLaneFrames - minLen - offset));
        long delta = clamp(rawDelta, minDelta, Math.max(minDelta, maxDelta));
        return track.edited(track.name, first + delta, last, offset + delta, track.trailing);
    }

    static Track dragRight(Track track, long rawDelta, long trackLaneFrames) {
        long minLen = minClipFrames(track);
        long first = track.trimStart;
        long last = track.trimEnd;
        long minDelta = first + minLen - last;
        long maxExpandSource = track.sourceFrames - last;
        long maxExpandLane = Math.max(0L, trackLaneFrames - track.audioEnd());
        long maxDelta = Math.min(maxExpandSource, maxExpandLane);
        long delta = clamp(rawDelta, minDelta, Math.max(minDelta, maxDelta));
        long nextEnd = last + delta;
        long nextAudioEnd = track.leading + (nextEnd - first);
        long overflow = nextAudioEnd + track.trailing - trackLaneFrames;
        long nextTrailing = overflow > 0 ? Math.max(0L, track.trailing - overflow) : track.trailing;
        return track.edited(track.name, first, nextEnd, track.leading, nextTrailing);
    }

    static Track dragBody(Track track, long rawDelta, long trackLaneFrames) {
        long clipLen = track.trimEnd - track.trimStart;
        long maxLeading = Math.max(0L, trackLaneFrames - clipLen);
        long nextLeading = clamp(track.leading + rawDelta, 0L, maxLeading);
        long overflow = nextLeading + clipLen + track.trailing - trackLaneFrames;
        long nextTrailing = overflow > 0 ? Math.max(0L, track.trailing - overflow) : track.trailing;
        return track.edited(track.name, track.trimStart, track.trimEnd, nextLeading, nextTrailing);
    }

    static long clampEditStart(long requested, long currentEnd, Track track) {
        long minLen = minClipFrames(track);
        return clamp(requested, 0L, Math.max(0L, currentEnd - minLen));
    }

    static long clampEditEnd(long requested, long currentStart, Track track) {
        long minLen = minClipFrames(track);
        return clamp(requested, Math.min(track.sourceFrames, currentStart + minLen), track.sourceFrames);
    }

    private static long clamp(long value, long min, long max) {
        return Math.max(min, Math.min(max, value));
    }
}
