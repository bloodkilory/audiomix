package com.yinguifang.editor;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.app.Dialog;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Insets;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.media.MediaRecorder;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.text.Editable;
import android.text.InputFilter;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.PopupMenu;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;

import java.io.File;
import java.io.IOException;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

public final class MainActivity extends Activity implements EditorProject.Observer {
    private static final String SELECTED = "selected";
    private static final String EDIT = "edit";
    private static final int PICK_MEDIA = 100;
    private static final int SAVE_MP3 = 101;
    private static final int MICROPHONE = 102;
    private static final int RULER_STEPS = 10_000;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final PreviewPlayer player = new PreviewPlayer();
    private final List<TrackRow> trackRows = new ArrayList<>();
    private EditorProject project;
    private AudioManager audioManager;
    private AudioFocusRequest focusRequest;
    private MediaRecorder recorder;
    private File recordingFile;
    private long recordedAt;
    private long shownRecordingSeconds = -1;
    private String target = SELECTED;
    private List<Track> playingMix = Collections.emptyList();
    private ArrayList<String> exportIds;
    private boolean playing;
    private boolean seeking;
    private boolean resumeAfterSeek;
    private long cursor;
    private long timeline;
    private int displayedCount;

    private ScrollView scroll;
    private LinearLayout trackList;
    private LinearLayout busyRow;
    private TextView progressLabel;
    private FitRow recordingStatus;
    private TextView recordingTime;
    private TextView clock;
    private TextView total;
    private TextView scope;
    private TextView sectionTitle;
    private ProjectRuler ruler;
    private SilenceControl headSilence;
    private SilenceControl tailSilence;
    private Ui.Action selectedPlay;
    private Ui.Action stop;
    private Ui.Action export;
    private Ui.Action record;
    private Ui.FinishRecording recordStop;
    private Ui.Action importMedia;
    private Ui.Action selectAll;
    private LinearLayout smartBlendBar;
    private ImageView smartBlendIcon;
    private TextView smartBlendSubtitle;
    private TextView smartBlendPill;
    private EditSheet activeEditor;
    private SmartBlendSheet activeBlendSheet;

    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (playing && !EDIT.equals(target)) {
                cursor = player.position();
                updateTime();
            }
            if (recorder != null) {
                long seconds = (SystemClock.elapsedRealtime() - recordedAt) / 1000;
                if (seconds != shownRecordingSeconds) {
                    shownRecordingSeconds = seconds;
                    String time = Track.timecode(seconds * Track.SAMPLE_RATE);
                    recordingTime.setText(time.substring(0, time.length() - 4));
                }
            }
            if (playing) handler.postDelayed(this, 75);
            else if (recorder != null) handler.postDelayed(this,
                    1000 - (SystemClock.elapsedRealtime() - recordedAt) % 1000);
        }
    };

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        setVolumeControlStream(AudioManager.STREAM_MUSIC);
        audioManager = getSystemService(AudioManager.class);
        focusRequest = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(PreviewPlayer.ATTRIBUTES)
                .setOnAudioFocusChangeListener(focus -> {
                    if (focus < 0 && playing) stopPlayback(false);
                }, handler)
                .build();
        if (state != null) {
            exportIds = state.getStringArrayList("exportIds");
            cursor = state.getLong("cursor");
        }
        project = EditorProject.get(this);
        setContentView(screen());
        configureSystemBars();
        projectChanged();
        project.attach(this);
    }

    private void configureSystemBars() {
        getWindow().setStatusBarColor(Ui.BG);
        getWindow().setNavigationBarColor(Ui.BG);
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController controller = getWindow().getInsetsController();
            if (controller != null) {
                controller.setSystemBarsAppearance(0,
                        WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                                | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS);
            }
        } else {
            getWindow().getDecorView().setSystemUiVisibility(0);
        }
    }

    private View screen() {
        scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        LinearLayout main = Ui.column(this);
        main.setPadding(dp(16), dp(8), dp(16), dp(18));
        FitRow section = new FitRow(this, 6);
        sectionTitle = Ui.text(this, "音轨", 19, Ui.TEXT);
        sectionTitle.setTypeface(Ui.HEAVY);
        section.item(sectionTitle, 1, 0);
        selectAll = new Ui.Action(this, "全选", Ui.Icon.CHECK, Ui.Style.PLAIN);
        selectAll.setOnClickListener(view -> {
            stopPlayback(false);
            project.selectAll(selected().size() < project.tracks().size());
        });
        section.item(selectAll, 0, 48);
        main.addView(section, -1, -2);
        Ui.gap(main, 5);
        trackList = Ui.column(this);
        main.addView(trackList, -1, -2);
        LinearLayout deck = Ui.column(this);
        deck.setPadding(dp(16), dp(4), dp(16), dp(2));
        deck.addView(smartBlendBar(), -1, -2);
        Ui.gap(deck, 8);
        deck.addView(transport(), -1, -2);
        EditorPage screen = new EditorPage(this, header(), deck, main, footer(), scroll);
        screen.setBackgroundColor(Ui.BG);
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            screen.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
                return insets;
            });
        }
        return screen;
    }

    private View header() {
        FitRow bar = new FitRow(this, 7);
        bar.setPadding(dp(16), dp(10), dp(16), dp(8));
        bar.setMinimumHeight(dp(66));
        LinearLayout brand = Ui.row(this);
        ImageView logo = new ImageView(this);
        logo.setBackground(Ui.shape(this, Ui.NAVY, 12, Ui.BORDER_STRONG));
        logo.setImageResource(R.drawable.brand_mark);
        Ui.padding(logo, 3, 3);
        logo.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        brand.addView(logo, dp(42), dp(42));
        Ui.gap(brand, 11);
        TextView name = Ui.text(this, "音轨工坊", 22, Ui.TEXT);
        name.setTypeface(Ui.HEAVY);
        brand.addView(name, -2, -2);
        bar.item(brand, 1, 0);
        export = new Ui.Action(this, "导出 MP3", Ui.Icon.EXPORT, Ui.Style.WHITE_KEY);
        export.setOnClickListener(view -> showExport());
        bar.item(export, 0, 48);
        return bar;
    }

    private View smartBlendBar() {
        smartBlendBar = Ui.row(this);
        smartBlendBar.setMinimumHeight(dp(54));
        smartBlendBar.setClickable(true);
        smartBlendBar.setFocusable(true);
        smartBlendBar.setContentDescription("智能融合设置");
        Ui.padding(smartBlendBar, 14, 9);
        smartBlendBar.setOnClickListener(v -> openSmartBlend());

        smartBlendIcon = new ImageView(this);
        smartBlendIcon.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        smartBlendBar.addView(smartBlendIcon, dp(20), dp(20));
        Ui.gap(smartBlendBar, 10);

        LinearLayout copy = Ui.column(this);
        TextView title = Ui.text(this, "智能融合", 14, Ui.TEXT);
        title.setTypeface(Ui.HEAVY);
        copy.addView(title, -1, -2);
        Ui.gap(copy, 2);
        smartBlendSubtitle = Ui.text(this, "突出人声 · 自动压低背景音乐", 11, Ui.MUTED);
        smartBlendSubtitle.setSingleLine(true);
        copy.addView(Ui.panText(smartBlendSubtitle), -1, -2);
        smartBlendBar.addView(copy, new LinearLayout.LayoutParams(0, -2, 1));
        Ui.gap(smartBlendBar, 10);

        smartBlendPill = Ui.text(this, "未开启", 12, Ui.MUTED);
        smartBlendPill.setTypeface(Ui.HEAVY);
        smartBlendPill.setGravity(Gravity.CENTER);
        smartBlendPill.setMinimumWidth(dp(64));
        smartBlendPill.setMinimumHeight(dp(34));
        Ui.padding(smartBlendPill, 12, 6);
        smartBlendPill.setClickable(true);
        smartBlendPill.setFocusable(true);
        smartBlendPill.setContentDescription("开关智能融合");
        smartBlendPill.setOnClickListener(v -> toggleSmartBlend());
        smartBlendBar.addView(smartBlendPill, -2, -2);
        return smartBlendBar;
    }

    private View transport() {
        LinearLayout panel = Ui.column(this);
        LinearLayout box = Ui.column(this);
        panel.addView(box, -1, -2);
        Ui.padding(box, 16, 13);
        GradientDrawable shade = new GradientDrawable(GradientDrawable.Orientation.TL_BR,
                new int[]{0xff18295c, 0xff111e45, 0xff0c1533});
        shade.setCornerRadius(dp(20));
        shade.setStroke(dp(1), Ui.BORDER_STRONG);
        box.setBackground(shade);

        FitRow top = new FitRow(this, 4);
        TextView title = Ui.text(this, "工程时间线", 13, Ui.ON_INK_MUTED);
        title.setTypeface(Ui.MEDIUM);
        top.item(title, 1, 0);
        scope = Ui.text(this, "", 12, Ui.ON_INK_MUTED);
        scope.setTypeface(Ui.MEDIUM);
        top.item(scope, 0, 0);
        box.addView(top, -1, -2);
        Ui.gap(box, 5);

        FitRow time = new FitRow(this, 3);
        clock = new Ui.Readout(this, 34, Ui.ON_INK);
        clock.setText("00:00.000");
        time.item(clock, 1, 44);
        total = new Ui.Readout(this, 13, Ui.ON_INK_MUTED);
        total.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        time.item(total, 0, 0);
        box.addView(time, -1, -2);

        ruler = new ProjectRuler(this);
        ruler.setMax(RULER_STEPS);
        ruler.setContentDescription("工程播放位置");
        ruler.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                if (!fromUser) return;
                long frame = Math.round(timeline * (progress / (double) RULER_STEPS));
                if (seeking) {
                    cursor = frame;
                    updateTime();
                } else {
                    seek(frame);
                }
            }

            @Override public void onStartTrackingTouch(SeekBar bar) {
                seeking = true;
                resumeAfterSeek = playing && SELECTED.equals(target);
                stopPlayback(false);
            }

            @Override public void onStopTrackingTouch(SeekBar bar) {
                seeking = false;
                if (resumeAfterSeek) {
                    playSelected(cursor);
                    resumeAfterSeek = false;
                }
            }
        });
        box.addView(ruler, -1, dp(40));
        Ui.gap(box, 6);

        LinearLayout tools = Ui.row(this);
        selectedPlay = new Ui.Action(this, "播放所选", Ui.Icon.PLAY, Ui.Style.PLAY_KEY);
        selectedPlay.setOnClickListener(view -> {
            if (playing) stopPlayback(false);
            else playSelected(cursor);
        });
        tools.addView(selectedPlay, new LinearLayout.LayoutParams(0, -2, 1));
        Ui.gap(tools, 8);
        stop = new Ui.Action(this, "", Ui.Icon.STOP, Ui.Style.INK_KEY);
        stop.setContentDescription("停止播放并回到开头");
        stop.setOnClickListener(view -> stopPlayback(true));
        tools.addView(stop, dp(48), -2);
        box.addView(tools, -1, -2);
        Ui.gap(panel, 7);
        FitRow padding = new FitRow(this, 8);
        headSilence = new SilenceControl(true);
        tailSilence = new SilenceControl(false);
        padding.item(headSilence.view, 1, 0);
        padding.item(tailSilence.view, 1, 0);
        panel.addView(padding, -1, -2);
        return panel;
    }

    private final class SilenceControl {
        final LinearLayout view = Ui.column(MainActivity.this);
        final TextView value;
        final Ui.Action minus;
        final Ui.Action plus;

        SilenceControl(boolean head) {
            String label = head ? "片头静音" : "片尾静音";
            view.setBackground(Ui.shape(MainActivity.this, Ui.PANEL, 14, Ui.BORDER));
            view.setPadding(dp(3), dp(8), dp(3), dp(1));
            TextView title = Ui.text(MainActivity.this, label, 12, Ui.MUTED);
            LinearLayout caption = Ui.row(MainActivity.this);
            caption.setGravity(Gravity.CENTER);
            ImageView edge = new ImageView(MainActivity.this);
            edge.setImageDrawable(new Ui.Glyph(head ? Ui.Icon.HEAD : Ui.Icon.TAIL, Ui.ACCENT));
            edge.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            caption.addView(edge, dp(16), dp(16));
            Ui.gap(caption, 5);
            caption.addView(title, -2, -2);
            view.addView(caption, -1, -2);
            LinearLayout buttons = Ui.row(MainActivity.this);
            minus = stepButton(label, head, -1);
            plus = stepButton(label, head, 1);
            buttons.addView(minus, dp(48), -2);
            value = new Ui.Readout(MainActivity.this, 15, Ui.TEXT);
            value.setTypeface(Ui.MONO);
            value.setGravity(Gravity.CENTER);
            value.setSingleLine(true);
            buttons.addView(value, new LinearLayout.LayoutParams(0, -2, 1));
            buttons.addView(plus, dp(48), -2);
            view.addView(buttons, -1, -2);
        }

        Ui.Action stepButton(String label, boolean head, int step) {
            Ui.Action button = new Ui.Action(MainActivity.this, "", step > 0 ? Ui.Icon.PLUS : Ui.Icon.MINUS, Ui.Style.PLAIN);
            button.setContentDescription(label + (step > 0 ? "加一秒" : "减一秒"));
            button.setOnClickListener(v -> {
                stopPlayback(false);
                project.adjustSilence(head, step);
            });
            return button;
        }

        void update(int seconds, boolean enabled) {
            value.setText(seconds + " s");
            minus.available(enabled && seconds > 0);
            plus.available(enabled && seconds < Integer.MAX_VALUE);
        }
    }

    private View footer() {
        LinearLayout footer = Ui.column(this);
        footer.setBackgroundColor(Ui.BG);
        View rule = new View(this);
        rule.setBackgroundColor(Ui.BORDER);
        footer.addView(rule, -1, dp(1));
        LinearLayout area = Ui.column(this);
        area.setPadding(dp(16), dp(11), dp(16), dp(11));
        busyRow = Ui.row(this);
        ProgressBar indicator = new ProgressBar(this);
        indicator.setIndeterminateTintList(ColorStateList.valueOf(Ui.ACCENT));
        busyRow.addView(indicator, dp(17), dp(17));
        Ui.gap(busyRow, 9);
        progressLabel = Ui.text(this, "", 13, Ui.MUTED);
        progressLabel.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        busyRow.addView(progressLabel, -2, -2);
        busyRow.setMinimumHeight(dp(34));
        area.addView(busyRow, -1, -2);
        recordingStatus = new FitRow(this, 6);
        recordingStatus.setPadding(dp(4), 0, dp(4), dp(7));
        TextView live = Ui.text(this, "正在录音", 17, Ui.RED);
        live.setTypeface(Ui.HEAVY);
        recordingStatus.item(live, 1, 0);
        recordingTime = new Ui.Readout(this, 17, Ui.RED);
        recordingTime.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        recordingStatus.item(recordingTime, 0, 0);
        area.addView(recordingStatus, -1, -2);

        FitRow actions = new FitRow(this, 8);
        record = new Ui.Action(this, "开始录音", Ui.Icon.MIC, Ui.Style.PRIMARY);
        record.setOnClickListener(view -> requestRecording());
        actions.item(record, 1, 52);
        recordStop = new Ui.FinishRecording(this);
        recordStop.setOnClickListener(view -> finishRecording());
        actions.item(recordStop, 1, 52);
        importMedia = new Ui.Action(this, "导入音视频", Ui.Icon.FILE, Ui.Style.OUTLINE);
        importMedia.setOnClickListener(view -> openMediaPicker());
        actions.item(importMedia, 1, 52);
        area.addView(actions, -1, -2);
        footer.addView(area, -1, -2);
        return footer;
    }

    @Override public void projectChanged() {
        timeline = project.timelineDuration();
        ruler.setProject(project.tracks(), project.headFrames(), timeline);
        cursor = Math.min(cursor, timeline);
        renderTracks();
        updateButtons();
        updateTime();
        if (project.tracks().size() > displayedCount && displayedCount > 0) {
            scroll.post(() -> scroll.fullScroll(View.FOCUS_DOWN));
        }
        displayedCount = project.tracks().size();
    }

    @Override public void projectMessage(String message) {
        Toast.makeText(getApplicationContext(), message, Toast.LENGTH_SHORT).show();
    }

    @Override public void exportReadyToShare(Uri uri, String displayName) {
        Intent send = new Intent(Intent.ACTION_SEND);
        send.setType("audio/mpeg");
        send.putExtra(Intent.EXTRA_STREAM, uri);
        send.putExtra(Intent.EXTRA_SUBJECT, displayName);
        send.putExtra(Intent.EXTRA_TITLE, displayName);
        send.setClipData(new ClipData(displayName, new String[]{"audio/mpeg"}, new ClipData.Item(uri)));
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        Intent chooser = Intent.createChooser(send, "分享 " + displayName);
        chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        try {
            startActivity(chooser);
        } catch (ActivityNotFoundException unavailable) {
            projectMessage("未找到可分享的应用");
        }
    }

    private void renderTracks() {
        trackRows.clear();
        trackList.removeAllViews();
        List<Track> tracks = project.tracks();
        int count = selected().size();
        sectionTitle.setText(tracks.isEmpty() ? "音轨" : "多轨编辑  ·  " + tracks.size());
        selectAll.update(count == tracks.size() ? "取消全选" : "全选", Ui.Icon.CHECK);
        selectAll.setVisibility(tracks.isEmpty() ? View.GONE : View.VISIBLE);
        if (tracks.isEmpty()) {
            trackList.addView(emptyTracks(), -1, -2);
            return;
        }
        TextView gestures = new Ui.Phrases(this, 12, Ui.MUTED, "点按多选", "拖动移位", "拖两端置灰裁剪", "长按或点右上菜单精确剪辑");
        trackList.addView(gestures, -1, -2);
        Ui.gap(trackList, 9);
        LinearLayout lanes = Ui.column(this);
        lanes.setBackground(Ui.shape(this, Ui.PANEL, 16, Ui.BORDER));
        Ui.padding(lanes, 1, 3);
        trackList.addView(lanes, -1, -2);
        lanes.addView(new TimeTicks(this, timeline), -1, -2);
        for (Track track : tracks) {
            View rule = new View(this);
            rule.setBackgroundColor(0xff1e2f5e);
            lanes.addView(rule, -1, dp(1));
            TrackRow row = new TrackRow(track);
            trackRows.add(row);
            lanes.addView(row.view, -1, -2);
        }
    }

    private View emptyTracks() {
        LinearLayout card = Ui.column(this);
        card.setGravity(Gravity.CENTER);
        card.setMinimumHeight(dp(198));
        Ui.padding(card, 20, 18);
        card.setBackground(Ui.shape(this, Ui.PANEL, 20, Ui.BORDER));
        ImageView wave = new ImageView(this);
        wave.setBackground(Ui.shape(this, Ui.NAVY, 15, Ui.BORDER_STRONG));
        wave.setImageResource(R.drawable.brand_mark);
        Ui.padding(wave, 5, 5);
        card.addView(wave, dp(54), dp(54));
        Ui.gap(card, 14);
        TextView title = Ui.text(this, "还没有音轨", 16, Ui.TEXT);
        title.setTypeface(Ui.HEAVY);
        card.addView(title, -2, -2);
        Ui.gap(card, 8);
        TextView instructions = new Ui.Phrases(this, 13, Ui.MUTED, "录音", "导入音频", "从视频提取声音");
        instructions.setGravity(Gravity.CENTER);
        card.addView(instructions, -1, -2);
        return card;
    }

    private final class TrackRow {
        final Track track;
        final int clipInk;
        final LinearLayout view;
        final TextView name;
        final TextView meta;
        final Ui.Action menu;
        final WaveformView wave;

        TrackRow(Track track) {
            this.track = track;
            this.clipInk = Ui.trackInk(track.color);
            view = Ui.column(MainActivity.this);
            view.setPadding(dp(9), dp(2), dp(9), dp(10));
            view.setSelected(track.included);
            view.setBackground(Ui.shape(MainActivity.this, track.included ? Ui.alpha(clipInk, 26)
                    : Color.TRANSPARENT, 12, Color.TRANSPARENT));
            view.setContentDescription((track.included ? "已选 " : "未选 ") + track.name);
            view.setFocusable(true);
            View.OnClickListener toggle = v -> {
                stopPlayback(false);
                project.replace(track.withIncluded(!track.included));
            };
            View.OnLongClickListener precise = v -> {
                editTrack(track);
                return true;
            };
            view.setOnClickListener(toggle);
            view.setOnLongClickListener(precise);

            LinearLayout title = Ui.row(MainActivity.this);
            ImageView check = new ImageView(MainActivity.this);
            check.setImageDrawable(new Ui.Glyph(track.included ? Ui.Icon.CHECK_FILLED : Ui.Icon.BOX,
                    track.included ? clipInk : Ui.SUBTLE));
            check.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            title.addView(check, dp(20), dp(20));
            Ui.gap(title, 8);
            name = Ui.text(MainActivity.this, track.name, 15, Ui.TEXT);
            name.setTypeface(Ui.MEDIUM);
            name.setSingleLine(true);
            name.setOnClickListener(toggle);
            name.setOnLongClickListener(precise);
            title.addView(Ui.panText(name), new LinearLayout.LayoutParams(0, -2, 1));
            if (project.smartBlend()) {
                SmartBlend.Profile profile = project.blendProfiles().get(track.id);
                boolean vocal = profile != null ? profile.vocal
                        : (track.role == Track.ROLE_VOCAL || (track.role == Track.ROLE_AUTO && "录音".equals(track.kind)));
                Ui.gap(title, 6);
                title.addView(pillBadge(vocal ? "人声" : "背景",
                        vocal ? Ui.alpha(Ui.ACCENT, 34) : Ui.alpha(0xff38d6ff, 26),
                        vocal ? Ui.alpha(Ui.ACCENT, 110) : Ui.alpha(0xff38d6ff, 95),
                        vocal ? Ui.ACCENT : 0xff7ce6ff), -2, -2);
            }
            if (track.volume != Track.DEFAULT_VOLUME) {
                boolean muted = track.volume == 0;
                boolean boosted = track.volume > Track.DEFAULT_VOLUME;
                Ui.gap(title, 6);
                title.addView(pillBadge(muted ? "静音" : track.volume + "%",
                        muted ? Ui.alpha(Ui.RED, 34) : boosted ? Ui.alpha(Ui.ACCENT, 30) : Ui.SECONDARY_FILL,
                        muted ? Ui.alpha(Ui.RED, 115) : boosted ? Ui.alpha(Ui.ACCENT, 100) : Ui.BORDER_STRONG,
                        muted ? Ui.RED : boosted ? Ui.ACCENT : Ui.MUTED), -2, -2);
            }
            meta = Ui.text(MainActivity.this, restMeta(), 11, Ui.MUTED);
            meta.setTypeface(Ui.MONO);
            meta.setSingleLine(true);

            menu = new Ui.Action(MainActivity.this, "", Ui.Icon.DOTS, Ui.Style.PLAIN);
            menu.setContentDescription(track.name + "的更多操作");
            menu.setOnClickListener(v -> trackMenu(track, v));
            title.addView(menu, dp(48), -2);
            view.addView(title, -1, -2);
            view.addView(Ui.panText(meta), -1, -2);
            Ui.gap(view, 5);
            wave = new WaveformView(MainActivity.this, track, timeline, false);
            wave.setOnClickListener(toggle);
            wave.setOnLongClickListener(precise);
            wave.setTimelineEditor(project.headFrames(), project.tailFrames(), new WaveformView.ClipListener() {
                @Override public void started() { stopPlayback(false); }
                @Override public void previewing(Track draft, boolean trimming) {
                    meta.setTextColor(clipInk);
                    if (trimming) {
                        meta.setText("裁剪 " + Track.timecode(draft.trimStart) + " – "
                                + Track.timecode(draft.trimEnd) + "  ·  保留 "
                                + Track.timecode(draft.trimEnd - draft.trimStart));
                    } else {
                        long head = project.headFrames();
                        meta.setText("位置 " + Track.timecode(head + draft.leading) + " – "
                                + Track.timecode(head + draft.audioEnd()));
                    }
                }
                @Override public void committed(Track changed) { project.replace(changed); }
                @Override public void cancelled() {
                    meta.setTextColor(Ui.MUTED);
                    meta.setText(restMeta());
                }
            });
            view.addView(wave, -1, dp(54));
        }

        private TextView pillBadge(String label, int fill, int stroke, int textColor) {
            TextView badge = Ui.text(MainActivity.this, label, 10, textColor);
            badge.setTypeface(Ui.MEDIUM);
            badge.setSingleLine(true);
            badge.setBackground(Ui.shape(MainActivity.this, fill, 8, stroke));
            Ui.padding(badge, 7, 3);
            return badge;
        }

        private String restMeta() {
            String duration = Track.timecode(track.trimEnd - track.trimStart);
            if (track.leading > 0 || project.headFrames() > 0) {
                long head = project.headFrames();
                return duration + "  ·  " + Track.timecode(head + track.leading)
                        + " – " + Track.timecode(head + track.audioEnd());
            }
            return track.kind != null && !track.kind.isEmpty() ? track.kind + "  ·  " + duration : duration;
        }
    }

    private void updateButtons() {
        boolean idle = project.canEdit() && recorder == null && exportIds == null;
        int selectedSize = selected().size();
        boolean hasTracks = !project.tracks().isEmpty();
        headSilence.update(project.store.headSeconds, idle && hasTracks);
        tailSilence.update(project.store.tailSeconds, idle && hasTracks);
        selectedPlay.available(idle && selectedSize > 0);
        boolean preview = playing && SELECTED.equals(target);
        selectedPlay.setActivated(preview);
        selectedPlay.update(preview ? "暂停" : "播放所选", preview ? Ui.Icon.PAUSE : Ui.Icon.PLAY);
        ruler.setEnabled(idle && hasTracks);
        export.available(idle && hasTracks);
        selectAll.available(idle && hasTracks);
        updateSmartBlendBar(idle && hasTracks);
        recordingStatus.setVisibility(recorder == null ? View.GONE : View.VISIBLE);
        record.setVisibility(recorder == null ? View.VISIBLE : View.GONE);
        recordStop.recording(recorder != null);
        record.available(idle);
        importMedia.available(idle);
        String busy = project.busyMessage();
        busyRow.setVisibility(busy == null ? View.GONE : View.VISIBLE);
        progressLabel.setText(busy);
        if (playing) {
            scope.setTextColor(Ui.ACCENT);
            if (SELECTED.equals(target)) scope.setText("播放所选 · " + playingMix.size() + " 条");
            else scope.setText("单轨试听");
        } else {
            scope.setTextColor(selectedSize > 0 ? Ui.ACCENT : Ui.ON_INK_MUTED);
            scope.setText(hasTracks ? "已选 " + selectedSize + " 条" : "");
        }
        for (TrackRow row : trackRows) {
            row.view.setEnabled(idle);
            row.name.setEnabled(idle);
            row.wave.setEnabled(idle);
            row.menu.available(idle);
        }
        if (activeEditor != null) activeEditor.playbackChanged(playing && EDIT.equals(target));
        if (activeBlendSheet != null) activeBlendSheet.refresh();
        updateTime();
    }

    private void updateSmartBlendBar(boolean enabled) {
        boolean active = project.smartBlend() && !project.tracks().isEmpty();
        smartBlendBar.setEnabled(enabled);
        smartBlendPill.setEnabled(enabled);
        smartBlendBar.setAlpha(enabled ? 1f : 0.42f);
        smartBlendBar.setBackground(Ui.shape(this,
                active ? 0xff1c1a42 : Ui.PANEL, 16,
                active ? Ui.alpha(Ui.ACCENT, 175) : Ui.BORDER));
        smartBlendIcon.setImageDrawable(new Ui.Glyph(Ui.Icon.SPARK, active ? Ui.ACCENT : Ui.MUTED));
        smartBlendPill.setText(active ? "已开启" : "开启");
        smartBlendPill.setTextColor(active ? Ui.ON_ACCENT : Ui.TEXT);
        smartBlendPill.setBackground(Ui.shape(this,
                active ? Ui.ACCENT_FILL : Ui.SECONDARY_FILL, 18,
                active ? Color.TRANSPARENT : Ui.BORDER_STRONG));
        if (active) {
            int vocals = 0;
            int bgms = 0;
            Map<String, SmartBlend.Profile> profiles = project.blendProfiles();
            for (Track track : project.tracks()) {
                SmartBlend.Profile p = profiles.get(track.id);
                boolean isVocal = p != null ? p.vocal
                        : (track.role == Track.ROLE_VOCAL || (track.role == Track.ROLE_AUTO && "录音".equals(track.kind)));
                if (isVocal) vocals++;
                else bgms++;
            }
            smartBlendSubtitle.setTextColor(Ui.ACCENT);
            if (vocals > 0 && bgms > 0) {
                smartBlendSubtitle.setText("已开启 · " + vocals + " 人声 / " + bgms + " 背景 · 点击调整角色");
            } else if (vocals > 0) {
                smartBlendSubtitle.setText("已开启 · 人声清晰增强 · 点击调整角色");
            } else {
                smartBlendSubtitle.setText("已开启 · 点击指定人声音轨");
            }
        } else {
            smartBlendSubtitle.setTextColor(Ui.MUTED);
            smartBlendSubtitle.setText("突出人声 · 自动压低背景音乐");
        }
    }

    private void openSmartBlend() {
        if (!project.canEdit() || project.tracks().isEmpty()) return;
        stopPlayback(false);
        activeBlendSheet = new SmartBlendSheet(this, project);
        activeBlendSheet.open();
    }

    void toggleSmartBlend() {
        if (!project.canEdit() || project.tracks().isEmpty()) return;
        stopPlayback(false);
        project.setSmartBlend(!project.smartBlend());
    }

    void setTrackRole(Track track, int role) {
        if (!project.canEdit()) return;
        stopPlayback(false);
        project.replace(track.withRole(role));
    }

    void closedBlendSheet(SmartBlendSheet sheet) {
        if (activeBlendSheet == sheet) activeBlendSheet = null;
    }

    private void updateTime() {
        stop.available(playing || cursor > 0);
        clock.setText(Track.timecode(cursor));
        total.setText("/ " + Track.timecode(timeline));
        if (!seeking) ruler.setProgress(timeline == 0 ? 0 : (int) (cursor / (double) timeline * RULER_STEPS));
        for (TrackRow row : trackRows) row.wave.setPlayhead(cursor, cursor > 0 || playing);
    }

    private List<Track> selected() {
        List<Track> selected = new ArrayList<>();
        for (Track track : project.tracks()) if (track.included) selected.add(track);
        return selected;
    }

    private void playSelected(long start) {
        if (!project.canEdit() || recorder != null) return;
        List<Track> audible = selected();
        if (!audible.isEmpty()) startPlayback(SELECTED, project.mix(audible), start);
    }

    void auditionEdit(Track track) {
        if (playing && EDIT.equals(target)) stopPlayback(false);
        else startPlayback(EDIT, TimelineMix.audition(track), 0);
    }

    void stopEditAudition() {
        if (playing && EDIT.equals(target)) stopPlayback(false);
    }

    private void startPlayback(String mode, TimelineMix mix, long requestedStart) {
        stopPlayback(false);
        if (audioManager.requestAudioFocus(focusRequest) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            projectMessage("当前无法播放，请稍后再试");
            return;
        }
        long end = mix.duration;
        long start = requestedStart >= end ? 0 : requestedStart;
        target = mode;
        playingMix = mix.audible;
        playing = true;
        if (!EDIT.equals(mode)) cursor = start;
        player.start(project.store.audioDirectory, mix, start, error -> {
            if (!EDIT.equals(target)) cursor = error == null ? end : cursor;
            playing = false;
            playingMix = Collections.emptyList();
            audioManager.abandonAudioFocusRequest(focusRequest);
            updateButtons();
            if (error != null) projectMessage("音频播放中断，请重试");
        });
        updateButtons();
        restartTick();
    }

    private void stopPlayback(boolean reset) {
        if (playing) {
            if (!EDIT.equals(target)) cursor = player.position();
            player.stop();
            audioManager.abandonAudioFocusRequest(focusRequest);
            playing = false;
            playingMix = Collections.emptyList();
        }
        if (reset) cursor = 0;
        if (clock != null) updateButtons();
    }

    private void seek(long frame) {
        if (!project.canEdit() || recorder != null || EDIT.equals(target) && playing) return;
        if (playing) playSelected(frame);
        else {
            cursor = frame;
            updateTime();
        }
    }

    private void restartTick() {
        handler.removeCallbacks(tick);
        handler.post(tick);
    }

    private void editTrack(Track track) {
        stopPlayback(false);
        activeEditor = new EditSheet(this, track);
        activeEditor.open();
    }

    boolean saveEdit(Track track) {
        stopEditAudition();
        return project.replace(track);
    }

    void closedEditor(EditSheet editor) {
        stopEditAudition();
        if (activeEditor == editor) activeEditor = null;
    }

    void confirmDeleteTrack(Track track) {
        stopPlayback(false);
        LinearLayout detail = Ui.column(this);
        Ui.padding(detail, 24, 8);
        TextView name = Ui.text(this, track.name, 16, Ui.TEXT);
        detail.addView(Ui.panText(name), -1, -2);
        new AlertDialog.Builder(this)
                .setTitle("从工程删除？")
                .setView(detail)
                .setNegativeButton("取消", null)
                .setPositiveButton("删除", (dialog, which) -> {
                    if (project.remove(track) && activeEditor != null) activeEditor.dismiss();
                }).show();
    }

    private void trackMenu(Track track, View anchor) {
        PopupMenu menu = new PopupMenu(this, anchor);
        menu.getMenu().add("精确剪辑");
        menu.getMenu().add("重命名");
        menu.getMenu().add("删除音轨");
        menu.setOnMenuItemClickListener(item -> {
            if ("精确剪辑".contentEquals(item.getTitle())) {
                editTrack(track);
            } else if ("重命名".contentEquals(item.getTitle())) {
                EditText name = new EditText(this);
                name.setSingleLine(true);
                name.setFilters(new InputFilter[]{new InputFilter.LengthFilter(100)});
                name.setText(track.name);
                name.setTextColor(Ui.TEXT);
                name.setTextSize(15);
                name.setBackground(Ui.shape(this, Ui.INK, 10, Ui.BORDER_STRONG));
                name.setBackgroundTintList(null);
                Ui.padding(name, 12, 10);
                name.setMinimumHeight(dp(48));
                name.selectAll();
                name.setContentDescription("音轨名称");
                LinearLayout field = Ui.column(this);
                Ui.padding(field, 24, 10);
                field.addView(name, -1, -2);
                AlertDialog rename = new AlertDialog.Builder(this).setTitle("重命名音轨").setView(field)
                        .setNegativeButton("取消", null).setPositiveButton("保存", null).create();
                rename.setOnShowListener(event -> rename.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
                    String updated = name.getText().toString().trim();
                    if (updated.isEmpty()) {
                        name.setError("请输入名称");
                    } else if (project.replace(track.edited(updated, track.trimStart, track.trimEnd,
                            track.leading, track.trailing))) {
                        rename.dismiss();
                    }
                }));
                rename.show();
            } else {
                confirmDeleteTrack(track);
            }
            return true;
        });
        menu.show();
    }

    private void requestRecording() {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, MICROPHONE);
        } else startRecording();
    }

    private void startRecording() {
        if (!project.canEdit() || recorder != null) return;
        stopPlayback(false);
        MediaRecorder next = Build.VERSION.SDK_INT >= 31 ? new MediaRecorder(this) : new MediaRecorder();
        File file = null;
        try {
            file = File.createTempFile("record-", ".m4a", getCacheDir());
            next.setAudioSource(MediaRecorder.AudioSource.MIC);
            next.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4);
            next.setAudioEncoder(MediaRecorder.AudioEncoder.AAC);
            next.setAudioChannels(1);
            next.setAudioSamplingRate(Track.SAMPLE_RATE);
            next.setAudioEncodingBitRate(128_000);
            next.setOnErrorListener((failed, what, extra) -> {
                if (recorder != failed) return;
                recorder = null;
                recordingFile.delete();
                recordingFile = null;
                failed.release();
                getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                updateButtons();
                projectMessage("录音已中断，请重新录制");
            });
            next.setOutputFile(file.getAbsolutePath());
            next.prepare();
            next.start();
            recorder = next;
            recordingFile = file;
            recordedAt = SystemClock.elapsedRealtime();
            shownRecordingSeconds = -1;
            recordingTime.setText("00:00");
            getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            updateButtons();
            restartTick();
            recordStop.announceForAccessibility("正在录音");
            recordStop.post(() -> {
                if (recorder == next) recordStop.requestRectangleOnScreen(
                        new android.graphics.Rect(0, -recordingStatus.getHeight(), recordStop.getWidth(), recordStop.getHeight()), true);
            });
        } catch (IOException | RuntimeException problem) {
            next.release();
            if (file != null) file.delete();
            projectMessage("无法开始录音，请检查麦克风权限和可用空间");
        }
    }

    private void finishRecording() {
        if (recorder == null) return;
        MediaRecorder current = recorder;
        File file = recordingFile;
        recorder = null;
        recordingFile = null;
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        try {
            current.stop();
        } catch (RuntimeException tooShort) {
            file.delete();
            updateButtons();
            projectMessage("录音时间太短，请再录一段");
            return;
        } finally {
            current.release();
        }
        String time = new SimpleDateFormat("HH:mm:ss", Locale.ROOT).format(new Date());
        project.add(Collections.singletonList(new EditorProject.ImportItem(Uri.fromFile(file), "录音 " + time, file)),
                Ui.TRACK_COLORS);
    }

    private void openMediaPicker() {
        stopPlayback(false);
        Intent pick = new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE);
        pick.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{"audio/*", "video/*"});
        pick.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
        startActivityForResult(pick, PICK_MEDIA);
    }

    private void showExport() {
        stopPlayback(false);
        Dialog sheet = new Dialog(this);
        LinearLayout body = Ui.column(this);
        Ui.padding(body, 18, 16);
        body.setBackground(Ui.shape(this, Ui.SHEET, 22, Ui.BORDER_STRONG));

        LinearLayout header = Ui.row(this);
        TextView title = Ui.text(this, "导出 MP3", 21, Ui.TEXT);
        title.setTypeface(Ui.HEAVY);
        header.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        Ui.Action close = new Ui.Action(this, "", Ui.Icon.CLOSE, Ui.Style.PLAIN);
        close.setContentDescription("关闭导出面板");
        close.setOnClickListener(v -> sheet.dismiss());
        header.addView(close, dp(48), -2);
        body.addView(header, -1, -2);
        Ui.gap(body, 4);
        body.addView(project.smartBlend()
                ? new Ui.Phrases(this, 13, Ui.MUTED, "立体声", "44.1 kHz", "可变码率", "智能融合")
                : new Ui.Phrases(this, 13, Ui.MUTED, "立体声", "44.1 kHz", "可变码率"), -1, -2);
        Ui.gap(body, 14);

        List<Track> all = project.tracks();
        List<Track> selected = selected();
        boolean[] useSelected = {false};
        if (!selected.isEmpty() && selected.size() != all.size()) {
            TextView scopeLabel = Ui.text(this, "导出范围", 12, Ui.MUTED);
            scopeLabel.setTypeface(Ui.MEDIUM);
            body.addView(scopeLabel, -1, -2);
            Ui.gap(body, 6);
            LinearLayout scopeRow = Ui.row(this);
            TextView allChip = Ui.text(this, "全部音轨 · " + all.size() + " 条", 13, Ui.TEXT);
            TextView selChip = Ui.text(this, "所选音轨 · " + selected.size() + " 条", 13, Ui.MUTED);
            Runnable syncScope = () -> {
                styleExportChip(allChip, !useSelected[0]);
                styleExportChip(selChip, useSelected[0]);
            };
            allChip.setOnClickListener(v -> { useSelected[0] = false; syncScope.run(); });
            selChip.setOnClickListener(v -> { useSelected[0] = true; syncScope.run(); });
            syncScope.run();
            scopeRow.addView(allChip, new LinearLayout.LayoutParams(0, dp(42), 1));
            Ui.gap(scopeRow, 8);
            scopeRow.addView(selChip, new LinearLayout.LayoutParams(0, dp(42), 1));
            body.addView(scopeRow, -1, -2);
            Ui.gap(body, 14);
        }

        TextView nameLabel = Ui.text(this, "文件名", 12, Ui.MUTED);
        nameLabel.setTypeface(Ui.MEDIUM);
        body.addView(nameLabel, -1, -2);
        Ui.gap(body, 6);

        LinearLayout nameBox = Ui.row(this);
        nameBox.setBackground(Ui.shape(this, Ui.INK, 12, Ui.BORDER_STRONG));
        nameBox.setMinimumHeight(dp(48));
        String stamp = new SimpleDateFormat("yyyyMMdd-HHmmss", Locale.ROOT).format(new Date());
        EditText nameInput = new EditText(this);
        nameInput.setSingleLine(true);
        nameInput.setImeOptions(EditorInfo.IME_ACTION_DONE);
        nameInput.setFilters(new InputFilter[]{new InputFilter.LengthFilter(80)});
        nameInput.setText("音轨工坊-" + stamp);
        nameInput.setHint("输入文件名");
        nameInput.setHintTextColor(Ui.SUBTLE);
        nameInput.setTextColor(Ui.TEXT);
        nameInput.setTextSize(15);
        nameInput.setBackground(null);
        nameInput.setPadding(dp(12), dp(10), dp(4), dp(10));
        nameInput.setContentDescription("导出文件名");
        nameInput.setSelectAllOnFocus(true);
        nameBox.addView(nameInput, new LinearLayout.LayoutParams(0, -2, 1));

        TextView ext = Ui.text(this, ".mp3", 14, Ui.MUTED);
        ext.setTypeface(Ui.MONO);
        ext.setPadding(dp(4), 0, dp(12), 0);
        nameBox.addView(ext, -2, -2);
        body.addView(nameBox, -1, -2);

        TextView nameError = Ui.text(this, "请输入有效文件名（不含 / \\ : * ? 等符号）", 12, Ui.RED);
        nameError.setPadding(dp(2), dp(5), dp(2), 0);
        nameError.setVisibility(View.GONE);
        body.addView(nameError, -1, -2);
        Ui.gap(body, 16);

        FitRow actions = new FitRow(this, 9);
        Ui.Action shareButton = new Ui.Action(this, "导出并分享", Ui.Icon.SHARE, Ui.Style.PRIMARY);
        shareButton.setOnClickListener(view -> {
            String safeName = Mp3Export.sanitizeFileName(nameInput.getText().toString());
            if (safeName == null) {
                nameError.setVisibility(View.VISIBLE);
                return;
            }
            List<Track> chosen = useSelected[0] ? selected : all;
            sheet.dismiss();
            project.exportAndShare(chosen, safeName);
        });
        actions.item(shareButton, 1, 52);

        Ui.Action saveButton = new Ui.Action(this, "保存到本地", Ui.Icon.EXPORT, Ui.Style.OUTLINE);
        saveButton.setOnClickListener(view -> {
            String safeName = Mp3Export.sanitizeFileName(nameInput.getText().toString());
            if (safeName == null) {
                nameError.setVisibility(View.VISIBLE);
                return;
            }
            chooseDestination(sheet, useSelected[0] ? selected : all, safeName);
        });
        actions.item(saveButton, 1, 52);
        body.addView(actions, -1, -2);

        nameInput.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) {
                boolean valid = Mp3Export.sanitizeFileName(s.toString()) != null;
                nameError.setVisibility(valid ? View.GONE : View.VISIBLE);
                shareButton.available(valid);
                saveButton.available(valid);
            }
            @Override public void afterTextChanged(Editable s) {}
        });

        ScrollView choices = new ScrollView(this);
        choices.setVerticalScrollBarEnabled(false);
        choices.addView(body, -1, -2);
        showSheet(sheet, choices);
    }

    private void styleExportChip(TextView chip, boolean active) {
        chip.setTypeface(active ? Ui.HEAVY : Ui.MEDIUM);
        chip.setTextColor(active ? Ui.TEXT : Ui.MUTED);
        chip.setGravity(Gravity.CENTER);
        chip.setSingleLine(true);
        chip.setClickable(true);
        chip.setFocusable(true);
        chip.setBackground(Ui.shape(this,
                active ? Ui.alpha(Ui.ACCENT, 34) : Ui.INK, 12,
                active ? Ui.alpha(Ui.ACCENT, 165) : Ui.BORDER));
    }

    private void chooseDestination(Dialog sheet, List<Track> mix, String fileName) {
        exportIds = new ArrayList<>();
        for (Track track : mix) exportIds.add(track.id);
        sheet.dismiss();
        updateButtons();
        Intent save = new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                .setType("audio/mpeg").putExtra(Intent.EXTRA_TITLE, fileName);
        startActivityForResult(save, SAVE_MP3);
    }

    void showSheet(Dialog dialog, View body) {
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        android.widget.FrameLayout inset = new android.widget.FrameLayout(this);
        inset.setPadding(dp(10), 0, dp(10), dp(12));
        inset.addView(body, -1, -2);
        dialog.setContentView(inset);
        dialog.setCanceledOnTouchOutside(true);
        Window window = dialog.getWindow();
        window.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE |
                WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);
        window.setGravity(Gravity.BOTTOM);
        dialog.show();
        window.setLayout(-1, -2);
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request == SAVE_MP3) {
            List<Track> mix = new ArrayList<>();
            if (exportIds != null) {
                for (Track track : project.tracks()) if (exportIds.contains(track.id)) mix.add(track);
            }
            exportIds = null;
            updateButtons();
            if (result == RESULT_OK && data != null && data.getData() != null) project.export(mix, data.getData());
        } else if (request == PICK_MEDIA && result == RESULT_OK && data != null) {
            Set<Uri> sources = new LinkedHashSet<>();
            ClipData multiple = data.getClipData();
            if (multiple != null) {
                for (int i = 0; i < multiple.getItemCount(); i++) {
                    Uri uri = multiple.getItemAt(i).getUri();
                    if (uri != null) sources.add(uri);
                }
            }
            if (data.getData() != null) sources.add(data.getData());
            List<EditorProject.ImportItem> items = new ArrayList<>();
            for (Uri uri : sources) items.add(new EditorProject.ImportItem(uri, null, null));
            project.add(items, Ui.TRACK_COLORS);
        }
    }

    @Override public void onRequestPermissionsResult(int request, String[] permissions, int[] grants) {
        super.onRequestPermissionsResult(request, permissions, grants);
        if (request == MICROPHONE) {
            if (grants.length > 0 && grants[0] == PackageManager.PERMISSION_GRANTED) startRecording();
            else projectMessage("开启麦克风权限后即可录音");
        }
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        state.putStringArrayList("exportIds", exportIds);
        state.putLong("cursor", cursor);
        super.onSaveInstanceState(state);
    }

    @Override protected void onStop() {
        stopPlayback(false);
        finishRecording();
        super.onStop();
    }

    @Override protected void onDestroy() {
        handler.removeCallbacks(tick);
        if (activeEditor != null) activeEditor.dismiss();
        if (activeBlendSheet != null) activeBlendSheet.dismiss();
        project.detach(this);
        super.onDestroy();
    }

    int dp(float value) { return Ui.dp(this, value); }
}
