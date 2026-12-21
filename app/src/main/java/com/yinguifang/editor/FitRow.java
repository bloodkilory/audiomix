package com.yinguifang.editor;

import android.content.Context;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;

/** Keep controls together only when every visible item fits at its requested text size. */
final class FitRow extends LinearLayout {
    private final int gap;

    FitRow(Context context, int gapDp) {
        super(context);
        gap = Ui.dp(context, gapDp);
        setGravity(Gravity.CENTER_VERTICAL);
        setBaselineAligned(false);
    }

    private static final class Slot extends LayoutParams {
        final float share;
        Slot(float share) {
            super(WRAP_CONTENT, WRAP_CONTENT);
            this.share = share;
        }
    }

    void item(View child, float share, int minHeightDp) {
        child.setMinimumHeight(Math.max(child.getMinimumHeight(), Ui.dp(getContext(), minHeightDp)));
        addView(child, new Slot(share));
    }

    @Override protected void onMeasure(int widthSpec, int heightSpec) {
        int fixedWidth = getPaddingLeft() + getPaddingRight();
        float shares = 0;
        double widthPerShare = 0;
        int count = 0;
        int natural = MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED);
        for (int i = 0; i < getChildCount(); i++) {
            View child = getChildAt(i);
            if (child.getVisibility() == GONE) continue;
            child.measure(natural, natural);
            Slot slot = (Slot) child.getLayoutParams();
            if (count++ > 0) fixedWidth += gap;
            int required = Math.max(child.getMinimumWidth(), child.getMeasuredWidth());
            if (slot.share == 0) fixedWidth += required;
            else {
                shares += slot.share;
                widthPerShare = Math.max(widthPerShare, required / (double) slot.share);
            }
        }
        boolean bounded = MeasureSpec.getMode(widthSpec) != MeasureSpec.UNSPECIFIED;
        boolean stack = bounded && fixedWidth + Math.ceil(shares * widthPerShare) > MeasureSpec.getSize(widthSpec);
        setOrientation(stack ? VERTICAL : HORIZONTAL);
        boolean first = true;
        for (int i = 0; i < getChildCount(); i++) {
            View child = getChildAt(i);
            if (child.getVisibility() == GONE) continue;
            Slot slot = (Slot) child.getLayoutParams();
            slot.width = stack ? LayoutParams.MATCH_PARENT :
                    bounded && slot.share > 0 ? 0 : LayoutParams.WRAP_CONTENT;
            slot.weight = stack || !bounded ? 0 : slot.share;
            slot.setMarginStart(!stack && !first ? gap : 0);
            slot.resolveLayoutDirection(getLayoutDirection());
            slot.topMargin = stack && !first ? gap : 0;
            first = false;
        }
        super.onMeasure(widthSpec, heightSpec);
    }
}
