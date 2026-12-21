package com.yinguifang.editor;

import android.content.Context;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;

/** Pin controls only when there is still room below them to edit tracks. */
final class EditorPage extends LinearLayout {
    private final View header, transport, tracks, footer;
    private final ScrollView scroll;
    private final LinearLayout document;
    private int mode = -1;

    EditorPage(Context context, View header, View transport, View tracks, View footer, ScrollView scroll) {
        super(context);
        setOrientation(VERTICAL);
        this.header = header;
        this.transport = transport;
        this.tracks = tracks;
        this.footer = footer;
        this.scroll = scroll;
        document = Ui.column(context);
        document.setFocusableInTouchMode(true);
        scroll.addView(document, -1, -2);
    }

    @Override protected void onMeasure(int widthSpec, int heightSpec) {
        int width = MeasureSpec.getSize(widthSpec) - getPaddingLeft() - getPaddingRight();
        int height = MeasureSpec.getSize(heightSpec) - getPaddingTop() - getPaddingBottom();
        int exact = MeasureSpec.makeMeasureSpec(Math.max(0, width), MeasureSpec.EXACTLY);
        int natural = MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED);
        header.measure(exact, natural);
        transport.measure(exact, natural);
        footer.measure(exact, natural);
        int pinned = header.getMeasuredHeight() + transport.getMeasuredHeight() + footer.getMeasuredHeight();
        int trackRoom = Ui.dp(getContext(), 230);
        int next = height >= Ui.dp(getContext(), 590) && height - pinned >= trackRoom ? 0 :
                height - footer.getMeasuredHeight() >= trackRoom ? 1 : 2;
        if (next != mode) {
            mode = next;
            document.removeAllViews();
            removeAllViews();
            LinearLayout top = mode == 0 ? this : document;
            top.addView(header, -1, -2);
            top.addView(transport, -1, -2);
            document.addView(tracks, -1, -2);
            addView(scroll, new LayoutParams(-1, 0, 1));
            (mode == 2 ? document : this).addView(footer, -1, -2);
        }
        super.onMeasure(widthSpec, heightSpec);
    }
}
