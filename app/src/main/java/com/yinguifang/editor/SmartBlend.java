package com.yinguifang.editor;

import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Local offline vocal/BGM classification and studio DSP filters for Smart Blend.
 * Combines source metadata, filename cues, and fast strided PCM acoustic analysis
 * (stereo width, speech-band energy ratio, and syllabic pause modulation).
 */
final class SmartBlend {
    private static final String[] VOCAL_KEYWORDS = {
            "人声", "配音", "旁白", "朗诵", "口播", "解说", "念白", "讲话", "说话", "干声", "录音",
            "通话", "语音", "会议", "采访", "对话",
            "vocal", "voice", "speech", "talk", "mic", "narrat", "podcast", "dialog", "singer", "call", "meeting"
    };
    private static final String[] BGM_KEYWORDS = {
            "bgm", "伴奏", "背景", "配乐", "纯音乐", "音乐", "旋律", "钢琴", "吉他", "鼓点", "曲子",
            "beat", "inst", "instrumental", "music", "ost", "song", "loop", "piano", "guitar", "backing"
    };

    private static final int SLICE_COUNT = 12;
    private static final int SLICE_FRAMES = 2048;

    static final class Profile {
        final boolean vocal;
        final boolean autoDetected;
        final float vocalScore;
        final float activeRms;
        final float makeupGain;
        final String reason;

        Profile(boolean vocal, boolean autoDetected, float vocalScore, float activeRms, float makeupGain, String reason) {
            this.vocal = vocal;
            this.autoDetected = autoDetected;
            this.vocalScore = vocalScore;
            this.activeRms = activeRms;
            this.makeupGain = makeupGain;
            this.reason = reason;
        }
    }

    private SmartBlend() {}

    static Map<String, Profile> analyze(File audioDirectory, List<Track> tracks) {
        Map<String, Profile> result = new HashMap<>(tracks.size());
        if (tracks.isEmpty()) return result;

        List<Candidate> candidates = new ArrayList<>(tracks.size());
        for (Track track : tracks) {
            Acoustic metrics = measurePcm(audioDirectory, track);
            Candidate c = scoreTrack(track, metrics);
            candidates.add(c);
        }

        // Relative tie-breaker when multiple tracks are all auto-classified into a single side.
        if (candidates.size() >= 2) {
            int vocalCount = 0;
            int bgmCount = 0;
            for (Candidate c : candidates) {
                if (c.vocal) vocalCount++;
                else bgmCount++;
            }
            if (vocalCount == 0) {
                Candidate bestAuto = null;
                for (Candidate c : candidates) {
                    if (c.track.role == Track.ROLE_AUTO
                            && (bestAuto == null || c.score > bestAuto.score)) {
                        bestAuto = c;
                    }
                }
                if (bestAuto != null) {
                    bestAuto.vocal = true;
                    bestAuto.reason = "相对更偏人声特征";
                }
            } else if (bgmCount == 0) {
                Candidate lowestNonRec = null;
                for (Candidate c : candidates) {
                    if (c.track.role == Track.ROLE_AUTO && !"录音".equals(c.track.kind)
                            && (lowestNonRec == null || c.score < lowestNonRec.score)) {
                        lowestNonRec = c;
                    }
                }
                if (lowestNonRec != null) {
                    lowestNonRec.vocal = false;
                    lowestNonRec.reason = "相对更偏伴奏特征";
                }
            }
        }

        for (Candidate c : candidates) {
            float makeup = c.vocal ? vocalMakeup(c.activeRms) : bgmBaseGain(c.activeRms);
            result.put(c.track.id, new Profile(
                    c.vocal, c.track.role == Track.ROLE_AUTO, c.score, c.activeRms, makeup, c.reason));
        }
        return result;
    }

    static float vocalMakeup(float activeRms) {
        if (activeRms <= 0.004f) return 1.15f;
        return clamp(0.18f / activeRms, 0.92f, 1.80f);
    }

    static float bgmBaseGain(float activeRms) {
        if (activeRms <= 0.004f) return 0.90f;
        return clamp(0.14f / activeRms, 0.58f, 1.12f);
    }

    private static Candidate scoreTrack(Track track, Acoustic acoustic) {
        if (track.role == Track.ROLE_VOCAL) {
            return new Candidate(track, true, 10f, acoustic.activeRms, "已手动设为人声");
        }
        if (track.role == Track.ROLE_BGM) {
            return new Candidate(track, false, -10f, acoustic.activeRms, "已手动设为背景");
        }

        float score = 0f;
        String primaryReason = null;

        boolean isRecording = "录音".equals(track.kind);
        if (isRecording) {
            score += 3.2f;
            primaryReason = "麦克风录音";
        }

        String lower = track.name == null ? "" : track.name.toLowerCase(Locale.ROOT);
        boolean matchedVocalName = containsAny(lower, VOCAL_KEYWORDS);
        boolean matchedBgmName = containsAny(lower, BGM_KEYWORDS);
        if (matchedVocalName && !matchedBgmName) {
            score += 2.6f;
            if (primaryReason == null) primaryReason = "名称匹配人声";
        } else if (matchedBgmName && !matchedVocalName) {
            score -= 2.6f;
            primaryReason = "名称匹配背景乐";
        }

        if (acoustic.valid) {
            // Stereo width: mono/center-locked audio leans strongly vocal; wide stereo leans music.
            if (acoustic.sideRatio < 0.05f) score += 1.5f;
            else if (acoustic.sideRatio > 0.22f) score -= 1.5f;

            // Frequency distribution: voice sits mainly in 160Hz-3600Hz without heavy sub-bass.
            if (acoustic.voiceShare > 0.56f && acoustic.subShare < 0.22f) score += 1.4f;
            else if (acoustic.subShare > 0.34f || acoustic.voiceShare < 0.40f) score -= 1.4f;

            // Speech envelope modulation: natural phrasing has pauses; mastered BGM is dense.
            if (acoustic.pauseRatio >= 0.12f && acoustic.pauseRatio <= 0.72f) score += 0.9f;
            else if (acoustic.pauseRatio < 0.05f) score -= 0.9f;
        }

        boolean vocal = score >= 0.5f;
        if (primaryReason == null) {
            primaryReason = vocal ? "声学特征偏人声" : "声学特征偏背景乐";
        }
        return new Candidate(track, vocal, score, acoustic.activeRms, primaryReason);
    }

    private static boolean containsAny(String haystack, String[] needles) {
        for (String needle : needles) {
            if (haystack.contains(needle)) return true;
        }
        return false;
    }

    private static Acoustic measurePcm(File audioDirectory, Track track) {
        if (audioDirectory == null) return Acoustic.EMPTY;
        File file = new File(audioDirectory, track.id + ".pcm");
        if (!file.isFile()) return Acoustic.EMPTY;

        long clipFrames = Math.max(1L, track.trimEnd - track.trimStart);
        int slices = (int) Math.min(SLICE_COUNT, Math.max(1L, clipFrames / SLICE_FRAMES));
        if (slices == 0) slices = 1;
        byte[] buffer = new byte[SLICE_FRAMES * Track.FRAME_BYTES];

        double midEnergy = 0;
        double sideEnergy = 0;
        double subEnergy = 0;
        double voiceEnergy = 0;
        double highEnergy = 0;
        float[] sliceRms = new float[slices];
        int validSlices = 0;

        // 1-pole low-pass alphas for 44.1kHz band splitting (~160Hz and ~3600Hz)
        final double alphaSub = 1.0 - Math.exp(-2.0 * Math.PI * 160.0 / Track.SAMPLE_RATE);
        final double alphaVoice = 1.0 - Math.exp(-2.0 * Math.PI * 3600.0 / Track.SAMPLE_RATE);

        try (RandomAccessFile raf = new RandomAccessFile(file, "r")) {
            long fileFrames = raf.length() / Track.FRAME_BYTES;
            for (int s = 0; s < slices; s++) {
                long offsetFrames = track.trimStart + (slices == 1 ? 0
                        : (long) ((clipFrames - Math.min(clipFrames, SLICE_FRAMES)) * (s / (double) (slices - 1))));
                if (offsetFrames >= fileFrames) continue;
                int framesToRead = (int) Math.min(SLICE_FRAMES, fileFrames - offsetFrames);
                if (framesToRead <= 0) continue;
                raf.seek(offsetFrames * Track.FRAME_BYTES);
                int bytes = framesToRead * Track.FRAME_BYTES;
                raf.readFully(buffer, 0, bytes);

                double lpSub = 0;
                double lpVoice = 0;
                double localMid = 0;
                for (int i = 0; i < bytes; i += Track.FRAME_BYTES) {
                    double l = ((short) ((buffer[i] & 0xff) | (buffer[i + 1] << 8))) / 32768.0;
                    double r = ((short) ((buffer[i + 2] & 0xff) | (buffer[i + 3] << 8))) / 32768.0;
                    double mid = 0.5 * (l + r);
                    double side = 0.5 * (l - r);
                    localMid += mid * mid;
                    midEnergy += mid * mid;
                    sideEnergy += side * side;

                    lpSub += alphaSub * (mid - lpSub);
                    lpVoice += alphaVoice * (mid - lpVoice);
                    double voice = lpVoice - lpSub;
                    double high = mid - lpVoice;
                    subEnergy += lpSub * lpSub;
                    voiceEnergy += voice * voice;
                    highEnergy += high * high;
                }
                sliceRms[validSlices++] = (float) Math.sqrt(localMid / framesToRead);
            }
        } catch (IOException ignored) {
            return Acoustic.EMPTY;
        }

        if (validSlices == 0) return Acoustic.EMPTY;

        float peakSlice = 0f;
        for (int i = 0; i < validSlices; i++) peakSlice = Math.max(peakSlice, sliceRms[i]);
        if (peakSlice < 1e-4f) return Acoustic.EMPTY;

        int quietCount = 0;
        double activeSumSq = 0;
        int activeCount = 0;
        float quietThreshold = peakSlice * 0.22f;
        for (int i = 0; i < validSlices; i++) {
            if (sliceRms[i] < quietThreshold) {
                quietCount++;
            } else {
                activeSumSq += sliceRms[i] * sliceRms[i];
                activeCount++;
            }
        }

        float activeRms = activeCount > 0 ? (float) Math.sqrt(activeSumSq / activeCount) : peakSlice;
        float sideRatio = (float) Math.sqrt(sideEnergy / (midEnergy + 1e-12));
        double totalBand = subEnergy + voiceEnergy + highEnergy + 1e-12;
        float voiceShare = (float) (voiceEnergy / totalBand);
        float subShare = (float) (subEnergy / totalBand);
        float pauseRatio = quietCount / (float) validSlices;

        return new Acoustic(true, activeRms, sideRatio, voiceShare, subShare, pauseRatio);
    }

    static short softLimit(float sample) {
        final float knee = 28_000f;
        final float headroom = Short.MAX_VALUE - knee;
        float abs = Math.abs(sample);
        if (abs <= knee) return (short) Math.round(sample);
        float shaped = knee + headroom * (float) Math.tanh((abs - knee) / headroom);
        float clamped = Math.min(Short.MAX_VALUE, shaped);
        return (short) Math.round(sample < 0f ? -clamped : clamped);
    }

    private static float clamp(float value, float min, float max) {
        return Math.max(min, Math.min(max, value));
    }

    /** 1st-order stereo high-pass filter for removing low mic rumble (~85 Hz). */
    static final class HighPass {
        private final double alpha;
        private double prevX;
        private double prevY;

        HighPass(double cutoffHz, int sampleRate) {
            double rc = 1.0 / (2.0 * Math.PI * cutoffHz);
            double dt = 1.0 / sampleRate;
            alpha = rc / (rc + dt);
        }

        float process(float x) {
            double y = alpha * (prevY + x - prevX);
            prevX = x;
            prevY = y;
            return (float) y;
        }
    }

    /** Direct Form II Transposed biquad peaking EQ filter. */
    static final class PeakingEq {
        private final double b0, b1, b2, a1, a2;
        private double z1, z2;

        PeakingEq(double freqHz, double gainDb, double q, int sampleRate) {
            double a = Math.pow(10.0, gainDb / 40.0);
            double w0 = 2.0 * Math.PI * freqHz / sampleRate;
            double cosW0 = Math.cos(w0);
            double alpha = Math.sin(w0) / (2.0 * q);
            double a0 = 1.0 + alpha / a;
            b0 = (1.0 + alpha * a) / a0;
            b1 = (-2.0 * cosW0) / a0;
            b2 = (1.0 - alpha * a) / a0;
            a1 = (-2.0 * cosW0) / a0;
            a2 = (1.0 - alpha / a) / a0;
        }

        float process(float x) {
            double y = b0 * x + z1;
            z1 = b1 * x - a1 * y + z2;
            z2 = b2 * x - a2 * y;
            return (float) y;
        }
    }

    private static final class Candidate {
        final Track track;
        boolean vocal;
        final float score;
        final float activeRms;
        String reason;

        Candidate(Track track, boolean vocal, float score, float activeRms, String reason) {
            this.track = track;
            this.vocal = vocal;
            this.score = score;
            this.activeRms = activeRms;
            this.reason = reason;
        }
    }

    private static final class Acoustic {
        static final Acoustic EMPTY = new Acoustic(false, 0f, 0f, 0f, 0f, 0f);
        final boolean valid;
        final float activeRms;
        final float sideRatio;
        final float voiceShare;
        final float subShare;
        final float pauseRatio;

        Acoustic(boolean valid, float activeRms, float sideRatio, float voiceShare, float subShare, float pauseRatio) {
            this.valid = valid;
            this.activeRms = activeRms;
            this.sideRatio = sideRatio;
            this.voiceShare = voiceShare;
            this.subShare = subShare;
            this.pauseRatio = pauseRatio;
        }
    }
}
