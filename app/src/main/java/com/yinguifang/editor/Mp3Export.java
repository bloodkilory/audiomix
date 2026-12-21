package com.yinguifang.editor;

import android.content.Context;
import android.net.Uri;
import android.provider.DocumentsContract;

import com.github.axet.lamejni.Lame;

import java.io.BufferedOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.util.Locale;

final class Mp3Export {
    private static final int BIT_RATE_HINT = 192;
    private static final int VBR_QUALITY = 3;
    private static final int MAX_BASE_NAME_LENGTH = 80;
    private static final long SHARE_TTL_MS = 3_600_000L;

    private Mp3Export() {}

    /**
     * Clean a user-entered file name into a safe single-segment ".mp3" file name.
     * Returns null if nothing usable remains after stripping illegal characters.
     */
    static String sanitizeFileName(String raw) {
        if (raw == null) return null;
        String base = raw.trim();
        while (base.toLowerCase(Locale.ROOT).endsWith(".mp3")) {
            base = base.substring(0, base.length() - 4).trim();
        }
        StringBuilder clean = new StringBuilder(base.length());
        boolean lastSpace = false;
        for (int i = 0; i < base.length(); i++) {
            char c = base.charAt(i);
            if (c < 0x20 || c == 0x7f || c == '/' || c == '\\' || c == ':'
                    || c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|') {
                continue;
            }
            if (Character.isWhitespace(c)) {
                if (!lastSpace && clean.length() > 0) {
                    clean.append(' ');
                    lastSpace = true;
                }
            } else {
                clean.append(c);
                lastSpace = false;
            }
        }
        String normalized = clean.toString().trim();
        while (normalized.contains("..")) normalized = normalized.replace("..", ".");
        while (normalized.startsWith(".")) normalized = normalized.substring(1).trim();
        while (normalized.endsWith(".")) normalized = normalized.substring(0, normalized.length() - 1).trim();
        if (normalized.isEmpty()) return null;
        if (normalized.length() > MAX_BASE_NAME_LENGTH) {
            normalized = normalized.substring(0, MAX_BASE_NAME_LENGTH).trim();
        }
        return normalized.isEmpty() ? null : normalized + ".mp3";
    }

    static Uri writeForShare(Context context, ProjectStore store, TimelineMix mix, String rawFileName)
            throws IOException {
        String fileName = sanitizeFileName(rawFileName);
        if (fileName == null) throw new IOException("无效的文件名");
        File shareDir = ShareProvider.shareDirectory(context);
        if (!shareDir.isDirectory() && !shareDir.mkdirs()) {
            throw new IOException("无法创建分享缓存目录");
        }
        pruneOldShares(shareDir);
        File target = new File(shareDir, fileName);
        File temporary = File.createTempFile("share-", ".part", shareDir);
        boolean moved = false;
        try {
            encode(store.audioDirectory, mix, temporary);
            if (target.exists() && !target.delete()) {
                throw new IOException("无法更新分享文件");
            }
            if (temporary.renameTo(target)) {
                moved = true;
            } else {
                try (FileInputStream in = new FileInputStream(temporary);
                     FileOutputStream out = new FileOutputStream(target)) {
                    byte[] buffer = new byte[64 * 1024];
                    int count;
                    while ((count = in.read(buffer)) != -1) out.write(buffer, 0, count);
                }
                moved = true;
            }
            return ShareProvider.uriFor(context, fileName);
        } finally {
            if (!moved || temporary.exists()) temporary.delete();
        }
    }

    private static void pruneOldShares(File shareDir) {
        File[] existing = shareDir.listFiles();
        if (existing == null) return;
        long cutoff = System.currentTimeMillis() - SHARE_TTL_MS;
        for (File file : existing) {
            if (file.isFile() && file.lastModified() < cutoff) file.delete();
        }
    }

    static void write(Context context, ProjectStore store, TimelineMix mix, Uri destination) throws IOException {
        File temporary = null;
        boolean saved = false;
        try {
            temporary = File.createTempFile("mix-", ".mp3", context.getCacheDir());
            encode(store.audioDirectory, mix, temporary);
            try (FileInputStream source = new FileInputStream(temporary);
                 OutputStream output = context.getContentResolver().openOutputStream(destination, "wt")) {
                if (output == null) throw new IOException("无法写入所选位置");
                byte[] buffer = new byte[64 * 1024];
                int count;
                while ((count = source.read(buffer)) != -1) output.write(buffer, 0, count);
            }
            saved = true;
        } finally {
            if (temporary != null) temporary.delete();
            if (!saved) {
                try {
                    DocumentsContract.deleteDocument(context.getContentResolver(), destination);
                } catch (Exception ignored) {
                    // The document provider may disallow deleting its newly created file.
                }
            }
        }
    }

    static void encode(File directory, TimelineMix mix, File file) throws IOException {
        if (mix.audible.isEmpty()) throw new IOException("请选择要导出的音轨");
        byte[] header;
        try (PcmMixer mixer = new PcmMixer(directory, mix, 0);
             BufferedOutputStream output = new BufferedOutputStream(new FileOutputStream(file))) {
            short[] input = new short[PcmMixer.BLOCK_FRAMES * Track.CHANNELS];
            Lame encoder = new Lame();
            encoder.open(Track.CHANNELS, Track.SAMPLE_RATE, BIT_RATE_HINT, VBR_QUALITY);
            try {
                int count;
                while ((count = mixer.read(input)) > 0) {
                    output.write(encoder.encode(input, 0, count * Track.CHANNELS));
                }
                output.write(encoder.encode(input, 0, 0));
            } finally {
                header = encoder.close();
            }
        }
        if (file.length() == 0) throw new IOException("MP3 编码失败");
        // LAME reserves the first frame for a seek table and the exact gapless duration.
        if (header.length > 0 && header.length <= file.length()) {
            try (RandomAccessFile output = new RandomAccessFile(file, "rw")) {
                output.write(header);
            }
        }
    }
}
