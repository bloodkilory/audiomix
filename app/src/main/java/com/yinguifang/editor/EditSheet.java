package com.yinguifang.editor;

import android.app.Dialog;
import android.content.res.ColorStateList;
import android.text.Editable;
import android.text.InputFilter;
import android.text.InputType;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;

final class EditSheet {
    private final MainActivity activity;
    private final Track track;
    private final Dialog dialog;
    private WaveformView wave;
    private EditText from;
    private EditText to;
    private EditText leading;
    private EditText trailing;
    private ImageView volumeIcon;
    private TextView volumeReadout;
    private TextView volumeReset;
    private SeekBar volumeBar;
    private Ui.Phrases summary;
    private Ui.Phrases error;
    private Ui.Action preview;
    private Ui.Action apply;
    private boolean changingFields;
    private boolean updatingVolumeBar;
    private long start;
    private long end;
    private long before;
    private long after;
    private int volume;
    private int lastNonZeroVolume;

    EditSheet(MainActivity activity, Track track) {
        this.activity = activity;
        this.track = track;
        dialog = new Dialog(activity);
        start = track.trimStart;
        end = track.trimEnd;
        before = track.leading;
        after = track.trailing;
        volume = track.volume;
        lastNonZeroVolume = track.volume > 0 ? track.volume : Track.DEFAULT_VOLUME;
    }

    void open() {
        ScrollView area = new ScrollView(activity);
        area.setVerticalScrollBarEnabled(false);
        area.setBackground(Ui.shape(activity, Ui.SHEET, 22, Ui.BORDER_STRONG));
        LinearLayout content = Ui.column(activity);
        Ui.padding(content, 18, 13);
        content.setFocusableInTouchMode(true);

        FitRow header = new FitRow(activity, 4);
        TextView title = Ui.text(activity, "精确剪辑", 21, Ui.TEXT);
        title.setTypeface(Ui.HEAVY);
        header.item(title, 1, 0);
        LinearLayout controls = Ui.row(activity);
        controls.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        Ui.Action delete = new Ui.Action(activity, "删除音轨", Ui.Icon.TRASH, Ui.Style.DANGER_LINK);
        delete.setOnClickListener(view -> activity.confirmDeleteTrack(track));
        controls.addView(delete, -2, -2);
        Ui.Action close = new Ui.Action(activity, "", Ui.Icon.CLOSE, Ui.Style.PLAIN);
        close.setContentDescription("取消剪辑");
        close.setOnClickListener(view -> dialog.dismiss());
        controls.addView(close, dp(48), -2);
        header.item(controls, 0, 0);
        content.addView(header, -1, -2);
        TextView name = Ui.text(activity, track.name, 13, Ui.MUTED);
        content.addView(Ui.panText(name), -1, -2);
        Ui.gap(content, 13);

        wave = new WaveformView(activity, track, track.sourceFrames, true);
        wave.setRangeListener((first, last) -> {
            activity.stopEditAudition();
            start = first;
            end = last;
            changingFields = true;
            from.setText(Track.seconds(first));
            to.setText(Track.seconds(last));
            changingFields = false;
            validate();
        });
        content.addView(wave, -1, dp(94));
        Ui.gap(content, 9);
        content.addView(Ui.text(activity, "拖动两端或输入秒数", 12, Ui.MUTED), -1, -2);
        Ui.gap(content, 12);

        content.addView(volumeSection(), -1, -2);
        Ui.gap(content, 12);

        FitRow trim = new FitRow(activity, 10);
        from = field(trim, "截取起点（秒）", start);
        to = field(trim, "截取终点（秒）", end);
        content.addView(trim, -1, -2);
        Ui.gap(content, 11);
        FitRow padding = new FitRow(activity, 10);
        leading = field(padding, "前置静音（秒）", before);
        trailing = field(padding, "后置静音（秒）", after);
        trailing.setImeOptions(EditorInfo.IME_ACTION_DONE);
        content.addView(padding, -1, -2);
        Ui.gap(content, 11);
        summary = new Ui.Phrases(activity, 13, Ui.MUTED);
        content.addView(summary, -1, -2);
        error = new Ui.Phrases(activity, 13, Ui.RED);
        error.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        content.addView(error, -1, -2);
        Ui.gap(content, 12);

        FitRow actions = new FitRow(activity, 9);
        preview = new Ui.Action(activity, "试听剪辑", Ui.Icon.PLAY, Ui.Style.SECONDARY);
        preview.setOnClickListener(view -> {
            if (validate()) activity.auditionEdit(draft());
        });
        actions.item(preview, 1, 48);
        apply = new Ui.Action(activity, "应用剪辑", Ui.Icon.CHECK, Ui.Style.PRIMARY);
        apply.setOnClickListener(view -> {
            if (validate() && activity.saveEdit(draft())) dialog.dismiss();
        });
        actions.item(apply, 1, 48);
        content.addView(actions, -1, -2);

        TextWatcher edits = new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence text, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence text, int start, int before, int count) {
                if (!changingFields) {
                    activity.stopEditAudition();
                    validate();
                }
            }
            @Override public void afterTextChanged(Editable editable) {}
        };
        from.addTextChangedListener(edits);
        to.addTextChangedListener(edits);
        leading.addTextChangedListener(edits);
        trailing.addTextChangedListener(edits);
        validate();
        area.addView(content, -1, -2);
        dialog.setOnDismissListener(event -> activity.closedEditor(this));
        activity.showSheet(dialog, area);
        content.requestFocus();
    }

    private View volumeSection() {
        LinearLayout card = Ui.column(activity);
        card.setBackground(Ui.shape(activity, Ui.INK, 14, Ui.BORDER));
        Ui.padding(card, 13, 10);

        LinearLayout top = Ui.row(activity);
        LinearLayout muteButton = Ui.row(activity);
        muteButton.setGravity(Gravity.CENTER_VERTICAL);
        muteButton.setMinimumHeight(dp(36));
        muteButton.setClickable(true);
        muteButton.setFocusable(true);
        muteButton.setContentDescription("切换静音");
        volumeIcon = new ImageView(activity);
        volumeIcon.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        muteButton.addView(volumeIcon, dp(18), dp(18));
        Ui.gap(muteButton, 7);
        TextView label = Ui.text(activity, "音轨音量", 13, Ui.TEXT);
        label.setTypeface(Ui.MEDIUM);
        muteButton.addView(label, -2, -2);
        muteButton.setOnClickListener(v -> {
            activity.stopEditAudition();
            setVolume(volume == 0 ? lastNonZeroVolume : 0, true);
        });
        top.addView(muteButton, new LinearLayout.LayoutParams(0, -2, 1));

        volumeReadout = new Ui.Readout(activity, 13, Ui.TEXT);
        volumeReadout.setTypeface(Ui.MONO);
        top.addView(volumeReadout, -2, -2);

        Ui.gap(top, 8);
        volumeReset = Ui.text(activity, "复位", 12, Ui.ACCENT);
        volumeReset.setTypeface(Ui.MEDIUM);
        volumeReset.setBackground(Ui.shape(activity, Ui.alpha(Ui.ACCENT, 28), 10, Ui.alpha(Ui.ACCENT, 95)));
        Ui.padding(volumeReset, 9, 5);
        volumeReset.setClickable(true);
        volumeReset.setFocusable(true);
        volumeReset.setContentDescription("将音量复位为 100%");
        volumeReset.setOnClickListener(v -> {
            activity.stopEditAudition();
            setVolume(Track.DEFAULT_VOLUME, true);
        });
        top.addView(volumeReset, -2, -2);
        card.addView(top, -1, -2);

        volumeBar = new SeekBar(activity);
        volumeBar.setMax(Track.MAX_VOLUME);
        volumeBar.setProgress(volume);
        volumeBar.setContentDescription("音轨音量百分比");
        volumeBar.setProgressTintList(ColorStateList.valueOf(Ui.ACCENT));
        volumeBar.setThumbTintList(ColorStateList.valueOf(Ui.TEXT));
        volumeBar.setProgressBackgroundTintList(ColorStateList.valueOf(0xff2b3f75));
        volumeBar.setMinimumHeight(dp(40));
        volumeBar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                if (!fromUser || updatingVolumeBar) return;
                activity.stopEditAudition();
                int adjusted = Math.abs(progress - Track.DEFAULT_VOLUME) <= 2 ? Track.DEFAULT_VOLUME : progress;
                if (adjusted != progress) {
                    updatingVolumeBar = true;
                    bar.setProgress(adjusted);
                    updatingVolumeBar = false;
                }
                if (adjusted == Track.DEFAULT_VOLUME && volume != Track.DEFAULT_VOLUME) {
                    bar.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK);
                }
                setVolume(adjusted, false);
            }

            @Override public void onStartTrackingTouch(SeekBar bar) {
                activity.stopEditAudition();
            }

            @Override public void onStopTrackingTouch(SeekBar bar) {}
        });
        card.addView(volumeBar, -1, -2);

        LinearLayout ticks = Ui.row(activity);
        TextView t0 = Ui.text(activity, "0% 静音", 10, Ui.SUBTLE);
        t0.setTypeface(Ui.MONO);
        TextView t100 = Ui.text(activity, "100%", 10, Ui.SUBTLE);
        t100.setTypeface(Ui.MONO);
        t100.setGravity(Gravity.CENTER);
        TextView t200 = Ui.text(activity, "200% (+6dB)", 10, Ui.SUBTLE);
        t200.setTypeface(Ui.MONO);
        t200.setGravity(Gravity.END);
        ticks.addView(t0, new LinearLayout.LayoutParams(0, -2, 1));
        ticks.addView(t100, new LinearLayout.LayoutParams(0, -2, 1));
        ticks.addView(t200, new LinearLayout.LayoutParams(0, -2, 1));
        card.addView(ticks, -1, -2);

        refreshVolumeUi();
        return card;
    }

    private void setVolume(int next, boolean syncBar) {
        volume = Math.max(Track.MIN_VOLUME, Math.min(Track.MAX_VOLUME, next));
        if (volume > 0) lastNonZeroVolume = volume;
        if (syncBar && volumeBar != null) {
            updatingVolumeBar = true;
            volumeBar.setProgress(volume);
            updatingVolumeBar = false;
        }
        refreshVolumeUi();
    }

    private void refreshVolumeUi() {
        if (volumeIcon == null) return;
        boolean muted = volume == 0;
        boolean modified = volume != Track.DEFAULT_VOLUME;
        volumeIcon.setImageDrawable(new Ui.Glyph(muted ? Ui.Icon.MUTE : Ui.Icon.VOLUME,
                muted ? Ui.RED : modified ? Ui.ACCENT : Ui.MUTED));
        volumeReadout.setText(Track.volumeLabel(volume));
        volumeReadout.setTextColor(muted ? Ui.RED : modified ? Ui.ACCENT : Ui.TEXT);
        volumeReset.setVisibility(modified ? View.VISIBLE : View.GONE);
    }

    private EditText field(FitRow row, String label, long frames) {
        LinearLayout group = Ui.column(activity);
        TextView title = Ui.text(activity, label, 12, Ui.MUTED);
        title.setSingleLine(true);
        group.addView(title, -2, -2);
        group.setMinimumWidth((int) Math.ceil(title.getPaint().measureText(label)) + dp(1));
        Ui.gap(group, 5);
        EditText input = new EditText(activity);
        input.setId(View.generateViewId());
        input.setSingleLine(true);
        input.setSelectAllOnFocus(true);
        input.setInputType(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL);
        input.setImeOptions(EditorInfo.IME_ACTION_NEXT);
        input.setText(Track.seconds(frames));
        input.setTextSize(16);
        input.setTypeface(Ui.MONO);
        input.setTextColor(Ui.TEXT);
        input.setBackground(Ui.shape(activity, Ui.INK, 10, Ui.BORDER_STRONG));
        input.setBackgroundTintList(null);
        input.setFilters(new InputFilter[]{new InputFilter.LengthFilter(20)});
        Ui.padding(input, 10, 5);
        input.setMinimumHeight(dp(48));
        title.setLabelFor(input.getId());
        input.setContentDescription(label);
        group.addView(input, -1, -2);
        row.item(group, 1, 0);
        return input;
    }

    private boolean validate() {
        String[] problem = null;
        try {
            long first = frames(from, start);
            long limit = frames(to, end);
            long front = frames(leading, before);
            long back = frames(trailing, after);
            if (to.getText().toString().trim().equals(Track.seconds(track.sourceFrames))) limit = track.sourceFrames;
            if (first >= limit || limit > track.sourceFrames) {
                problem = new String[]{"起点需早于终点", "原音轨长 " + Track.seconds(track.sourceFrames) + " 秒"};
            } else {
                long totalFrames = Math.addExact(Math.addExact(front, limit - first), back);
                if (totalFrames > Track.MAX_TIME_FRAMES) throw new ArithmeticException();
                start = first;
                end = limit;
                before = front;
                after = back;
                wave.setRange(start, end);
                summary.setParts("保留 " + Track.seconds(end - start) + " 秒",
                        "合计 " + Track.seconds(totalFrames) + " 秒");
            }
        } catch (NumberFormatException | ArithmeticException invalid) {
            problem = new String[]{"请输入非负秒数", "最多三位小数"};
        }
        preview.available(problem == null);
        apply.available(problem == null);
        summary.setVisibility(problem == null ? View.VISIBLE : View.GONE);
        error.setVisibility(problem == null ? View.GONE : View.VISIBLE);
        if (problem != null) error.setParts(problem);
        return problem == null;
    }

    private long frames(EditText input, long previous) {
        String value = input.getText().toString().trim();
        return value.equals(Track.seconds(previous)) ? previous : Track.parseFrames(value);
    }

    private Track draft() {
        return track.edited(track.name, start, end, before, after, volume);
    }

    void playbackChanged(boolean playing) {
        if (preview != null) preview.update(playing ? "停止试听" : "试听剪辑", playing ? Ui.Icon.STOP : Ui.Icon.PLAY);
    }

    void dismiss() { dialog.dismiss(); }

    private int dp(float size) { return activity.dp(size); }
}
