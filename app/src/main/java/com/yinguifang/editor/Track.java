package com.yinguifang.editor;

import java.util.Locale;

final class Track {
    static final int SAMPLE_RATE = 44_100;
    static final int CHANNELS = 2;
    static final int FRAME_BYTES = CHANNELS * Short.BYTES;
    static final long MAX_TIME_FRAMES = Long.MAX_VALUE / FRAME_BYTES;
    static final int MIN_VOLUME = 0;
    static final int DEFAULT_VOLUME = 100;
    static final int MAX_VOLUME = 200;
    static final int ROLE_AUTO = 0;
    static final int ROLE_VOCAL = 1;
    static final int ROLE_BGM = 2;

    final String id;
    final String name;
    final String kind;
    final int color;
    final long sourceFrames;
    final int peakFrames;
    final int[] peaks;
    final long trimStart;
    final long trimEnd;
    final long leading;
    final long trailing;
    final boolean included;
    final int volume;
    final int role;

    Track(String id, String name, String kind, int color, long sourceFrames,
          int peakFrames, int[] peaks, long trimStart, long trimEnd,
          long leading, long trailing, boolean included) {
        this(id, name, kind, color, sourceFrames, peakFrames, peaks, trimStart, trimEnd,
                leading, trailing, included, DEFAULT_VOLUME, ROLE_AUTO);
    }

    Track(String id, String name, String kind, int color, long sourceFrames,
          int peakFrames, int[] peaks, long trimStart, long trimEnd,
          long leading, long trailing, boolean included, int volume, int role) {
        if (sourceFrames <= 0 || sourceFrames > MAX_TIME_FRAMES || peakFrames <= 0 ||
                trimStart < 0 || trimEnd <= trimStart || trimEnd > sourceFrames ||
                leading < 0 || trailing < 0 || leading > MAX_TIME_FRAMES || trailing > MAX_TIME_FRAMES) {
            throw new IllegalArgumentException("无效的音轨范围");
        }
        this.id = id;
        this.name = name;
        this.kind = kind;
        this.color = color;
        this.sourceFrames = sourceFrames;
        this.peakFrames = peakFrames;
        this.peaks = peaks;
        this.trimStart = trimStart;
        this.trimEnd = trimEnd;
        this.leading = leading;
        this.trailing = trailing;
        this.included = included;
        this.volume = Math.max(MIN_VOLUME, Math.min(MAX_VOLUME, volume));
        this.role = role == ROLE_VOCAL || role == ROLE_BGM ? role : ROLE_AUTO;
    }

    long audioEnd() {
        return leading + trimEnd - trimStart;
    }

    long duration() {
        return audioEnd() + trailing;
    }

    /** Perceptually smooth amplitude multiplier: 0% -> 0, 100% -> 1.0 (0 dB), 200% -> 2.0 (+6 dB). */
    float gain() {
        return gainFor(volume);
    }

    static float gainFor(int volumePercent) {
        int clamped = Math.max(MIN_VOLUME, Math.min(MAX_VOLUME, volumePercent));
        if (clamped == 0) return 0f;
        if (clamped == 100) return 1f;
        if (clamped < 100) return (float) Math.pow(clamped / 100.0, 1.35);
        return 1f + (clamped - 100) / 100f;
    }

    static String volumeLabel(int volumePercent) {
        int clamped = Math.max(MIN_VOLUME, Math.min(MAX_VOLUME, volumePercent));
        if (clamped == 0) return "0% (静音)";
        double db = 20.0 * Math.log10(gainFor(clamped));
        if (Math.abs(db) < 0.05) return "100% (0.0 dB)";
        return String.format(Locale.ROOT, "%d%% (%+.1f dB)", clamped, db);
    }

    Track edited(String name, long start, long end, long before, long after) {
        return edited(name, start, end, before, after, volume);
    }

    Track edited(String name, long start, long end, long before, long after, int nextVolume) {
        return new Track(id, name, kind, color, sourceFrames, peakFrames, peaks,
                start, end, before, after, included, nextVolume, role);
    }

    Track withIncluded(boolean nextIncluded) {
        return new Track(id, name, kind, color, sourceFrames, peakFrames, peaks,
                trimStart, trimEnd, leading, trailing, nextIncluded, volume, role);
    }

    Track withRole(int nextRole) {
        return new Track(id, name, kind, color, sourceFrames, peakFrames, peaks,
                trimStart, trimEnd, leading, trailing, included, volume, nextRole);
    }

    static long millis(long frames) {
        return frames / SAMPLE_RATE * 1000 + Math.round(frames % SAMPLE_RATE * 1000.0 / SAMPLE_RATE);
    }

    static String timecode(long frames) {
        long ms = millis(frames);
        long hours = ms / 3_600_000;
        if (hours > 0) {
            return String.format(Locale.ROOT, "%d:%02d:%02d.%03d",
                    hours, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000);
        }
        return String.format(Locale.ROOT, "%02d:%02d.%03d", ms / 60_000, ms / 1000 % 60, ms % 1000);
    }

    static String seconds(long frames) {
        long ms = millis(frames);
        return String.format(Locale.ROOT, "%d.%03d", ms / 1000, ms % 1000);
    }

    // The editor accepts decimal seconds, M:SS.mmm and H:MM:SS.mmm.
    static long parseFrames(String field) {
        String[] parts = field.trim().replace('：', ':').replace('。', '.').split(":", -1);
        if (parts.length > 3) throw new NumberFormatException();
        long whole = 0;
        for (int i = 0; i < parts.length - 1; i++) {
            long unit = Long.parseLong(parts[i]);
            if (unit < 0 || (i > 0 && unit >= 60)) throw new NumberFormatException();
            whole = Math.addExact(Math.multiplyExact(whole, 60), unit);
        }
        String seconds = parts[parts.length - 1];
        if (!seconds.matches("(?:[0-9]+(?:\\.[0-9]{0,3})?|\\.[0-9]{1,3})")) {
            throw new NumberFormatException();
        }
        double tail = Double.parseDouble(seconds);
        if (parts.length > 1 && tail >= 60) throw new NumberFormatException();
        double frames = (whole * 60.0 + tail) * SAMPLE_RATE;
        if (frames > MAX_TIME_FRAMES) throw new NumberFormatException();
        return Math.round(frames);
    }
}
