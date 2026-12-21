package com.yinguifang.editor;

import android.content.Context;
import android.media.AudioFormat;
import android.media.MediaCodec;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.net.Uri;
import android.os.SystemClock;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.UUID;

final class MediaImport {
    private MediaImport() {}

    static Track read(Context context, Uri uri, String name, boolean recording, int color, ProjectStore store)
            throws IOException {
        File cache = null;
        MediaExtractor extractor = new MediaExtractor();
        String id = UUID.randomUUID().toString();
        File audio = store.audioFile(id);
        boolean saved = false;
        try {
            try {
                extractor.setDataSource(context, uri, null);
            } catch (IOException | IllegalArgumentException inaccessible) {
                // Some document providers expose a stream without a seekable file descriptor.
                cache = File.createTempFile("import-", ".media", context.getCacheDir());
                try (InputStream input = context.getContentResolver().openInputStream(uri);
                     FileOutputStream output = new FileOutputStream(cache)) {
                    if (input == null) throw new IOException("无法打开所选文件");
                    byte[] bytes = new byte[64 * 1024];
                    int count;
                    while ((count = input.read(bytes)) != -1) output.write(bytes, 0, count);
                }
                extractor.release();
                extractor = new MediaExtractor();
                extractor.setDataSource(cache.getAbsolutePath());
            }

            Source source = selectAudio(extractor);
            Mp4AudioEdit edit = Mp4AudioEdit.read(context, cache == null ? uri : Uri.fromFile(cache), source.format);
            if (edit != null) {
                source.format.setInteger(MediaFormat.KEY_ENCODER_DELAY, edit.delay);
                source.format.setInteger(MediaFormat.KEY_ENCODER_PADDING, 0);
            }
            String kind = recording ? "录音" : source.video ? "视频音频" : "导入音频";
            if (!store.audioDirectory.isDirectory() && !store.audioDirectory.mkdirs()) {
                throw new IOException("无法创建本地音轨文件");
            }
            Track track;
            try (PcmWriter writer = new PcmWriter(audio, edit == null ? Track.MAX_TIME_FRAMES : edit.frames)) {
                decode(extractor, source.format, writer);
                track = writer.track(id, name, kind, color);
            }
            saved = true;
            return track;
        } finally {
            extractor.release();
            if (cache != null) cache.delete();
            if (!saved) audio.delete();
        }
    }

    private static Source selectAudio(MediaExtractor extractor) throws IOException {
        MediaFormat audio = null;
        boolean video = false;
        for (int i = 0; i < extractor.getTrackCount(); i++) {
            MediaFormat format = extractor.getTrackFormat(i);
            String mime = format.getString(MediaFormat.KEY_MIME);
            if (mime == null) continue;
            if (mime.startsWith("video/")) video = true;
            if (audio == null && mime.startsWith("audio/")) {
                audio = format;
                extractor.selectTrack(i);
            }
        }
        if (audio == null) throw new IOException("所选文件没有音轨");
        return new Source(audio, video);
    }

    private static void decode(MediaExtractor extractor, MediaFormat input, PcmWriter writer) throws IOException {
        String mime = input.getString(MediaFormat.KEY_MIME);
        MediaCodec decoder = MediaCodec.createDecoderByType(mime);
        PcmInput pcm = null;
        try {
            decoder.configure(input, null, null, 0);
            decoder.start();
            boolean inputEnded = false;
            boolean outputEnded = false;
            long lastProgress = SystemClock.elapsedRealtime();
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            while (!outputEnded) {
                if (!inputEnded) {
                    int index = decoder.dequeueInputBuffer(5_000);
                    if (index >= 0) {
                        ByteBuffer buffer = decoder.getInputBuffer(index);
                        if (buffer == null) throw new IOException("无法读取音轨数据");
                        buffer.clear();
                        int bytes = extractor.readSampleData(buffer, 0);
                        if (bytes < 0) {
                            decoder.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
                            inputEnded = true;
                        } else {
                            decoder.queueInputBuffer(index, 0, bytes, extractor.getSampleTime(), 0);
                            extractor.advance();
                        }
                        lastProgress = SystemClock.elapsedRealtime();
                    }
                }
                int index = decoder.dequeueOutputBuffer(info, 5_000);
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    MediaFormat output = decoder.getOutputFormat();
                    if (pcm == null || !pcm.matches(output)) {
                        if (pcm != null) pcm.finish();
                        pcm = new PcmInput(output, writer);
                    }
                } else if (index >= 0) {
                    try {
                        if (info.size > 0 && (info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                            if (pcm == null) pcm = new PcmInput(decoder.getOutputFormat(), writer);
                            ByteBuffer bytes = decoder.getOutputBuffer(index);
                            if (bytes == null) throw new IOException("无法读取解码后的音频");
                            bytes.order(ByteOrder.nativeOrder());
                            bytes.limit(info.offset + info.size);
                            bytes.position(info.offset);
                            pcm.read(bytes);
                        }
                        outputEnded = (info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0;
                    } finally {
                        decoder.releaseOutputBuffer(index, false);
                    }
                    lastProgress = SystemClock.elapsedRealtime();
                } else if (SystemClock.elapsedRealtime() - lastProgress > 30_000) {
                    throw new IOException("音频解码超时");
                }
            }
            if (pcm != null) pcm.finish();
        } finally {
            decoder.release();
        }
    }

    private static final class Source {
        final MediaFormat format;
        final boolean video;

        Source(MediaFormat format, boolean video) {
            this.format = format;
            this.video = video;
        }
    }

    private static final class PcmInput {
        private final PcmWriter writer;
        private final int channels;
        private final int rate;
        private final int encoding;
        private final int mask;
        private final int sampleBytes;
        private final int[] channelWeightsLeft;
        private final int[] channelWeightsRight;
        private int scaleLeft = 1024;
        private int scaleRight = 1024;
        private long inputFrames;
        private long nextOutput;
        private int previousLeft;
        private int previousRight;

        PcmInput(MediaFormat format, PcmWriter writer) throws IOException {
            this.writer = writer;
            channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
            rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE);
            encoding = value(format, MediaFormat.KEY_PCM_ENCODING, AudioFormat.ENCODING_PCM_16BIT);
            mask = value(format, MediaFormat.KEY_CHANNEL_MASK, 0);
            if (channels < 1 || channels > 32 || rate <= 0) throw new IOException("不支持这条音轨的格式");
            switch (encoding) {
                case AudioFormat.ENCODING_PCM_8BIT: sampleBytes = 1; break;
                case AudioFormat.ENCODING_PCM_16BIT: sampleBytes = 2; break;
                case AudioFormat.ENCODING_PCM_24BIT_PACKED: sampleBytes = 3; break;
                case AudioFormat.ENCODING_PCM_32BIT:
                case AudioFormat.ENCODING_PCM_FLOAT: sampleBytes = 4; break;
                default: throw new IOException("不支持这条音轨的 PCM 格式");
            }
            channelWeightsLeft = new int[channels];
            channelWeightsRight = new int[channels];
            if (channels > 2) {
                buildStereoWeights();
            }
        }

        boolean matches(MediaFormat format) {
            return channels == format.getInteger(MediaFormat.KEY_CHANNEL_COUNT) &&
                    rate == format.getInteger(MediaFormat.KEY_SAMPLE_RATE) &&
                    encoding == value(format, MediaFormat.KEY_PCM_ENCODING, AudioFormat.ENCODING_PCM_16BIT) &&
                    mask == value(format, MediaFormat.KEY_CHANNEL_MASK, 0);
        }

        private static int value(MediaFormat format, String key, int fallback) {
            return format.containsKey(key) ? format.getInteger(key) : fallback;
        }

        private void buildStereoWeights() {
            int remaining = Integer.bitCount(mask) == channels ? mask : 0;
            for (int channel = 0; channel < channels; channel++) {
                int site = Integer.lowestOneBit(remaining);
                remaining &= ~site;
                if (site == 0) {
                    if (channel == 0) site = AudioFormat.CHANNEL_OUT_FRONT_LEFT;
                    else if (channel == 1) site = AudioFormat.CHANNEL_OUT_FRONT_RIGHT;
                    else if (channel == 2 && channels != 4) site = AudioFormat.CHANNEL_OUT_FRONT_CENTER;
                    else if (channel == 3 && channels >= 6) site = AudioFormat.CHANNEL_OUT_LOW_FREQUENCY;
                    else if ((channels == 5 ? channel + 1 : channel) % 2 == 0) {
                        site = AudioFormat.CHANNEL_OUT_BACK_LEFT;
                    } else site = AudioFormat.CHANNEL_OUT_BACK_RIGHT;
                }
                switch (site) {
                    case AudioFormat.CHANNEL_OUT_FRONT_LEFT: channelWeightsLeft[channel] = 1024; break;
                    case AudioFormat.CHANNEL_OUT_FRONT_RIGHT: channelWeightsRight[channel] = 1024; break;
                    case AudioFormat.CHANNEL_OUT_SIDE_LEFT:
                    case AudioFormat.CHANNEL_OUT_BACK_LEFT: channelWeightsLeft[channel] = 724; break;
                    case AudioFormat.CHANNEL_OUT_SIDE_RIGHT:
                    case AudioFormat.CHANNEL_OUT_BACK_RIGHT: channelWeightsRight[channel] = 724; break;
                    default:
                        int weight = site == AudioFormat.CHANNEL_OUT_LOW_FREQUENCY ? 362 : 724;
                        channelWeightsLeft[channel] = weight;
                        channelWeightsRight[channel] = weight;
                }
            }
            int totalLeft = 0;
            int totalRight = 0;
            for (int i = 0; i < channels; i++) {
                totalLeft += channelWeightsLeft[i];
                totalRight += channelWeightsRight[i];
            }
            scaleLeft = Math.max(1024, totalLeft);
            scaleRight = Math.max(1024, totalRight);
        }

        void read(ByteBuffer buffer) throws IOException {
            int frameBytes = sampleBytes * channels;
            while (buffer.remaining() >= frameBytes) {
                if (channels <= 2) {
                    int left = sample(buffer);
                    append(left, channels == 1 ? left : sample(buffer));
                } else {
                    int left = 0;
                    int right = 0;
                    for (int channel = 0; channel < channels; channel++) {
                        int sample = sample(buffer);
                        left += sample * channelWeightsLeft[channel];
                        right += sample * channelWeightsRight[channel];
                    }
                    append(left / scaleLeft, right / scaleRight);
                }
            }
        }

        private int sample(ByteBuffer bytes) {
            switch (encoding) {
                case AudioFormat.ENCODING_PCM_8BIT: return ((bytes.get() & 0xff) - 128) << 8;
                case AudioFormat.ENCODING_PCM_24BIT_PACKED:
                    bytes.get();
                    return (short) ((bytes.get() & 0xff) | bytes.get() << 8);
                case AudioFormat.ENCODING_PCM_32BIT: return bytes.getInt() >> 16;
                case AudioFormat.ENCODING_PCM_FLOAT:
                    return Math.round(Math.max(-1f, Math.min(1f, bytes.getFloat())) * Short.MAX_VALUE);
                default: return bytes.getShort();
            }
        }

        private void append(int left, int right) throws IOException {
            if (rate == Track.SAMPLE_RATE) {
                writer.write(left, right);
                return;
            }
            long now = inputFrames * Track.SAMPLE_RATE;
            while (nextOutput <= now) {
                int back = (int) (now - nextOutput);
                writer.write(left + (int) ((long) (previousLeft - left) * back / Track.SAMPLE_RATE),
                        right + (int) ((long) (previousRight - right) * back / Track.SAMPLE_RATE));
                nextOutput += rate;
            }
            previousLeft = left;
            previousRight = right;
            inputFrames++;
        }

        void finish() throws IOException {
            while (nextOutput < inputFrames * Track.SAMPLE_RATE) {
                writer.write(previousLeft, previousRight);
                nextOutput += rate;
            }
        }
    }
}
