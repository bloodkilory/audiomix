package com.yinguifang.editor;

import java.io.BufferedOutputStream;
import java.io.Closeable;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.Arrays;

final class PcmWriter implements Closeable {
    private final BufferedOutputStream stream;
    private final long frameLimit;
    private final byte[] buffer = new byte[32 * 1024];
    private final int[] peaks = new int[2048];
    private int offset;
    private int bucketFrames = 256;
    private long frames;

    PcmWriter(File target, long frameLimit) throws IOException {
        stream = new BufferedOutputStream(new FileOutputStream(target), buffer.length);
        this.frameLimit = frameLimit;
    }

    void write(int left, int right) throws IOException {
        if (frames == frameLimit) return;
        if (offset == buffer.length) flush();
        buffer[offset++] = (byte) left;
        buffer[offset++] = (byte) (left >> 8);
        buffer[offset++] = (byte) right;
        buffer[offset++] = (byte) (right >> 8);

        if (frames / bucketFrames == peaks.length) {
            int half = peaks.length / 2;
            for (int i = 0; i < half; i++) peaks[i] = Math.max(peaks[i * 2], peaks[i * 2 + 1]);
            Arrays.fill(peaks, half, peaks.length, 0);
            bucketFrames *= 2;
        }
        int bucket = (int) (frames / bucketFrames);
        peaks[bucket] = Math.max(peaks[bucket], Math.max(Math.abs(left), Math.abs(right)));
        frames++;
    }

    Track track(String id, String name, String kind, int color) throws IOException {
        if (frames == 0) throw new IOException("音轨没有可用的音频");
        int used = (int) ((frames - 1) / bucketFrames + 1);
        return new Track(id, name, kind, color, frames, bucketFrames, Arrays.copyOf(peaks, used),
                0, frames, 0, 0, false);
    }

    private void flush() throws IOException {
        stream.write(buffer, 0, offset);
        offset = 0;
    }

    @Override public void close() throws IOException {
        try (BufferedOutputStream ignored = stream) {
            flush();
        }
    }
}
