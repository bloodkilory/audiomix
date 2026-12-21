package com.yinguifang.editor;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.LinearGradient;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.SweepGradient;
import android.graphics.drawable.Drawable;
import android.os.SystemClock;
import android.util.StateSet;

/**
 * Prismatic white-core rim glow inspired by dark luminous studio buttons.
 * Poised crisp border when idle; orbits smoothly at 60fps while the selected mix is playing.
 */
final class PlaybackRim extends Drawable {
    private static final long ORBIT_MS = 2800L;
    private static final long FRAME_MS = 16L;
    private static final float[] HALO_INSETS = {0.8f, 1.5f, 2.2f};
    private static final float[] HALO_WIDTHS = {4.2f, 2.6f, 1.6f};
    private static final int[] HALO_ALPHAS = {34, 82, 200};

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float density;
    private final Matrix spin = new Matrix();
    private final RectF rect = new RectF();
    private final Runnable refresh = this::invalidateSelf;
    private SweepGradient prism;
    private SweepGradient whiteCore;
    private LinearGradient interiorFill;
    private boolean playing;
    private int opacity = 255;

    PlaybackRim(Context context) {
        density = context.getResources().getDisplayMetrics().density;
    }

    @Override protected void onBoundsChange(Rect bounds) {
        if (bounds.isEmpty()) return;
        float cx = bounds.exactCenterX();
        float cy = bounds.exactCenterY();
        prism = new SweepGradient(cx, cy,
                new int[]{
                        0xffff3d8b, // Hot Pink
                        0xffffffff, // Specular White
                        0xff38e8ff, // Electric Cyan
                        0xff3b82f6, // Royal Blue
                        0xffa855f7, // Prism Violet
                        0xffffffff, // Specular White
                        0xffffcb6b, // Warm Gold Refraction
                        0xffff3d8b  // Wrap to Hot Pink
                },
                new float[]{0f, 0.12f, 0.25f, 0.40f, 0.56f, 0.68f, 0.84f, 1f});
        whiteCore = new SweepGradient(cx, cy,
                new int[]{
                        0x55ffffff,
                        0xffffffff,
                        0x44ffffff,
                        0x33ffffff,
                        0xffffffff,
                        0x55ffffff
                },
                new float[]{0f, 0.14f, 0.34f, 0.54f, 0.70f, 1f});
        interiorFill = new LinearGradient(bounds.left, bounds.top, bounds.left, bounds.bottom,
                0xff121d42, 0xff080e21, Shader.TileMode.CLAMP);
    }

    @Override public boolean isStateful() { return true; }

    @Override protected boolean onStateChange(int[] state) {
        boolean active = StateSet.stateSetMatches(new int[]{android.R.attr.state_activated}, state);
        if (active == playing) return false;
        playing = active;
        unscheduleSelf(refresh);
        invalidateSelf();
        return true;
    }

    @Override public boolean setVisible(boolean visible, boolean restart) {
        if (!visible) unscheduleSelf(refresh);
        return super.setVisible(visible, restart);
    }

    @Override public void draw(Canvas canvas) {
        Rect b = getBounds();
        if (prism == null || whiteCore == null || b.isEmpty()) return;
        boolean moving = playing && ValueAnimator.areAnimatorsEnabled();
        float angle = moving ? (SystemClock.uptimeMillis() % ORBIT_MS) * 360f / ORBIT_MS : 22f;
        float cx = b.exactCenterX();
        float cy = b.exactCenterY();
        spin.setRotate(angle, cx, cy);
        prism.setLocalMatrix(spin);
        whiteCore.setLocalMatrix(spin);

        float radius = 14f * density;
        float boost = playing ? 1f : 0.62f;

        // Soft layered chromatic outer bloom (hardware-accelerated without BlurMaskFilter clipping)
        paint.setStyle(Paint.Style.STROKE);
        paint.setShader(prism);
        paint.setColor(0xffffffff);
        for (int i = 0; i < HALO_INSETS.length; i++) {
            float inset = HALO_INSETS[i] * density;
            paint.setStrokeWidth(HALO_WIDTHS[i] * density);
            paint.setAlpha(Math.min(255, Math.round(opacity * HALO_ALPHAS[i] * boost / 255f)));
            rect.set(b.left + inset, b.top + inset, b.right - inset, b.bottom - inset);
            canvas.drawRoundRect(rect, Math.max(0f, radius - inset), Math.max(0f, radius - inset), paint);
        }

        // Deep midnight navy button body
        float bodyInset = 2.6f * density;
        float bodyRadius = Math.max(0f, radius - bodyInset);
        paint.setStyle(Paint.Style.FILL);
        paint.setShader(interiorFill);
        paint.setAlpha(opacity);
        rect.set(b.left + bodyInset, b.top + bodyInset, b.right - bodyInset, b.bottom - bodyInset);
        canvas.drawRoundRect(rect, bodyRadius, bodyRadius, paint);

        // Crisp white-hot specular core border right on the rim
        paint.setStyle(Paint.Style.STROKE);
        paint.setShader(whiteCore);
        paint.setStrokeWidth(1.25f * density);
        paint.setAlpha(Math.min(255, Math.round(opacity * (playing ? 255 : 195) / 255f)));
        float coreInset = 2.3f * density;
        rect.set(b.left + coreInset, b.top + coreInset, b.right - coreInset, b.bottom - coreInset);
        canvas.drawRoundRect(rect, Math.max(0f, radius - coreInset), Math.max(0f, radius - coreInset), paint);

        paint.setShader(null);
        if (moving && isVisible()) scheduleSelf(refresh, SystemClock.uptimeMillis() + FRAME_MS);
    }

    @Override public void setAlpha(int value) { opacity = value; invalidateSelf(); }
    @Override public void setColorFilter(ColorFilter filter) { paint.setColorFilter(filter); invalidateSelf(); }
    @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
}
