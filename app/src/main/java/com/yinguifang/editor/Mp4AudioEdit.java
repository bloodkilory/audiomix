package com.yinguifang.editor;

import android.content.Context;
import android.content.res.AssetFileDescriptor;
import android.media.MediaFormat;
import android.net.Uri;

import java.io.FileInputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;

final class Mp4AudioEdit {
    final int delay;
    final long frames;

    private Mp4AudioEdit(int delay, long frames) {
        this.delay = delay;
        this.frames = frames;
    }

    static Mp4AudioEdit read(Context context, Uri uri, MediaFormat audio) {
        if (!MediaFormat.MIMETYPE_AUDIO_AAC.equals(audio.getString(MediaFormat.KEY_MIME)) ||
                !audio.containsKey(MediaFormat.KEY_ENCODER_DELAY) ||
                !audio.containsKey(MediaFormat.KEY_TRACK_ID)) {
            return null;
        }
        try (AssetFileDescriptor descriptor = context.getContentResolver().openAssetFileDescriptor(uri, "r")) {
            if (descriptor == null) return null;
            try (FileInputStream input = descriptor.createInputStream()) {
                FileChannel channel = input.getChannel();
                long start = descriptor.getStartOffset();
                long length = descriptor.getDeclaredLength();
                long available = channel.size() - start;
                long end = start + (length < 0 ? available : Math.min(length, available));
                Box moov = find(channel, start, end, 0x6d6f6f76); // moov
                if (moov == null) return null;
                int trackId = audio.getInteger(MediaFormat.KEY_TRACK_ID);
                int sampleRate = audio.getInteger(MediaFormat.KEY_SAMPLE_RATE);
                for (long offset = moov.data; offset < moov.end; ) {
                    Box track = box(channel, offset, moov.end);
                    offset = track.end;
                    if (track.type != 0x7472616b) continue; // trak
                    Box header = find(channel, track.data, track.end, 0x746b6864); // tkhd
                    if (header != null && headerValue(channel, header) == Integer.toUnsignedLong(trackId)) {
                        return readEdit(channel, moov, track, sampleRate,
                                audio.getInteger(MediaFormat.KEY_ENCODER_DELAY));
                    }
                }
            }
        } catch (IOException | RuntimeException unavailable) {
            // The native extractor still handles containers or providers we cannot inspect.
        }
        return null;
    }

    private static Mp4AudioEdit readEdit(FileChannel channel, Box movie, Box track, int sampleRate,
                                         int reportedDelay)
            throws IOException {
        Box edits = find(channel, track.data, track.end, 0x65647473); // edts
        Box media = find(channel, track.data, track.end, 0x6d646961); // mdia
        if (edits == null || media == null) return null;
        Box list = find(channel, edits.data, edits.end, 0x656c7374); // elst
        Box mediaHeader = find(channel, media.data, media.end, 0x6d646864); // mdhd
        Box movieHeader = find(channel, movie.data, movie.end, 0x6d766864); // mvhd
        if (list == null || mediaHeader == null || movieHeader == null) return null;

        int version = read(channel, list, 0, 1).get() & 0xff;
        if (version > 1 || read(channel, list, 4, 4).getInt() != 1) return null;
        ByteBuffer edit = read(channel, list, 8, version == 1 ? 20 : 12);
        long duration = version == 1 ? edit.getLong() : Integer.toUnsignedLong(edit.getInt());
        long mediaStart = version == 1 ? edit.getLong() : edit.getInt();
        if (duration <= 0 || mediaStart < 0 || edit.getInt() != 0x00010000) return null;

        // elst uses the movie timescale for duration and the track timescale for media time.
        // Some Android extractors scale both fields using the movie timescale.
        long mediaTimescale = headerValue(channel, mediaHeader);
        long movieTimescale = headerValue(channel, movieHeader);
        if (mediaTimescale == 0 || movieTimescale == 0 || sampleRate <= 0) return null;
        long delay = Math.round(mediaStart * (double) sampleRate / mediaTimescale);
        long movieScaledDelay = Math.round(mediaStart * (double) sampleRate / movieTimescale);
        if (reportedDelay == delay || reportedDelay != movieScaledDelay) return null;
        long frames = Math.round(duration * (double) Track.SAMPLE_RATE / movieTimescale);
        if (delay > Integer.MAX_VALUE || frames < 1 || frames > Track.MAX_TIME_FRAMES) return null;
        return new Mp4AudioEdit((int) delay, frames);
    }

    private static long headerValue(FileChannel channel, Box header) throws IOException {
        int version = read(channel, header, 0, 1).get() & 0xff;
        if (version > 1) throw new IOException("Unsupported MP4 header");
        return Integer.toUnsignedLong(read(channel, header, version == 1 ? 20 : 12, 4).getInt());
    }

    private static Box find(FileChannel channel, long start, long end, int type) throws IOException {
        for (long offset = start; offset < end; ) {
            Box child = box(channel, offset, end);
            if (child.type == type) return child;
            offset = child.end;
        }
        return null;
    }

    private static Box box(FileChannel channel, long offset, long parentEnd) throws IOException {
        if (parentEnd - offset < 8) throw new IOException("Incomplete MP4 box");
        ByteBuffer header = read(channel, offset, 8);
        long size = Integer.toUnsignedLong(header.getInt());
        int type = header.getInt();
        int headerSize = 8;
        if (size == 1 && parentEnd - offset >= 16) {
            size = read(channel, offset + 8, 8).getLong();
            headerSize = 16;
        } else if (size == 0) {
            size = parentEnd - offset;
        }
        if (size < headerSize || size > parentEnd - offset) throw new IOException("Invalid MP4 box size");
        return new Box(type, offset + headerSize, offset + size);
    }

    private static ByteBuffer read(FileChannel channel, Box box, int offset, int size) throws IOException {
        if (box.end - box.data < offset + size) throw new IOException("Incomplete MP4 metadata");
        return read(channel, box.data + offset, size);
    }

    private static ByteBuffer read(FileChannel channel, long offset, int size) throws IOException {
        ByteBuffer buffer = ByteBuffer.allocate(size);
        while (buffer.hasRemaining()) {
            if (channel.read(buffer, offset + buffer.position()) <= 0) throw new IOException("Incomplete MP4 data");
        }
        ((java.nio.Buffer) buffer).flip();
        return buffer;
    }

    private static final class Box {
        final int type;
        final long data;
        final long end;

        Box(int type, long data, long end) {
            this.type = type;
            this.data = data;
            this.end = end;
        }
    }
}
