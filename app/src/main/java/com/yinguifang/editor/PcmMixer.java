package com.yinguifang.editor;

import java.io.Closeable;
import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;

final class PcmMixer implements Closeable {
    static final int BLOCK_FRAMES = 2048;

    // Smart Blend sidechain auto-ducking constants (44.1 kHz)
    private static final float BGM_IDLE_GAIN = 0.72f;
    private static final float BGM_DUCK_GAIN = 0.22f;
    private static final float VOCAL_FLOOR = 0.016f;
    private static final float VOCAL_FULL_DUCK = 0.052f;
    private static final int HOLD_FRAMES = (int) (0.140 * Track.SAMPLE_RATE); // 140ms syllable hold
    private static final float ENV_ATTACK = (float) (1.0 - Math.exp(-1.0 / (0.010 * Track.SAMPLE_RATE)));
    private static final float ENV_RELEASE = (float) (1.0 - Math.exp(-1.0 / (0.045 * Track.SAMPLE_RATE)));
    private static final float DUCK_ATTACK = (float) (1.0 - Math.exp(-1.0 / (0.022 * Track.SAMPLE_RATE)));
    private static final float DUCK_RELEASE = (float) (1.0 - Math.exp(-1.0 / (0.260 * Track.SAMPLE_RATE)));

    private final List<Source> sources = new ArrayList<>();
    private final byte[] scratch = new byte[BLOCK_FRAMES * Track.FRAME_BYTES];
    private final float[] vocalBus = new float[BLOCK_FRAMES * Track.CHANNELS];
    private final float[] bgmBus = new float[BLOCK_FRAMES * Track.CHANNELS];
    private final long end;
    private final long headFrames;
    private final boolean smartBlend;
    private final boolean hasVocal;
    private final boolean hasBgm;
    private long position;

    // Sidechain ducking state carried continuously across blocks
    private float vocalEnv;
    private int holdRemaining;
    private float duckGain = BGM_IDLE_GAIN;

    // Bus EQ filters when Smart Blend is active
    private final SmartBlend.HighPass vocalHpL = new SmartBlend.HighPass(85.0, Track.SAMPLE_RATE);
    private final SmartBlend.HighPass vocalHpR = new SmartBlend.HighPass(85.0, Track.SAMPLE_RATE);
    private final SmartBlend.PeakingEq vocalPresenceL = new SmartBlend.PeakingEq(2800.0, 2.8, 0.85, Track.SAMPLE_RATE);
    private final SmartBlend.PeakingEq vocalPresenceR = new SmartBlend.PeakingEq(2800.0, 2.8, 0.85, Track.SAMPLE_RATE);
    private final SmartBlend.PeakingEq bgmPocketL = new SmartBlend.PeakingEq(2400.0, -3.0, 0.90, Track.SAMPLE_RATE);
    private final SmartBlend.PeakingEq bgmPocketR = new SmartBlend.PeakingEq(2400.0, -3.0, 0.90, Track.SAMPLE_RATE);

    PcmMixer(File directory, TimelineMix mix, long start) throws IOException {
        end = mix.duration;
        headFrames = mix.headFrames;
        smartBlend = mix.smartBlend;
        position = Math.max(0, Math.min(start, end));
        Map<String, SmartBlend.Profile> profiles = smartBlend
                ? SmartBlend.analyze(directory, mix.audible) : null;
        boolean foundVocal = false;
        boolean foundBgm = false;
        try {
            for (Track track : mix.audible) {
                SmartBlend.Profile profile = profiles == null ? null : profiles.get(track.id);
                boolean isVocal = profile != null && profile.vocal;
                float autoGain = profile != null ? profile.makeupGain : 1f;
                if (smartBlend) {
                    if (isVocal) foundVocal = true;
                    else foundBgm = true;
                }
                sources.add(new Source(track,
                        new RandomAccessFile(new File(directory, track.id + ".pcm"), "r"),
                        isVocal, track.gain() * autoGain));
            }
        } catch (IOException error) {
            close();
            throw error;
        }
        hasVocal = foundVocal;
        hasBgm = foundBgm;
    }

    int read(short[] output) throws IOException {
        int frames = (int) Math.min(end - position, BLOCK_FRAMES);
        if (frames == 0) return 0;
        int samples = frames * Track.CHANNELS;
        Arrays.fill(vocalBus, 0, samples, 0f);
        if (smartBlend) Arrays.fill(bgmBus, 0, samples, 0f);

        long local = position - headFrames;
        for (Source source : sources) {
            Track track = source.track;
            if (source.gain <= 0f) continue;
            long first = Math.max(local, track.leading);
            long last = Math.min(local + frames, track.audioEnd());
            if (last <= first) continue;
            long sourceOffset = (track.trimStart + first - track.leading) * Track.FRAME_BYTES;
            int count = (int) (last - first) * Track.FRAME_BYTES;
            if (source.file.getFilePointer() != sourceOffset) source.file.seek(sourceOffset);
            source.file.readFully(scratch, 0, count);
            float[] targetBus = !smartBlend || source.vocal ? vocalBus : bgmBus;
            int target = (int) (first - local) * Track.CHANNELS;
            float gain = source.gain;
            for (int i = 0; i < count; i += Short.BYTES) {
                short raw = (short) ((scratch[i] & 0xff) | (scratch[i + 1] << 8));
                targetBus[target++] += raw * gain;
            }
        }

        if (!smartBlend) {
            for (int i = 0; i < samples; i++) {
                output[i] = SmartBlend.softLimit(vocalBus[i]);
            }
        } else {
            for (int f = 0; f < frames; f++) {
                int idx = f * 2;
                float vL = 0f;
                float vR = 0f;
                if (hasVocal) {
                    vL = vocalPresenceL.process(vocalHpL.process(vocalBus[idx]));
                    vR = vocalPresenceR.process(vocalHpR.process(vocalBus[idx + 1]));
                }

                float bL = 0f;
                float bR = 0f;
                if (hasBgm) {
                    float rawBL = bgmBus[idx];
                    float rawBR = bgmBus[idx + 1];
                    if (hasVocal) {
                        float vocalLevel = Math.max(Math.abs(vL), Math.abs(vR)) / 32768f;
                        if (vocalLevel > vocalEnv) {
                            vocalEnv += ENV_ATTACK * (vocalLevel - vocalEnv);
                        } else {
                            vocalEnv += ENV_RELEASE * (vocalLevel - vocalEnv);
                        }

                        if (vocalLevel >= VOCAL_FLOOR) {
                            holdRemaining = HOLD_FRAMES;
                        } else if (holdRemaining > 0) {
                            holdRemaining--;
                        }

                        float targetDuck;
                        if (vocalEnv >= VOCAL_FULL_DUCK) {
                            targetDuck = BGM_DUCK_GAIN;
                        } else if (vocalEnv > VOCAL_FLOOR) {
                            float t = (vocalEnv - VOCAL_FLOOR) / (VOCAL_FULL_DUCK - VOCAL_FLOOR);
                            targetDuck = BGM_IDLE_GAIN + t * (BGM_DUCK_GAIN - BGM_IDLE_GAIN);
                        } else if (holdRemaining > 0) {
                            targetDuck = duckGain;
                        } else {
                            targetDuck = BGM_IDLE_GAIN;
                        }

                        float rate = targetDuck < duckGain ? DUCK_ATTACK : DUCK_RELEASE;
                        duckGain += rate * (targetDuck - duckGain);

                        bL = bgmPocketL.process(rawBL) * duckGain;
                        bR = bgmPocketR.process(rawBR) * duckGain;
                    } else {
                        bL = rawBL;
                        bR = rawBR;
                    }
                }

                output[idx] = SmartBlend.softLimit(vL + bL);
                output[idx + 1] = SmartBlend.softLimit(vR + bR);
            }
        }
        position += frames;
        return frames;
    }

    @Override public void close() {
        for (Source source : sources) {
            try {
                source.file.close();
            } catch (IOException ignored) {
                // Readers have no buffered writes to commit.
            }
        }
        sources.clear();
    }

    private static final class Source {
        final Track track;
        final RandomAccessFile file;
        final boolean vocal;
        final float gain;

        Source(Track track, RandomAccessFile file, boolean vocal, float gain) {
            this.track = track;
            this.file = file;
            this.vocal = vocal;
            this.gain = gain;
        }
    }
}
