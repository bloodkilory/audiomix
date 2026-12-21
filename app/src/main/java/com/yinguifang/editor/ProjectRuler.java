package com.yinguifang.editor;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.widget.SeekBar;

import java.util.Arrays;
import java.util.List;

/** Native seek control with a cached peak envelope for the project's actual clip positions. */
final class ProjectRuler extends SeekBar {
    private final int[] selected = new int[160];
    private final int[] all = new int[selected.length];
    private final Paint pen = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float density;
    private boolean hasAudio;

    ProjectRuler(Context context) {
        super(context);
        density = getResources().getDisplayMetrics().density;
        int inset = Ui.dp(context, 6);
        setPadding(inset, 0, inset, 0);
        setLayoutDirection(LAYOUT_DIRECTION_LTR);
    }

    void setProject(List<Track> tracks, long head, long duration) {
        Arrays.fill(all, 0);
        Arrays.fill(selected, 0);
        hasAudio = duration > 0 && !tracks.isEmpty();
        if (hasAudio) {
            for (Track track : tracks) {
                for (int i = 0; i < track.peaks.length; i++) {
                    long source = i * (long) track.peakFrames;
                    long first = Math.max(source, track.trimStart);
                    long end = Math.min(source + track.peakFrames, track.trimEnd);
                    if (first >= end) continue;
                    long origin = head + track.leading - track.trimStart;
                    int from = bin(origin + first, duration);
                    int to = bin(origin + end - 1, duration);
                    for (int j = from; j <= to; j++) {
                        all[j] = Math.max(all[j], track.peaks[i]);
                        if (track.included) selected[j] = Math.max(selected[j], track.peaks[i]);
                    }
                }
            }
        }
        invalidate();
    }

    private int bin(long frame, long duration) {
        return Math.max(0, Math.min(all.length - 1, (int) (frame / (double) duration * all.length)));
    }

    @Override protected synchronized void onDraw(Canvas canvas) {
        float left = getPaddingLeft(), right = getWidth() - getPaddingRight();
        if (right <= left) return;
        float middle = getHeight() * .44f;
        float cursor = left + (right - left) * (getProgress() / (float) getMax());

        // Center axis line
        pen.setStyle(Paint.Style.STROKE);
        pen.setStrokeCap(Paint.Cap.ROUND);
        pen.setStrokeWidth(density);
        pen.setColor(hasAudio ? 0xff2b3f75 : 0xff1f2f5c);
        canvas.drawLine(left, middle, right, middle, pen);

        // Precision ruler ticks along bottom edge
        for (int i = 0; i <= 40; i++) {
            float x = left + (right - left) * i / 40f;
            float bottom = getHeight() - 3 * density;
            boolean major = i % 5 == 0;
            pen.setColor(major ? (hasAudio ? 0xff4f67ab : 0xff2b3d70) : (hasAudio ? 0xff2d4178 : 0xff1e2d57));
            canvas.drawLine(x, bottom - (major ? 4.5f : 2.2f) * density, x, bottom, pen);
        }

        if (!hasAudio) return;

        // Cached project peak envelope
        float step = (right - left) / all.length;
        pen.setStrokeWidth(Math.max(1.2f, step * .68f));
        for (int i = 0; i < all.length; i++) {
            if (all[i] == 0) continue;
            float x = left + (i + .5f) * step;
            peak(canvas, x, middle, all[i], 0xff364c85);
            if (selected[i] != 0) {
                peak(canvas, x, middle, selected[i], x <= cursor ? Ui.ACCENT : 0xffdce7ff);
            }
        }

        // Playhead indicator: subtle Hot Pink glow + crisp Pure White needle
        float half = (isPressed() ? 2.6f : 1.5f) * density;
        pen.setStyle(Paint.Style.FILL);
        pen.setColor(Ui.alpha(Ui.ACCENT, isPressed() ? 130 : 80));
        float halo = half + 2.4f * density;
        canvas.drawRoundRect(cursor - halo, 3 * density, cursor + halo, getHeight() - 5 * density, halo, halo, pen);
        pen.setColor(Ui.TEXT);
        canvas.drawRoundRect(cursor - half, 4 * density, cursor + half, getHeight() - 6 * density, half, half, pen);
        pen.setColor(Ui.ACCENT);
        canvas.drawCircle(cursor, 4.8f * density, (isPressed() ? 3.4f : 2.6f) * density, pen);
    }

    private void peak(Canvas canvas, float x, float y, int amplitude, int color) {
        float height = Math.max(density, (float) Math.sqrt(amplitude / 32768.0) * (y - 5 * density));
        pen.setColor(color);
        canvas.drawLine(x, y - height, x, y + height, pen);
    }
}
