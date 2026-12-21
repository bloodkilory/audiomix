package com.yinguifang.editor;

import android.content.Context;
import android.view.Gravity;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Keep the time labels aligned with the start, middle and end of the waveform. */
final class TimeTicks extends LinearLayout {
    private final String[] times = new String[3];
    private final String[] compact = new String[3];
    private final TextView[] labels = new TextView[3];

    TimeTicks(Context context, long duration) {
        super(context);
        setGravity(Gravity.CENTER_VERTICAL);
        Ui.padding(this, 19, 3);
        setMinimumHeight(Ui.dp(context, 30));
        for (int i = 0; i < labels.length; i++) {
            times[i] = Track.timecode(i == 0 ? 0 : i == 1 ? duration / 2 : duration);
            String shorter = times[i].replaceFirst("^00:", "").replaceFirst("^0(?=[0-9])", "")
                    .replaceFirst("0{1,3}$", "").replaceFirst("\\.$", "");
            compact[i] = shorter.contains(":") ? shorter : shorter + "s";
            TextView label = new Ui.Readout(context, 10, Ui.MUTED);
            label.setGravity(i == 0 ? Gravity.START : i == 1 ? Gravity.CENTER : Gravity.END);
            addView(label, new LayoutParams(0, -2, 1));
            labels[i] = label;
        }
    }

    @Override protected void onMeasure(int widthSpec, int heightSpec) {
        int width = MeasureSpec.getSize(widthSpec) - getPaddingLeft() - getPaddingRight();
        float size = android.util.TypedValue.applyDimension(android.util.TypedValue.COMPLEX_UNIT_SP, 10,
                getResources().getDisplayMetrics());
        float longest = labels[2].getPaint().measureText(times[2]) * size / labels[2].getTextSize();
        boolean narrow = longest * 3 + Ui.dp(getContext(), 8) > width;
        for (int i = 0; i < labels.length; i++) {
            String text = narrow ? compact[i] : times[i];
            if (!text.contentEquals(labels[i].getText())) labels[i].setText(text);
        }
        super.onMeasure(widthSpec, heightSpec);
    }
}
