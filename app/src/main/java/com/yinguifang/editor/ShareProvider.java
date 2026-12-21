package com.yinguifang.editor;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.MediaStore;
import android.provider.OpenableColumns;

import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.util.List;

/**
 * Security-hardened read-only ContentProvider for sharing exported MP3 files
 * without external AndroidX FileProvider dependencies.
 */
public final class ShareProvider extends ContentProvider {
    private static final String DIRECTORY_NAME = "shared";
    private static final String MIME_MP3 = "audio/mpeg";
    private static final String[] DEFAULT_COLUMNS = {
            OpenableColumns.DISPLAY_NAME,
            OpenableColumns.SIZE
    };

    static File shareDirectory(Context context) {
        return new File(context.getCacheDir(), DIRECTORY_NAME);
    }

    static Uri uriFor(Context context, String fileName) {
        return new Uri.Builder()
                .scheme("content")
                .authority(context.getPackageName() + ".share")
                .appendPath(fileName)
                .build();
    }

    @Override public boolean onCreate() {
        return true;
    }

    @Override public String getType(Uri uri) {
        return MIME_MP3;
    }

    @Override public String[] getStreamTypes(Uri uri, String mimeTypeFilter) {
        if (mimeTypeFilter == null || "*/*".equals(mimeTypeFilter)
                || "audio/*".equals(mimeTypeFilter) || MIME_MP3.equals(mimeTypeFilter)) {
            return new String[]{MIME_MP3};
        }
        return null;
    }

    @Override public Cursor query(Uri uri, String[] projection, String selection,
                                  String[] selectionArgs, String sortOrder) {
        File file;
        try {
            file = resolve(uri);
        } catch (FileNotFoundException missing) {
            return null;
        }
        String[] columns = projection != null && projection.length > 0 ? projection : DEFAULT_COLUMNS;
        Object[] row = new Object[columns.length];
        for (int i = 0; i < columns.length; i++) {
            String col = columns[i];
            if (OpenableColumns.DISPLAY_NAME.equals(col)) {
                row[i] = file.getName();
            } else if (OpenableColumns.SIZE.equals(col)) {
                row[i] = file.length();
            } else if (MediaStore.MediaColumns.MIME_TYPE.equals(col)) {
                row[i] = MIME_MP3;
            } else {
                row[i] = null;
            }
        }
        MatrixCursor cursor = new MatrixCursor(columns, 1);
        cursor.addRow(row);
        return cursor;
    }

    @Override public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (!"r".equals(mode)) {
            throw new SecurityException("Read-only share provider");
        }
        return ParcelFileDescriptor.open(resolve(uri), ParcelFileDescriptor.MODE_READ_ONLY);
    }

    private File resolve(Uri uri) throws FileNotFoundException {
        Context context = getContext();
        if (context == null || uri == null) throw new FileNotFoundException("Missing context or URI");
        List<String> segments = uri.getPathSegments();
        if (segments == null || segments.size() != 1) {
            throw new FileNotFoundException("Invalid share path");
        }
        String name = segments.get(0);
        if (name == null || name.isEmpty() || name.contains("/") || name.contains("\\")
                || name.contains("..") || name.indexOf('\0') >= 0
                || !name.toLowerCase(java.util.Locale.ROOT).endsWith(".mp3")) {
            throw new FileNotFoundException("Invalid share file name");
        }
        try {
            File base = shareDirectory(context).getCanonicalFile();
            File target = new File(base, name).getCanonicalFile();
            if (!base.equals(target.getParentFile()) || !target.isFile()) {
                throw new FileNotFoundException("Shared file not found");
            }
            return target;
        } catch (IOException error) {
            throw new FileNotFoundException("Could not resolve shared file");
        }
    }

    @Override public Uri insert(Uri uri, ContentValues values) {
        throw new UnsupportedOperationException("Read-only");
    }

    @Override public int delete(Uri uri, String selection, String[] selectionArgs) {
        throw new UnsupportedOperationException("Read-only");
    }

    @Override public int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) {
        throw new UnsupportedOperationException("Read-only");
    }
}
