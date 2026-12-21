package com.yinguifang.editor;

import android.animation.ObjectAnimator;
import android.animation.ValueAnimator;
import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.Button;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

final class Ui {
    // Deep Navy + Pure White + Hot Pink studio palette (60-30-10 discipline)
    static final int BG = 0xff0b132b;
    static final int NAVY = 0xff0f1b3d;
    static final int PANEL = 0xff121e42;
    static final int SHEET = 0xff16244d;
    static final int SECONDARY_FILL = 0xff1d2f63;
    static final int BORDER = 0xff253768;
    static final int BORDER_STRONG = 0xff364d8a;
    static final int TEXT = 0xffffffff;
    static final int MUTED = 0xff99aad4;
    static final int SUBTLE = 0xff6375a6;
    static final int ACCENT = 0xffff3d8b;
    static final int ACCENT_FILL = 0xffeb2e7c;
    static final int ON_ACCENT = 0xffffffff;
    static final int WHITE_KEY = 0xffffffff;
    static final int ON_WHITE_KEY = 0xff0f1b3d;
    static final int INK = 0xff080e21;
    static final int ON_INK = 0xffffffff;
    static final int ON_INK_MUTED = 0xff99aad4;
    static final int TRIM_GHOST = 0xff4c5e8c;
    static final int SILENCE_ZONE = 0xff1b2b59;
    static final int RED = 0xffff5c7a;
    static final int DANGER_FILL = 0xffd92b4b;

    static final int[] TRACK_COLORS = {
            0xffff3d8b, // Hot Pink (signature)
            0xff38d6ff, // Electric Cyan
            0xffa78bfa, // Luminous Violet
            0xffffb347, // Warm Amber Gold
            0xff34e89e  // Crisp Mint Emerald
    };

    static int trackInk(int color) {
        // Map legacy v1 & v2 saved swatches to the current studio palette.
        switch (color) {
            case 0xffbfabff:
            case 0xff69c6ff: return TRACK_COLORS[0];
            case 0xff81dcc5:
            case 0xffff9565: return TRACK_COLORS[1];
            case 0xfff5c58f:
            case 0xff95d6ab: return TRACK_COLORS[2];
            case 0xff8fc8fa:
            case 0xffffce6f: return TRACK_COLORS[3];
            case 0xffef9bc2:
            case 0xffb5a7ff: return TRACK_COLORS[4];
            default: return color;
        }
    }

    static final Typeface MEDIUM = Typeface.create("sans-serif-medium", Typeface.NORMAL);
    static final Typeface HEAVY = Typeface.create("sans-serif", Typeface.BOLD);
    static final Typeface MONO = Typeface.create("monospace", Typeface.NORMAL);

    private Ui() {}

    enum Style { PRIMARY, WHITE_KEY, SECONDARY, OUTLINE, PLAIN, DANGER_LINK, DANGER, INK_KEY, PLAY_KEY, RECORD_KEY }
    enum Icon {
        PLAY, PAUSE, STOP, MIC, RECORD_LIGHT, FILE, EXPORT, SHARE, CUT, DOTS,
        CHECK, CHECK_FILLED, BOX, WAVE, CLOSE, PLUS, MINUS, HEAD, TAIL, TRASH,
        SPARK, VOLUME, MUTE, MUSIC
    }

    static int dp(Context context, float size) {
        return Math.round(size * context.getResources().getDisplayMetrics().density);
    }

    static int alpha(int color, int opacity) {
        return (color & 0x00ffffff) | (opacity << 24);
    }

    static LinearLayout column(Context context) {
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        return layout;
    }

    static LinearLayout row(Context context) {
        LinearLayout layout = new LinearLayout(context);
        layout.setGravity(Gravity.CENTER_VERTICAL);
        return layout;
    }

    static TextView text(Context context, String content, int size, int color) {
        TextView view = new TextView(context);
        view.setText(content);
        view.setTextSize(size);
        view.setTextColor(color);
        view.setIncludeFontPadding(false);
        return view;
    }

    static HorizontalScrollView panText(TextView text) {
        HorizontalScrollView scroller = new HorizontalScrollView(text.getContext());
        text.setSingleLine(true);
        scroller.setHorizontalScrollBarEnabled(false);
        scroller.setFillViewport(true);
        scroller.setFocusable(false);
        scroller.addView(text, -2, -2);
        return scroller;
    }

    // Line breaks fall between complete instructions or values as the window gets narrower.
    static final class Phrases extends TextView {
        private String[] parts;
        Phrases(Context context, int sp, int color, String... parts) {
            super(context);
            setTextSize(sp);
            setTextColor(color);
            setIncludeFontPadding(false);
            setParts(parts);
        }

        void setParts(String... next) {
            parts = next;
            requestLayout();
        }

        @Override protected void onMeasure(int widthSpec, int heightSpec) {
            int available = MeasureSpec.getMode(widthSpec) == MeasureSpec.UNSPECIFIED ? Integer.MAX_VALUE :
                    MeasureSpec.getSize(widthSpec) - getPaddingLeft() - getPaddingRight();
            StringBuilder lines = new StringBuilder();
            float width = 0;
            String separator = "  ·  ";
            float space = getPaint().measureText(separator);
            for (String part : parts) {
                float needed = getPaint().measureText(part);
                if (lines.length() > 0) {
                    if (width + space + needed > available) {
                        lines.append('\n');
                        width = 0;
                    } else {
                        lines.append(separator);
                        width += space;
                    }
                }
                lines.append(part);
                width += needed;
            }
            if (!lines.toString().contentEquals(getText())) setText(lines);
            super.onMeasure(widthSpec, heightSpec);
        }
    }

    // Prefer the full-size timecode. Only an unusually long number needs fitting on its own line.
    static final class Readout extends TextView {
        private final float preferredPx;

        Readout(Context context, int sp, int color) {
            super(context);
            setTextSize(sp);
            preferredPx = getTextSize();
            setTypeface(MONO);
            setTextColor(color);
            setSingleLine(true);
            setIncludeFontPadding(false);
            setGravity(Gravity.CENTER_VERTICAL);
        }

        @Override protected void onMeasure(int widthSpec, int heightSpec) {
            float natural = getPaint().measureText(getText().toString()) * preferredPx / getTextSize();
            int padding = getPaddingLeft() + getPaddingRight();
            if (MeasureSpec.getMode(widthSpec) == MeasureSpec.UNSPECIFIED) {
                int width = (int) Math.ceil(natural) + padding + 1;
                int height = (int) Math.ceil(getLineHeight() * preferredPx / getTextSize()) +
                        getPaddingTop() + getPaddingBottom();
                setMeasuredDimension(Math.max(getMinimumWidth(), width),
                        resolveSize(Math.max(getMinimumHeight(), height), heightSpec));
                return;
            }
            float px = preferredPx;
            int width = MeasureSpec.getSize(widthSpec) - padding;
            if (width > 1 && natural > width - 1) px *= (width - 1) / natural;
            if (Math.abs(getTextSize() - px) > .1f) setTextSize(TypedValue.COMPLEX_UNIT_PX, px);
            super.onMeasure(widthSpec, heightSpec);
        }
    }

    static void padding(View view, int horizontal, int vertical) {
        Context context = view.getContext();
        view.setPadding(dp(context, horizontal), dp(context, vertical), dp(context, horizontal), dp(context, vertical));
    }

    static GradientDrawable shape(Context context, int color, int corners, int stroke) {
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(color);
        shape.setCornerRadius(dp(context, corners));
        if (stroke != Color.TRANSPARENT) shape.setStroke(dp(context, 1), stroke);
        return shape;
    }

    static void gap(LinearLayout parent, int dp) {
        View spacer = new View(parent.getContext());
        int size = dp(parent.getContext(), dp);
        if (parent.getOrientation() == LinearLayout.VERTICAL) parent.addView(spacer, 1, size);
        else parent.addView(spacer, size, 1);
    }

    static void fillGap(LinearLayout row) {
        row.addView(new View(row.getContext()), new LinearLayout.LayoutParams(0, 1, 1));
    }

    static class Action extends LinearLayout {
        private final TextView label;
        final ImageView icon;
        private final int foreground;

        Action(Context context, String text, Icon symbol, Style style) {
            super(context);
            setOrientation(HORIZONTAL);
            setGravity(Gravity.CENTER);
            setFocusable(true);
            setClickable(true);
            int fill;
            int stroke = Color.TRANSPARENT;
            int radius = 14;
            switch (style) {
                case PRIMARY:
                    fill = ACCENT_FILL;
                    foreground = ON_ACCENT;
                    break;
                case WHITE_KEY:
                    fill = WHITE_KEY;
                    foreground = ON_WHITE_KEY;
                    radius = 24;
                    break;
                case DANGER_LINK:
                    fill = Color.TRANSPARENT;
                    foreground = RED;
                    break;
                case DANGER:
                    fill = DANGER_FILL;
                    foreground = ON_ACCENT;
                    break;
                case INK_KEY:
                    fill = SECONDARY_FILL;
                    foreground = ON_INK;
                    stroke = BORDER_STRONG;
                    break;
                case RECORD_KEY:
                    fill = 0xff1c1738;
                    foreground = ON_INK;
                    stroke = ACCENT;
                    break;
                case PLAY_KEY:
                    fill = INK;
                    foreground = ON_INK;
                    break;
                case OUTLINE:
                    fill = PANEL;
                    foreground = TEXT;
                    stroke = BORDER_STRONG;
                    break;
                case PLAIN:
                    fill = Color.TRANSPARENT;
                    foreground = MUTED;
                    break;
                default: // SECONDARY
                    fill = SECONDARY_FILL;
                    foreground = TEXT;
                    stroke = BORDER;
            }
            Drawable face = style == Style.PLAY_KEY ? new PlaybackRim(context) : shape(context, fill, radius, stroke);
            int rippleColor = style == Style.WHITE_KEY ? alpha(ON_WHITE_KEY, 32) : alpha(foreground, 44);
            setBackground(new RippleDrawable(ColorStateList.valueOf(rippleColor),
                    face, shape(context, Color.WHITE, radius, Color.TRANSPARENT)));
            padding(this, style == Style.PLAIN ? 6 : style == Style.WHITE_KEY ? 15 : 12, 6);
            setMinimumHeight(dp(context, 48));
            icon = new ImageView(context);
            icon.setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
            addView(icon, dp(context, 19), dp(context, 19));
            label = text(context, "", 14, foreground);
            label.setTypeface(style == Style.PRIMARY || style == Style.WHITE_KEY || style == Style.PLAY_KEY ? HEAVY : MEDIUM);
            label.setSingleLine(true);
            label.setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
            addView(label, new LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT));
            update(text, symbol);
        }

        void update(String text, Icon symbol) {
            label.setText(text);
            label.setVisibility(text.isEmpty() ? GONE : VISIBLE);
            LayoutParams lp = (LayoutParams) label.getLayoutParams();
            lp.setMarginStart(symbol == null || text.isEmpty() ? 0 : dp(getContext(), 7));
            label.setLayoutParams(lp);
            icon.setVisibility(symbol == null ? GONE : VISIBLE);
            if (symbol != null) icon.setImageDrawable(new Glyph(symbol, foreground));
            if (!text.isEmpty()) setContentDescription(text);
        }

        void available(boolean enabled) {
            setEnabled(enabled);
            setAlpha(enabled ? 1f : 0.38f);
        }

        void accessibleCheck(boolean checked, String description) {
            setSelected(checked);
            setContentDescription(description);
        }

        @Override public void onInitializeAccessibilityNodeInfo(AccessibilityNodeInfo info) {
            super.onInitializeAccessibilityNodeInfo(info);
            info.setClassName(Button.class.getName());
        }
    }

    static final class FinishRecording extends Action {
        private final ObjectAnimator pulse;

        FinishRecording(Context context) {
            super(context, "完成录音", Icon.RECORD_LIGHT, Style.RECORD_KEY);
            pulse = ObjectAnimator.ofFloat(icon, View.ALPHA, 1f, .4f);
            pulse.setDuration(750);
            pulse.setRepeatMode(ValueAnimator.REVERSE);
            pulse.setRepeatCount(ValueAnimator.INFINITE);
        }

        void recording(boolean active) {
            setVisibility(active ? VISIBLE : GONE);
            if (active && ValueAnimator.areAnimatorsEnabled()) {
                if (!pulse.isStarted()) pulse.start();
            } else {
                pulse.cancel();
                icon.setAlpha(1f);
            }
        }
    }

    /** Unified 24x24 geometric audio icon system with consistent 1.85u rounded stroke weight. */
    static class Glyph extends Drawable {
        private final Icon icon;
        private final int baseColor;
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path path = new Path();
        private final RectF arc = new RectF();
        private int alphaValue = 255;

        Glyph(Icon icon, int color) {
            this.icon = icon;
            this.baseColor = color;
            paint.setColor(color);
            paint.setStrokeWidth(1.85f);
            paint.setStrokeCap(Paint.Cap.ROUND);
            paint.setStrokeJoin(Paint.Join.ROUND);
        }

        @Override public void draw(Canvas canvas) {
            canvas.save();
            canvas.translate(getBounds().left, getBounds().top);
            canvas.scale(getBounds().width() / 24f, getBounds().height() / 24f);
            paint.setColor(baseColor);
            paint.setAlpha(alphaValue * Color.alpha(baseColor) / 255);
            paint.setStrokeWidth(1.85f);
            paint.setStyle(Paint.Style.STROKE);
            switch (icon) {
                case PLAY:
                    paint.setStyle(Paint.Style.FILL);
                    path.reset();
                    path.moveTo(7.4f, 6.1f);
                    path.quadTo(7.4f, 4.3f, 9.0f, 5.2f);
                    path.lineTo(18.6f, 10.9f);
                    path.quadTo(20.1f, 12.0f, 18.6f, 13.1f);
                    path.lineTo(9.0f, 18.8f);
                    path.quadTo(7.4f, 19.7f, 7.4f, 17.9f);
                    path.close();
                    canvas.drawPath(path, paint);
                    break;
                case PAUSE:
                    paint.setStyle(Paint.Style.FILL);
                    canvas.drawRoundRect(6.8f, 5.0f, 10.2f, 19.0f, 1.5f, 1.5f, paint);
                    canvas.drawRoundRect(13.8f, 5.0f, 17.2f, 19.0f, 1.5f, 1.5f, paint);
                    break;
                case STOP:
                    paint.setStyle(Paint.Style.FILL);
                    canvas.drawRoundRect(6.5f, 6.5f, 17.5f, 17.5f, 2.6f, 2.6f, paint);
                    break;
                case RECORD_LIGHT:
                    paint.setStyle(Paint.Style.FILL);
                    paint.setColor(ACCENT);
                    paint.setAlpha(alphaValue * 88 / 255);
                    canvas.drawCircle(12f, 12f, 9.2f, paint);
                    paint.setAlpha(alphaValue);
                    canvas.drawCircle(12f, 12f, 5.2f, paint);
                    break;
                case MIC:
                    canvas.drawRoundRect(8.8f, 3.2f, 15.2f, 13.4f, 3.2f, 3.2f, paint);
                    arc.set(5.4f, 6.4f, 18.6f, 16.8f);
                    canvas.drawArc(arc, 0f, 180f, false, paint);
                    lines(canvas, 12f, 16.8f, 12f, 20.6f, 8.6f, 20.6f, 15.4f, 20.6f);
                    break;
                case FILE:
                    path.reset();
                    path.moveTo(3.5f, 7.2f);
                    path.quadTo(3.5f, 5.5f, 5.2f, 5.5f);
                    path.lineTo(9.4f, 5.5f);
                    path.lineTo(11.4f, 7.8f);
                    path.lineTo(18.8f, 7.8f);
                    path.quadTo(20.5f, 7.8f, 20.5f, 9.5f);
                    path.lineTo(20.5f, 17.8f);
                    path.quadTo(20.5f, 19.5f, 18.8f, 19.5f);
                    path.lineTo(5.2f, 19.5f);
                    path.quadTo(3.5f, 19.5f, 3.5f, 17.8f);
                    path.close();
                    canvas.drawPath(path, paint);
                    paint.setStrokeWidth(1.7f);
                    lines(canvas, 9.2f, 12.6f, 9.2f, 15.2f,
                            12.0f, 11.1f, 12.0f, 16.7f,
                            14.8f, 12.6f, 14.8f, 15.2f);
                    break;
                case EXPORT:
                    path.reset();
                    path.moveTo(4.5f, 14.2f);
                    path.lineTo(4.5f, 17.8f);
                    path.quadTo(4.5f, 19.6f, 6.3f, 19.6f);
                    path.lineTo(17.7f, 19.6f);
                    path.quadTo(19.5f, 19.6f, 19.5f, 17.8f);
                    path.lineTo(19.5f, 14.2f);
                    canvas.drawPath(path, paint);
                    lines(canvas, 12f, 14.6f, 12f, 4.4f);
                    chain(canvas, false, 7.8f, 8.5f, 12f, 4.4f, 16.2f, 8.5f);
                    break;
                case SHARE:
                    canvas.drawCircle(17.2f, 5.8f, 2.3f, paint);
                    canvas.drawCircle(6.4f, 12.0f, 2.3f, paint);
                    canvas.drawCircle(17.2f, 18.2f, 2.3f, paint);
                    lines(canvas, 8.4f, 10.85f, 15.2f, 6.95f, 8.4f, 13.15f, 15.2f, 17.05f);
                    break;
                case CUT:
                    canvas.drawCircle(6.5f, 7.0f, 2.7f, paint);
                    canvas.drawCircle(6.5f, 17.0f, 2.7f, paint);
                    lines(canvas, 8.8f, 8.7f, 19.6f, 17.5f, 8.8f, 15.3f, 19.6f, 6.5f);
                    break;
                case DOTS:
                    paint.setStyle(Paint.Style.FILL);
                    canvas.drawCircle(12f, 6.2f, 1.55f, paint);
                    canvas.drawCircle(12f, 12f, 1.55f, paint);
                    canvas.drawCircle(12f, 17.8f, 1.55f, paint);
                    break;
                case CHECK:
                    canvas.drawCircle(12f, 12f, 8.7f, paint);
                    chain(canvas, false, 8.2f, 12.1f, 10.8f, 14.7f, 16.0f, 9.4f);
                    break;
                case CHECK_FILLED:
                    paint.setStyle(Paint.Style.FILL);
                    canvas.drawCircle(12f, 12f, 9.2f, paint);
                    paint.setStyle(Paint.Style.STROKE);
                    paint.setColor(ON_ACCENT);
                    paint.setAlpha(alphaValue);
                    paint.setStrokeWidth(2.1f);
                    chain(canvas, false, 8.1f, 12.1f, 10.8f, 14.8f, 16.1f, 9.3f);
                    break;
                case BOX:
                    canvas.drawCircle(12f, 12f, 8.7f, paint);
                    break;
                case WAVE:
                    lines(canvas, 4.5f, 10.2f, 4.5f, 13.8f,
                            8.25f, 7.0f, 8.25f, 17.0f,
                            12.0f, 4.2f, 12.0f, 19.8f,
                            15.75f, 7.4f, 15.75f, 16.6f,
                            19.5f, 10.2f, 19.5f, 13.8f);
                    break;
                case PLUS:
                    lines(canvas, 12f, 5.6f, 12f, 18.4f, 5.6f, 12f, 18.4f, 12f);
                    break;
                case MINUS:
                    lines(canvas, 5.6f, 12f, 18.4f, 12f);
                    break;
                case HEAD:
                case TAIL:
                    if (icon == Icon.TAIL) canvas.scale(-1f, 1f, 12f, 12f);
                    lines(canvas, 4.5f, 5.2f, 4.5f, 18.8f,
                            10.6f, 9.5f, 10.6f, 14.5f,
                            14.8f, 6.0f, 14.8f, 18.0f,
                            19.0f, 8.8f, 19.0f, 15.2f);
                    break;
                case TRASH:
                    lines(canvas, 4.5f, 6.6f, 19.5f, 6.6f);
                    path.reset();
                    path.moveTo(9.2f, 6.6f);
                    path.lineTo(9.2f, 5.0f);
                    path.quadTo(9.2f, 3.8f, 10.4f, 3.8f);
                    path.lineTo(13.6f, 3.8f);
                    path.quadTo(14.8f, 3.8f, 14.8f, 5.0f);
                    path.lineTo(14.8f, 6.6f);
                    canvas.drawPath(path, paint);
                    path.reset();
                    path.moveTo(6.2f, 6.6f);
                    path.lineTo(7.1f, 18.4f);
                    path.quadTo(7.2f, 20.0f, 8.8f, 20.0f);
                    path.lineTo(15.2f, 20.0f);
                    path.quadTo(16.8f, 20.0f, 16.9f, 18.4f);
                    path.lineTo(17.8f, 6.6f);
                    canvas.drawPath(path, paint);
                    lines(canvas, 10.2f, 10.4f, 10.2f, 16.2f, 13.8f, 10.4f, 13.8f, 16.2f);
                    break;
                case CLOSE:
                    lines(canvas, 6.6f, 6.6f, 17.4f, 17.4f, 17.4f, 6.6f, 6.6f, 17.4f);
                    break;
                case SPARK:
                    paint.setStyle(Paint.Style.FILL);
                    path.reset();
                    path.moveTo(10.4f, 4.8f);
                    path.quadTo(10.4f, 12.2f, 17.8f, 12.2f);
                    path.quadTo(10.4f, 12.2f, 10.4f, 19.6f);
                    path.quadTo(10.4f, 12.2f, 3.0f, 12.2f);
                    path.quadTo(10.4f, 12.2f, 10.4f, 4.8f);
                    path.close();
                    canvas.drawPath(path, paint);
                    path.reset();
                    path.moveTo(18.0f, 3.4f);
                    path.quadTo(18.0f, 6.4f, 21.0f, 6.4f);
                    path.quadTo(18.0f, 6.4f, 18.0f, 9.4f);
                    path.quadTo(18.0f, 6.4f, 15.0f, 6.4f);
                    path.quadTo(18.0f, 6.4f, 18.0f, 3.4f);
                    path.close();
                    canvas.drawPath(path, paint);
                    break;
                case VOLUME:
                    chain(canvas, true, 3.8f, 9.6f, 7.6f, 9.6f, 12.0f, 5.8f, 12.0f, 18.2f, 7.6f, 14.4f, 3.8f, 14.4f);
                    arc.set(11.6f, 8.6f, 17.4f, 15.4f);
                    canvas.drawArc(arc, -48f, 96f, false, paint);
                    arc.set(12.6f, 5.6f, 20.8f, 18.4f);
                    canvas.drawArc(arc, -52f, 104f, false, paint);
                    break;
                case MUTE:
                    chain(canvas, true, 3.8f, 9.6f, 7.6f, 9.6f, 12.0f, 5.8f, 12.0f, 18.2f, 7.6f, 14.4f, 3.8f, 14.4f);
                    lines(canvas, 15.4f, 9.5f, 20.2f, 14.3f, 20.2f, 9.5f, 15.4f, 14.3f);
                    break;
                case MUSIC:
                    canvas.drawCircle(7.2f, 17.2f, 2.4f, paint);
                    canvas.drawCircle(16.8f, 15.6f, 2.4f, paint);
                    chain(canvas, false, 9.6f, 17.2f, 9.6f, 6.6f, 19.2f, 4.8f, 19.2f, 15.6f);
                    break;
            }
            canvas.restore();
        }

        private void chain(Canvas canvas, boolean close, float... points) {
            path.reset();
            path.moveTo(points[0], points[1]);
            for (int i = 2; i < points.length; i += 2) path.lineTo(points[i], points[i + 1]);
            if (close) path.close();
            canvas.drawPath(path, paint);
        }

        private void lines(Canvas canvas, float... coordinates) {
            canvas.drawLines(coordinates, paint);
        }

        @Override public void setAlpha(int value) { alphaValue = value; invalidateSelf(); }
        @Override public void setColorFilter(ColorFilter filter) { paint.setColorFilter(filter); }
        @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
    }
}
