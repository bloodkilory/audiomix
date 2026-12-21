package com.yinguifang.editor;

import android.content.Context;
import android.util.AtomicFile;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.json.JSONTokener;

import java.io.File;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

final class ProjectStore {
    final File audioDirectory;
    private final AtomicFile index;

    int headSeconds;
    int tailSeconds;
    boolean smartBlend;

    ProjectStore(Context context) {
        File directory = new File(context.getFilesDir(), "project");
        audioDirectory = new File(directory, "audio");
        index = new AtomicFile(new File(directory, "tracks.json"));
    }

    List<Track> read() throws IOException {
        byte[] bytes;
        try {
            bytes = index.readFully();
        } catch (FileNotFoundException missing) {
            return new ArrayList<>();
        }
        try {
            List<Track> tracks = new ArrayList<>();
            Object saved = new JSONTokener(new String(bytes, StandardCharsets.UTF_8)).nextValue();
            JSONArray items;
            if (saved instanceof JSONArray) {
                items = (JSONArray) saved; // Version 1 stored the array directly.
            } else if (saved instanceof JSONObject) {
                JSONObject project = (JSONObject) saved;
                items = project.getJSONArray("tracks");
                headSeconds = Math.max(0, project.getInt("headSeconds"));
                tailSeconds = Math.max(0, project.getInt("tailSeconds"));
                smartBlend = project.optBoolean("smartBlend", false);
            } else {
                throw new IOException("无法读取工程");
            }
            for (int i = 0; i < items.length(); i++) {
                JSONObject item = items.getJSONObject(i);
                String id = UUID.fromString(item.getString("id")).toString();
                long frames = item.getLong("frames");
                File audio = audioFile(id);
                if (frames <= 0 || frames > Track.MAX_TIME_FRAMES || audio.length() != frames * Track.FRAME_BYTES) {
                    continue;
                }
                JSONArray wave = item.getJSONArray("peaks");
                int[] peaks = new int[wave.length()];
                for (int j = 0; j < peaks.length; j++) peaks[j] = wave.getInt(j);
                tracks.add(new Track(id, item.getString("name"), item.getString("kind"),
                        item.getInt("color"), frames, item.getInt("peakFrames"), peaks,
                        item.getLong("start"), item.getLong("end"),
                        item.getLong("leading"), item.getLong("trailing"),
                        item.optBoolean("included", true),
                        item.optInt("volume", Track.DEFAULT_VOLUME),
                        item.optInt("role", Track.ROLE_AUTO)));
            }
            return tracks;
        } catch (JSONException | IllegalArgumentException invalid) {
            throw new IOException("无法读取工程", invalid);
        }
    }

    void save(List<Track> tracks, int head, int tail, boolean blend) throws IOException {
        JSONObject project = new JSONObject();
        JSONArray items = new JSONArray();
        try {
            for (Track track : tracks) {
                JSONArray peaks = new JSONArray();
                for (int peak : track.peaks) peaks.put(peak);
                items.put(new JSONObject()
                        .put("id", track.id).put("name", track.name)
                        .put("kind", track.kind).put("color", track.color)
                        .put("frames", track.sourceFrames).put("peakFrames", track.peakFrames)
                        .put("peaks", peaks).put("start", track.trimStart).put("end", track.trimEnd)
                        .put("leading", track.leading).put("trailing", track.trailing)
                        .put("included", track.included)
                        .put("volume", track.volume)
                        .put("role", track.role));
            }
            project.put("tracks", items)
                    .put("headSeconds", head)
                    .put("tailSeconds", tail)
                    .put("smartBlend", blend);
        } catch (JSONException invalid) {
            throw new IOException("无法保存工程", invalid);
        }
        FileOutputStream output = index.startWrite();
        try {
            output.write(project.toString().getBytes(StandardCharsets.UTF_8));
            index.finishWrite(output);
            headSeconds = head;
            tailSeconds = tail;
            smartBlend = blend;
        } catch (IOException failure) {
            index.failWrite(output);
            throw failure;
        }
    }

    File audioFile(String id) {
        return new File(audioDirectory, id + ".pcm");
    }
}
