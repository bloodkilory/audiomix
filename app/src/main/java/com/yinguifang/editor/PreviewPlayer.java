package com.yinguifang.editor;

import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;

import java.io.File;
import java.io.IOException;

final class PreviewPlayer {
    static final AudioAttributes ATTRIBUTES = new AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build();

    interface Listener {
        void finished(Exception error);
    }

    private final Handler ui = new Handler(Looper.getMainLooper());
    private Run active;

    void start(File directory, TimelineMix mix, long start, Listener listener) {
        stop();
        active = new Run(directory, mix, start, listener);
        active.thread.start();
    }

    long position() {
        return active == null ? 0 : active.position;
    }

    void stop() {
        if (active != null) {
            active.thread.interrupt();
            active = null;
        }
    }

    private final class Run implements Runnable {
        final File directory;
        final TimelineMix mix;
        final long start;
        final Listener listener;
        final Thread thread = new Thread(this, "audio-preview");
        volatile long position;

        Run(File directory, TimelineMix mix, long start, Listener listener) {
            this.directory = directory;
            this.mix = mix;
            this.start = start;
            this.position = start;
            this.listener = listener;
        }

        @Override public void run() {
            Exception failure = null;
            AudioTrack output = null;
            try (PcmMixer mixer = new PcmMixer(directory, mix, start)) {
                int minimum = AudioTrack.getMinBufferSize(Track.SAMPLE_RATE,
                        AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT);
                if (minimum <= 0) throw new IOException("无法打开音频输出");
                output = new AudioTrack.Builder().setAudioAttributes(ATTRIBUTES)
                        .setAudioFormat(new AudioFormat.Builder()
                                .setSampleRate(Track.SAMPLE_RATE).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                                .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
                        .setBufferSizeInBytes(Math.max(minimum, PcmMixer.BLOCK_FRAMES * Track.FRAME_BYTES * 2))
                        .setTransferMode(AudioTrack.MODE_STREAM).build();
                if (output.getState() != AudioTrack.STATE_INITIALIZED) {
                    throw new IOException("无法打开音频输出");
                }
                if (Build.VERSION.SDK_INT >= 31) output.setStartThresholdInFrames(1);
                output.play();
                stream(mixer, output);
            } catch (InterruptedException stopped) {
                return;
            } catch (Exception error) {
                failure = error;
            } finally {
                if (output != null) {
                    try {
                        output.pause();
                        output.flush();
                    } catch (IllegalStateException ignored) {
                        // The audio route may have been closed while the track was playing.
                    }
                    output.release();
                }
            }
            Exception result = failure;
            ui.post(() -> {
                if (active == this) {
                    active = null;
                    listener.finished(result);
                }
            });
        }

        private void stream(PcmMixer mixer, AudioTrack output) throws IOException, InterruptedException {
            short[] block = new short[PcmMixer.BLOCK_FRAMES * Track.CHANNELS];
            long samplesWritten = 0;
            long head = 0;
            long lastProgress = SystemClock.elapsedRealtime();
            int remaining = 0;
            int offset = 0;
            int padding = 0;
            boolean endOfInput = false;
            while (!endOfInput || head < samplesWritten / Track.CHANNELS) {
                if (Thread.interrupted()) throw new InterruptedException();
                if (remaining == 0 && !endOfInput) {
                    remaining = mixer.read(block) * Track.CHANNELS;
                    offset = 0;
                    endOfInput = remaining == 0;
                    if (endOfInput && Build.VERSION.SDK_INT < 31) {
                        // Older AudioTracks may wait for an entire buffer before starting a very short clip.
                        padding = (int) Math.max(0, output.getBufferSizeInFrames() * (long) Track.CHANNELS -
                                samplesWritten);
                        if (padding > 0) java.util.Arrays.fill(block, (short) 0);
                    }
                }
                int accepted = 0;
                if (remaining > 0) {
                    accepted = output.write(block, offset, remaining, AudioTrack.WRITE_NON_BLOCKING);
                    if (accepted < 0) throw new IOException("音频输出已断开");
                    remaining -= accepted;
                    offset += accepted;
                    samplesWritten += accepted;
                } else if (padding > 0) {
                    accepted = output.write(block, 0, Math.min(padding, block.length), AudioTrack.WRITE_NON_BLOCKING);
                    if (accepted < 0) throw new IOException("音频输出已断开");
                    padding -= accepted;
                }
                long nextHead = (head & ~0xffff_ffffL) | Integer.toUnsignedLong(output.getPlaybackHeadPosition());
                if (nextHead < head) nextHead += 1L << 32;
                if (nextHead > head || accepted > 0) lastProgress = SystemClock.elapsedRealtime();
                head = Math.min(nextHead, samplesWritten / Track.CHANNELS);
                position = start + head;
                if (SystemClock.elapsedRealtime() - lastProgress > 8_000) {
                    throw new IOException("音频输出超时");
                }
                if (accepted == 0 && (!endOfInput || head < samplesWritten / Track.CHANNELS)) Thread.sleep(5);
            }
        }
    }
}
