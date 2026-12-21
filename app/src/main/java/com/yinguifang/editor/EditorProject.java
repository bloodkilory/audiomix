package com.yinguifang.editor;

import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import android.util.Log;

import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

final class EditorProject {
    interface Observer {
        void projectChanged();
        void projectMessage(String message);
        void exportReadyToShare(Uri uri, String displayName);
    }

    static final class ImportItem {
        final Uri uri;
        final String name;
        final File recording;

        ImportItem(Uri uri, String name, File recording) {
            this.uri = uri;
            this.name = name;
            this.recording = recording;
        }
    }

    private static EditorProject instance;

    final ProjectStore store;
    final boolean readable;
    private final Context context;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private List<Track> tracks = Collections.emptyList();
    private Map<String, SmartBlend.Profile> blendProfiles = Collections.emptyMap();
    private int profileRevision;
    private String busyMessage;
    private Observer observer;
    private String pendingMessage;
    private Uri pendingShareUri;
    private String pendingShareName;

    static EditorProject get(Context context) {
        if (instance == null) instance = new EditorProject(context.getApplicationContext());
        return instance;
    }

    private EditorProject(Context context) {
        this.context = context;
        store = new ProjectStore(context);
        boolean loaded = false;
        try {
            tracks = Collections.unmodifiableList(store.read());
            loaded = true;
        } catch (IOException problem) {
            pendingMessage = "无法读取本地工程";
            Log.e("AudioWorkbench", "Could not read the project", problem);
        }
        readable = loaded;
        if (!tracks.isEmpty()) refreshProfiles(tracks);
    }

    void attach(Observer next) {
        observer = next;
        if (pendingMessage != null) {
            observer.projectMessage(pendingMessage);
            pendingMessage = null;
        }
        if (pendingShareUri != null) {
            Uri uri = pendingShareUri;
            String name = pendingShareName;
            pendingShareUri = null;
            pendingShareName = null;
            observer.exportReadyToShare(uri, name);
        }
    }

    void detach(Observer previous) {
        if (observer == previous) observer = null;
    }

    List<Track> tracks() {
        return tracks;
    }

    String busyMessage() {
        return busyMessage;
    }

    boolean canEdit() {
        return readable && busyMessage == null;
    }

    boolean replace(Track updated) {
        if (!canEdit()) return false;
        List<Track> next = new ArrayList<>(tracks);
        for (int i = 0; i < next.size(); i++) {
            if (next.get(i).id.equals(updated.id)) {
                next.set(i, updated);
                return commit(next);
            }
        }
        return false;
    }

    void selectAll(boolean selected) {
        if (!canEdit()) return;
        List<Track> next = new ArrayList<>(tracks.size());
        for (Track track : tracks) next.add(track.withIncluded(selected));
        commit(next);
    }

    boolean remove(Track removed) {
        if (!canEdit()) return false;
        List<Track> next = new ArrayList<>(tracks);
        if (!next.removeIf(track -> track.id.equals(removed.id)) || !commit(next)) return false;
        store.audioFile(removed.id).delete();
        return true;
    }

    void add(List<ImportItem> files, int[] colors) {
        if (!canEdit() || files.isEmpty()) return;
        int initial = tracks.size();
        boolean recording = files.get(0).recording != null;
        busyMessage = recording ? "正在保存录音…" : "正在提取音轨…";
        changed();
        worker.execute(() -> {
            List<Track> imported = new ArrayList<>();
            String firstError = null;
            for (ImportItem file : files) {
                try {
                    int color = colors[(initial + imported.size()) % colors.length];
                    String name = file.name == null ? displayName(file.uri) : file.name;
                    imported.add(MediaImport.read(context, file.uri, name, file.recording != null, color, store));
                } catch (Exception error) {
                    if (firstError == null) {
                        firstError = "所选文件没有音轨".equals(error.getMessage())
                                ? "所选文件没有音轨" : "无法读取音轨，请检查音视频格式和可用空间";
                    }
                    Log.w("AudioWorkbench", "Could not import audio", error);
                } finally {
                    if (file.recording != null) file.recording.delete();
                }
            }
            String failure = firstError;
            ui.post(() -> {
                busyMessage = null;
                if (imported.isEmpty()) {
                    changed();
                    if (failure != null) message(failure);
                    return;
                }
                List<Track> next = new ArrayList<>(tracks);
                next.addAll(imported);
                if (!commit(next)) {
                    for (Track track : imported) store.audioFile(track.id).delete();
                    return;
                }
                if (failure != null) {
                    message("已添加 " + imported.size() + " 条音轨，" + (files.size() - imported.size()) + " 个文件无法导入");
                }
            });
        });
    }

    private String displayName(Uri uri) {
        try (Cursor details = context.getContentResolver().query(uri,
                new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (details != null && details.moveToFirst()) {
                String name = details.getString(0);
                if (name != null && !name.isEmpty()) {
                    int dot = name.lastIndexOf('.');
                    return dot > 0 ? name.substring(0, dot) : name;
                }
            }
        } catch (RuntimeException unavailable) {
            // A document provider can supply media without display metadata.
        }
        return "导入音轨";
    }

    long headFrames() {
        return store.headSeconds * (long) Track.SAMPLE_RATE;
    }

    long tailFrames() {
        return store.tailSeconds * (long) Track.SAMPLE_RATE;
    }

    long timelineDuration() {
        if (tracks.isEmpty()) return 0;
        long longest = 0;
        for (Track track : tracks) longest = Math.max(longest, track.duration());
        return headFrames() + longest + store.tailSeconds * (long) Track.SAMPLE_RATE;
    }

    TimelineMix mix(List<Track> audible) {
        return new TimelineMix(audible, headFrames(), timelineDuration(), store.smartBlend);
    }

    boolean smartBlend() {
        return store.smartBlend;
    }

    Map<String, SmartBlend.Profile> blendProfiles() {
        return blendProfiles;
    }

    void setSmartBlend(boolean enabled) {
        if (!canEdit() || tracks.isEmpty() || store.smartBlend == enabled) return;
        commit(tracks, store.headSeconds, store.tailSeconds, enabled);
    }

    private void refreshProfiles(List<Track> snapshot) {
        int revision = ++profileRevision;
        if (snapshot.isEmpty()) {
            blendProfiles = Collections.emptyMap();
            return;
        }
        worker.execute(() -> {
            Map<String, SmartBlend.Profile> computed = Collections.unmodifiableMap(
                    SmartBlend.analyze(store.audioDirectory, snapshot));
            ui.post(() -> {
                if (revision == profileRevision) {
                    blendProfiles = computed;
                    changed();
                }
            });
        });
    }

    void adjustSilence(boolean head, int step) {
        if (!canEdit() || tracks.isEmpty()) return;
        int current = head ? store.headSeconds : store.tailSeconds;
        if ((step < 0 && current == 0) || (step > 0 && current == Integer.MAX_VALUE)) return;
        commit(tracks, head ? current + step : store.headSeconds, head ? store.tailSeconds : current + step, store.smartBlend);
    }

    void export(List<Track> audible, Uri destination) {
        if (!canEdit() || audible.isEmpty()) return;
        TimelineMix mix = mix(audible);
        busyMessage = "正在导出 MP3…";
        changed();
        worker.execute(() -> {
            String result;
            try {
                Mp3Export.write(context, store, mix, destination);
                result = "MP3 已保存到所选位置";
            } catch (Exception | LinkageError error) {
                result = "MP3 导出失败，请检查保存位置和可用空间";
                Log.e("AudioWorkbench", "Could not export MP3", error);
            }
            String finished = result;
            ui.post(() -> {
                busyMessage = null;
                changed();
                message(finished);
            });
        });
    }

    void exportAndShare(List<Track> audible, String fileName) {
        if (!canEdit() || audible.isEmpty()) return;
        String safeName = Mp3Export.sanitizeFileName(fileName);
        if (safeName == null) {
            message("请输入有效的文件名");
            return;
        }
        TimelineMix mix = mix(audible);
        busyMessage = "正在生成分享 MP3…";
        changed();
        worker.execute(() -> {
            Uri shared = null;
            String errorText = null;
            try {
                shared = Mp3Export.writeForShare(context, store, mix, safeName);
            } catch (Exception | LinkageError error) {
                errorText = "MP3 导出失败，请检查手机可用空间";
                Log.e("AudioWorkbench", "Could not export MP3 for share", error);
            }
            Uri ready = shared;
            String failure = errorText;
            ui.post(() -> {
                busyMessage = null;
                changed();
                if (ready != null) {
                    deliverShare(ready, safeName);
                } else if (failure != null) {
                    message(failure);
                }
            });
        });
    }

    private void deliverShare(Uri uri, String displayName) {
        if (observer == null) {
            pendingShareUri = uri;
            pendingShareName = displayName;
        } else {
            observer.exportReadyToShare(uri, displayName);
        }
    }

    private boolean commit(List<Track> next) {
        return commit(next, next.isEmpty() ? 0 : store.headSeconds, next.isEmpty() ? 0 : store.tailSeconds,
                !next.isEmpty() && store.smartBlend);
    }

    private boolean commit(List<Track> next, int head, int tail, boolean blend) {
        try {
            store.save(next, head, tail, blend);
            boolean listChanged = next != tracks;
            if (listChanged) tracks = Collections.unmodifiableList(next);
            changed();
            if (listChanged) refreshProfiles(tracks);
            return true;
        } catch (IOException error) {
            Log.e("AudioWorkbench", "Could not save the project", error);
            changed();
            message("工程保存失败，请检查手机剩余空间");
            return false;
        }
    }

    private void changed() {
        if (observer != null) observer.projectChanged();
    }

    private void message(String content) {
        if (observer == null) pendingMessage = content;
        else observer.projectMessage(content);
    }
}
