package com.yinguifang.editor;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.os.Build;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;

import java.util.Arrays;
import java.util.List;

final class WaveformView extends View {
    interface RangeListener {
        void moved(long start, long end);
    }

    interface ClipListener {
        void started();
        void previewing(Track draft, boolean trimming);
        void committed(Track updated);
        void cancelled();
    }

    private enum Hit { EMPTY, LEFT, BODY, RIGHT }

    private final Track track;
    private final int clipInk;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Rect leftExclusion = new Rect();
    private final Rect rightExclusion = new Rect();
    private final List<Rect> exclusions = Arrays.asList(leftExclusion, rightExclusion);
    private final float density;
    private final long timelineFrames;
    private final boolean editing;
    private RangeListener rangeListener;
    private ClipListener clipListener;
    private long projectHead;
    private long projectTail;
    private long trackLaneFrames;
    private Track draft;
    private Hit hit = Hit.EMPTY;
    private final int touchSlop;
    private float downX;
    private float downY;
    private boolean consumed;
    private boolean boundaryHapticFired;
    private final Runnable longPress = () -> {
        consumed = true;
        performLongClick();
    };
    private long start;
    private long end;
    private long playhead;
    private boolean showHead;
    private boolean startHandle;
    private boolean pendingHandleTieBreak;
    private boolean dragging;

    WaveformView(Context context, Track track, long timelineFrames, boolean editing) {
        super(context);
        this.track = track;
        clipInk = Ui.trackInk(track.color);
        draft = track;
        touchSlop = ViewConfiguration.get(context).getScaledTouchSlop();
        this.timelineFrames = Math.max(1, timelineFrames);
        this.trackLaneFrames = this.timelineFrames;
        this.editing = editing;
        density = getResources().getDisplayMetrics().density;
        start = track.trimStart;
        end = track.trimEnd;
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
    }

    void setRangeListener(RangeListener listener) { rangeListener = listener; }

    void setTimelineEditor(long projectHead, long projectTail, ClipListener listener) {
        this.projectHead = Math.max(0L, projectHead);
        this.projectTail = Math.max(0L, projectTail);
        this.trackLaneFrames = TrackEditMath.trackLaneFrames(timelineFrames, this.projectHead, this.projectTail);
        clipListener = listener;
    }

    void setRange(long start, long end) {
        this.start = start;
        this.end = end;
        invalidate();
    }

    void setPlayhead(long position, boolean visible) {
        if (playhead == position && showHead == visible) return;
        playhead = position;
        showHead = visible;
        invalidate();
    }

    @Override protected void onLayout(boolean changed, int l, int t, int r, int b) {
        super.onLayout(changed, l, t, r, b);
        if (Build.VERSION.SDK_INT >= 29 && getWidth() > 0 && getHeight() > 0) {
            int band = Math.min(getWidth() / 3, Math.round(dp(28)));
            leftExclusion.set(0, 0, band, getHeight());
            rightExclusion.set(getWidth() - band, 0, getWidth(), getHeight());
            setSystemGestureExclusionRects(exclusions);
        }
    }

    @Override protected void onDraw(Canvas canvas) {
        float radius = dp(10);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(Ui.INK);
        canvas.drawRoundRect(0, 0, getWidth(), getHeight(), radius, radius, paint);

        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(dp(1));
        paint.setColor(dragging ? Ui.alpha(clipInk, 130) : 0xff1d2d5c);
        float halfStroke = dp(0.5f);
        canvas.drawRoundRect(halfStroke, halfStroke, getWidth() - halfStroke, getHeight() - halfStroke,
                radius - halfStroke, radius - halfStroke, paint);

        float left = dp(10);
        float right = getWidth() - left;
        if (right <= left) return;

        if (editing) {
            drawGrid(canvas, left, right);
            drawEdit(canvas, left, right);
        } else {
            drawTimeline(canvas, left, right);
        }
    }

    private void drawGrid(Canvas canvas, float left, float right) {
        float step = (right - left) / 4f;
        paint.setStyle(Paint.Style.STROKE);
        paint.setColor(0xff1c2b56);
        paint.setStrokeWidth(Math.max(1f, density * 0.75f));
        for (int i = 0; i <= 4; i++) {
            float x = left + i * step;
            canvas.drawLine(x, dp(6), x, getHeight() - dp(6), paint);
        }
    }

    private void drawTimeline(Canvas canvas, float left, float right) {
        float laneLeft = timelineX(0);
        float laneRight = timelineX(trackLaneFrames);

        // Visualize global head/tail silence padding zones so users see the actual movable track bounds.
        if (projectHead > 0 && laneLeft > left + 1f) {
            drawSilenceZone(canvas, left, laneLeft, true);
        }
        if (projectTail > 0 && laneRight < right - 1f) {
            drawSilenceZone(canvas, laneRight, right, false);
        }

        drawGrid(canvas, left, right);

        long sourceOrigin = draft.leading - draft.trimStart;
        float sourceStartX = timelineX(sourceOrigin);
        float sourceEndX = timelineX(sourceOrigin + track.sourceFrames);
        float startX = timelineX(draft.leading);
        float endX = timelineX(draft.audioEnd());
        boolean trimming = dragging && (hit == Hit.LEFT || hit == Hit.RIGHT);

        // When dragging trim handles, keep the to-be-trimmed and recoverable source audio visible in gray.
        if (trimming) {
            float ghostLeft = Math.max(laneLeft, Math.min(sourceStartX, Math.min(timelineX(track.leading), startX)));
            float ghostRight = Math.min(laneRight, Math.max(sourceEndX, Math.max(timelineX(track.audioEnd()), endX)));
            if (ghostRight - ghostLeft > 1f) {
                paint.setStyle(Paint.Style.FILL);
                paint.setColor(Ui.alpha(Ui.TRIM_GHOST, 34));
                canvas.drawRoundRect(ghostLeft, dp(5), ghostRight, getHeight() - dp(5), dp(6), dp(6), paint);
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeWidth(dp(0.8f));
                paint.setColor(Ui.alpha(Ui.TRIM_GHOST, 100));
                canvas.drawRoundRect(ghostLeft, dp(5), ghostRight, getHeight() - dp(5), dp(6), dp(6), paint);

                canvas.save();
                canvas.clipRect(ghostLeft, 0, ghostRight, getHeight());
                barsAnchored(canvas, sourceStartX, sourceEndX, ghostLeft, ghostRight, Ui.TRIM_GHOST);
                canvas.restore();
            }
        }

        // Active kept clip fill + anchored waveform bars (zero bar shimmer during trim)
        float visibleStart = Math.max(laneLeft, startX);
        float visibleEnd = Math.min(laneRight, endX);
        int ink = track.included ? clipInk : Ui.alpha(clipInk, 165);
        if (visibleEnd - visibleStart > 0.5f) {
            if (trimming) {
                // Mask ghost bars cleanly underneath the active selection window.
                paint.setStyle(Paint.Style.FILL);
                paint.setColor(Ui.INK);
                canvas.drawRect(visibleStart, dp(4.5f), visibleEnd, getHeight() - dp(4.5f), paint);
            }
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Ui.alpha(clipInk, track.included ? (dragging ? 66 : 48) : (dragging ? 44 : 24)));
            canvas.drawRoundRect(visibleStart, dp(5), visibleEnd, getHeight() - dp(5), dp(6), dp(6), paint);

            canvas.save();
            canvas.clipRect(visibleStart, 0, visibleEnd, getHeight());
            barsAnchored(canvas, sourceStartX, sourceEndX, visibleStart, visibleEnd, ink);
            canvas.restore();

            if (dragging) {
                paint.setStyle(Paint.Style.FILL);
                paint.setColor(clipInk);
                canvas.drawRect(visibleStart, dp(5), visibleEnd, dp(6.4f), paint);
                canvas.drawRect(visibleStart, getHeight() - dp(6.4f), visibleEnd, getHeight() - dp(5), paint);
            }
        }

        // Trim handles
        boolean leftActive = dragging && hit == Hit.LEFT;
        boolean rightActive = dragging && hit == Hit.RIGHT;
        if (endX - startX >= dp(28)) {
            handle(canvas, startX, leftActive);
            handle(canvas, endX, rightActive);
        } else {
            // For very short clips leave the lower half free to grab the body.
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(leftActive ? Ui.TEXT : clipInk);
            canvas.drawRoundRect(startX - dp(5), dp(4), startX + dp(1.5f), dp(18), dp(2.5f), dp(2.5f), paint);
            paint.setColor(rightActive ? Ui.TEXT : clipInk);
            canvas.drawRoundRect(endX - dp(1.5f), dp(4), endX + dp(5), dp(18), dp(2.5f), dp(2.5f), paint);
        }

        if (showHead) {
            float x = scale(Math.min(timelineFrames, playhead), left, right, timelineFrames);
            paint.setStyle(Paint.Style.STROKE);
            paint.setColor(Ui.alpha(Ui.ACCENT, 95));
            paint.setStrokeWidth(dp(3));
            canvas.drawLine(x, dp(3), x, getHeight() - dp(3), paint);
            paint.setColor(Ui.TEXT);
            paint.setStrokeWidth(dp(1.2f));
            canvas.drawLine(x, dp(3), x, getHeight() - dp(3), paint);
        }
    }

    private void drawSilenceZone(Canvas canvas, float fromX, float toX, boolean head) {
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(Ui.alpha(Ui.SILENCE_ZONE, 115));
        canvas.drawRoundRect(fromX, dp(5), toX, getHeight() - dp(5), dp(4), dp(4), paint);
        float boundaryX = head ? toX : fromX;
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(dp(1));
        paint.setColor(Ui.alpha(Ui.SUBTLE, 150));
        canvas.drawLine(boundaryX, dp(5), boundaryX, getHeight() - dp(5), paint);
    }

    private void drawEdit(Canvas canvas, float left, float right) {
        float trimLeft = scale(start, left, right, track.sourceFrames);
        float trimRight = scale(end, left, right, track.sourceFrames);
        barsAnchored(canvas, left, right, left, right, Ui.TRIM_GHOST);
        if (trimRight - trimLeft > 0.5f) {
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Ui.INK);
            canvas.drawRect(trimLeft, dp(5.5f), trimRight, getHeight() - dp(5.5f), paint);
            paint.setColor(Ui.alpha(clipInk, 44));
            canvas.drawRect(trimLeft, dp(6), trimRight, getHeight() - dp(6), paint);
            canvas.save();
            canvas.clipRect(trimLeft, 0, trimRight, getHeight());
            barsAnchored(canvas, left, right, trimLeft, trimRight, clipInk);
            canvas.restore();
        }
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(clipInk);
        canvas.drawRect(trimLeft, dp(6), trimRight, dp(7.4f), paint);
        canvas.drawRect(trimLeft, getHeight() - dp(7.4f), trimRight, getHeight() - dp(6), paint);
        handle(canvas, trimLeft, dragging && startHandle);
        handle(canvas, trimRight, dragging && !startHandle);
    }

    private void handle(Canvas canvas, float x, boolean active) {
        float halfW = dp(active ? 4.8f : 4f);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(active ? Ui.TEXT : clipInk);
        canvas.drawRoundRect(x - halfW, dp(5), x + halfW, getHeight() - dp(5), dp(3.5f), dp(3.5f), paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setColor(Ui.INK);
        paint.setStrokeCap(Paint.Cap.ROUND);
        paint.setStrokeWidth(dp(1.2f));
        canvas.drawLine(x, getHeight() / 2f - dp(7), x, getHeight() / 2f + dp(7), paint);
        paint.setStrokeCap(Paint.Cap.BUTT);
    }

    private float timelineX(long localFrame) {
        return scale(projectHead + localFrame, dp(10), getWidth() - dp(10), timelineFrames);
    }

    /**
     * Draw waveform peaks anchored to the full source span [sourceFrom, sourceTo],
     * iterating only over bars visible inside [visibleFrom, visibleTo].
     * This guarantees zero horizontal shimmer when dragging trim handles.
     */
    private void barsAnchored(Canvas canvas, float sourceFrom, float sourceTo,
                              float visibleFrom, float visibleTo, int color) {
        float totalWidth = sourceTo - sourceFrom;
        if (totalWidth <= 0.5f || visibleTo <= visibleFrom || track.peaks.length == 0) return;
        float barStep = dp(3);
        int totalCount = Math.max(1, (int) (totalWidth / barStep));
        double stepPx = totalWidth / (double) totalCount;
        int firstBar = Math.max(0, (int) Math.floor((visibleFrom - sourceFrom) / stepPx) - 1);
        int lastBar = Math.min(totalCount - 1, (int) Math.ceil((visibleTo - sourceFrom) / stepPx) + 1);
        if (lastBar < firstBar) return;

        float middle = getHeight() / 2f;
        float maximum = middle - dp(9);
        paint.setStyle(Paint.Style.STROKE);
        paint.setColor(color);
        paint.setStrokeWidth(dp(1.6f));
        paint.setStrokeCap(Paint.Cap.ROUND);
        for (int i = firstBar; i <= lastBar; i++) {
            long a = (long) (track.sourceFrames * (i / (double) totalCount));
            long b = (long) (track.sourceFrames * ((i + 1) / (double) totalCount));
            int low = (int) Math.min(track.peaks.length - 1, Math.max(0L, a / track.peakFrames));
            int high = (int) Math.min(track.peaks.length - 1, Math.max(a, b - 1) / track.peakFrames);
            int peak = 0;
            for (int j = low; j <= high; j++) peak = Math.max(peak, track.peaks[j]);
            float height = Math.max(dp(0.9f), (float) Math.sqrt(peak / 32768.0) * maximum);
            float x = (float) (sourceFrom + (i + 0.5) * stepPx);
            canvas.drawLine(x, middle - height, x, middle + height, paint);
        }
        paint.setStrokeCap(Paint.Cap.BUTT);
    }

    @Override public boolean onTouchEvent(MotionEvent event) {
        if (editing && rangeListener != null) return adjustRange(event);
        if (!isEnabled() || clipListener == null) return false;
        float x = event.getX();
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                downX = x;
                downY = event.getY();
                hit = hitTest(x, downY);
                consumed = false;
                dragging = false;
                boundaryHapticFired = false;
                draft = track;
                postDelayed(longPress, ViewConfiguration.getLongPressTimeout());
                return true;
            case MotionEvent.ACTION_MOVE:
                float dx = x - downX;
                float dy = event.getY() - downY;
                if (!dragging && !consumed && Math.max(Math.abs(dx), Math.abs(dy)) > touchSlop) {
                    removeCallbacks(longPress);
                    if (Math.abs(dx) <= Math.abs(dy) || hit == Hit.EMPTY) {
                        consumed = true;
                    } else if (hit == Hit.BODY && !TrackEditMath.canSlideBody(track, trackLaneFrames)) {
                        // Track fills the entire lane: lock horizontal sliding cleanly without toggling selection.
                        consumed = true;
                        performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK);
                    } else {
                        dragging = true;
                        getParent().requestDisallowInterceptTouchEvent(true);
                        performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK);
                        clipListener.started();
                    }
                }
                if (dragging) previewDrag(x);
                return true;
            case MotionEvent.ACTION_UP:
                removeCallbacks(longPress);
                if (dragging) {
                    previewDrag(x);
                    Track result = draft;
                    finishGesture(false);
                    if (result.leading != track.leading || result.trimStart != track.trimStart
                            || result.trimEnd != track.trimEnd || result.trailing != track.trailing) {
                        clipListener.committed(result);
                    } else {
                        clipListener.cancelled();
                    }
                } else if (!consumed) {
                    performClick();
                }
                return true;
            case MotionEvent.ACTION_CANCEL:
            case MotionEvent.ACTION_POINTER_DOWN:
                if (dragging) {
                    finishGesture(true);
                } else {
                    removeCallbacks(longPress);
                }
                consumed = true;
                return true;
            default:
                return true;
        }
    }

    private Hit hitTest(float x, float y) {
        float left = timelineX(track.leading);
        float right = timelineX(track.audioEnd());
        if (x < left - dp(14) || x > right + dp(14)) return Hit.EMPTY;
        if (right - left < dp(32) && y >= getHeight() / 2f) return Hit.BODY;
        float innerGrip = Math.min(dp(10), (right - left) / 3.5f);
        if (x <= left + innerGrip) return Hit.LEFT;
        if (x >= right - innerGrip) return Hit.RIGHT;
        return Hit.BODY;
    }

    private void previewDrag(float x) {
        long delta = Math.round((x - downX) / (double) Math.max(1f, getWidth() - dp(20)) * timelineFrames);
        Track next;
        switch (hit) {
            case LEFT:
                next = TrackEditMath.dragLeft(track, delta, trackLaneFrames);
                break;
            case RIGHT:
                next = TrackEditMath.dragRight(track, delta, trackLaneFrames);
                break;
            case BODY:
                next = TrackEditMath.dragBody(track, delta, trackLaneFrames);
                break;
            default:
                return;
        }
        boolean hitLimit = (hit == Hit.LEFT && (next.trimStart - track.trimStart) != delta)
                || (hit == Hit.RIGHT && (next.trimEnd - track.trimEnd) != delta)
                || (hit == Hit.BODY && (next.leading - track.leading) != delta);
        if (hitLimit && !boundaryHapticFired) {
            performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK);
            boundaryHapticFired = true;
        } else if (!hitLimit) {
            boundaryHapticFired = false;
        }
        draft = next;
        if (clipListener != null) clipListener.previewing(draft, hit == Hit.LEFT || hit == Hit.RIGHT);
        invalidate();
    }

    private void finishGesture(boolean notifyCancel) {
        removeCallbacks(longPress);
        if (dragging && getParent() != null) getParent().requestDisallowInterceptTouchEvent(false);
        dragging = false;
        draft = track;
        if (notifyCancel && clipListener != null) clipListener.cancelled();
        invalidate();
    }

    @Override protected void onDetachedFromWindow() {
        removeCallbacks(longPress);
        super.onDetachedFromWindow();
    }

    private boolean adjustRange(MotionEvent event) {
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                downX = event.getX();
                downY = event.getY();
                float left = dp(10);
                float right = getWidth() - left;
                float leftHandle = scale(start, left, right, track.sourceFrames);
                float rightHandle = scale(end, left, right, track.sourceFrames);
                pendingHandleTieBreak = false;
                if (Math.abs(rightHandle - leftHandle) < dp(6)) {
                    pendingHandleTieBreak = true;
                    startHandle = downX < leftHandle;
                } else if (downX <= leftHandle) {
                    startHandle = true;
                } else if (downX >= rightHandle) {
                    startHandle = false;
                } else {
                    startHandle = Math.abs(downX - leftHandle) <= Math.abs(downX - rightHandle);
                }
                dragging = false;
                consumed = false;
                return true;
            case MotionEvent.ACTION_MOVE:
                float dx = event.getX() - downX;
                float dy = event.getY() - downY;
                if (!dragging && !consumed && Math.max(Math.abs(dx), Math.abs(dy)) > touchSlop) {
                    if (Math.abs(dx) <= Math.abs(dy)) {
                        consumed = true;
                    } else {
                        if (pendingHandleTieBreak) startHandle = dx < 0;
                        getParent().requestDisallowInterceptTouchEvent(true);
                        dragging = true;
                        performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK);
                        move(event.getX());
                    }
                } else if (dragging) {
                    move(event.getX());
                }
                return true;
            case MotionEvent.ACTION_UP:
                if (dragging) {
                    move(event.getX());
                } else if (!consumed) {
                    performClick();
                }
                dragging = false;
                if (getParent() != null) getParent().requestDisallowInterceptTouchEvent(false);
                invalidate();
                return true;
            case MotionEvent.ACTION_CANCEL:
                dragging = false;
                if (getParent() != null) getParent().requestDisallowInterceptTouchEvent(false);
                invalidate();
                return true;
            default:
                return true;
        }
    }

    private void move(float x) {
        long frame = frameAt(x, track.sourceFrames);
        if (startHandle) start = TrackEditMath.clampEditStart(frame, end, track);
        else end = TrackEditMath.clampEditEnd(frame, start, track);
        rangeListener.moved(start, end);
        invalidate();
    }

    @Override public boolean performClick() { return super.performClick(); }

    private long frameAt(float x, long frames) {
        double fraction = (x - dp(10)) / Math.max(1f, getWidth() - dp(20));
        return Math.round(Math.max(0, Math.min(1, fraction)) * frames);
    }

    private float scale(long frame, float left, float right, long frames) {
        return left + (right - left) * (float) (frame / (double) frames);
    }

    private float dp(float size) { return size * density; }
}
