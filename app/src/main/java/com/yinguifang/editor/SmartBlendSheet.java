package com.yinguifang.editor;

import android.app.Dialog;
import android.graphics.Color;
import android.view.Gravity;
import android.view.View;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import java.util.List;
import java.util.Map;

/** Interactive Smart Blend configuration sheet for toggling auto-ducking and per-track vocal/BGM roles. */
final class SmartBlendSheet {
    private final MainActivity activity;
    private final EditorProject project;
    private final Dialog dialog;
    private LinearLayout switchCard;
    private TextView switchSummary;
    private TextView switchPill;
    private LinearLayout trackRowsContainer;

    SmartBlendSheet(MainActivity activity, EditorProject project) {
        this.activity = activity;
        this.project = project;
        this.dialog = new Dialog(activity);
    }

    void open() {
        ScrollView area = new ScrollView(activity);
        area.setVerticalScrollBarEnabled(false);
        area.setBackground(Ui.shape(activity, Ui.SHEET, 22, Ui.BORDER_STRONG));
        LinearLayout content = Ui.column(activity);
        Ui.padding(content, 18, 14);

        LinearLayout header = Ui.row(activity);
        ImageView spark = new ImageView(activity);
        spark.setImageDrawable(new Ui.Glyph(Ui.Icon.SPARK, Ui.ACCENT));
        spark.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        header.addView(spark, dp(22), dp(22));
        Ui.gap(header, 8);
        TextView title = Ui.text(activity, "智能融合", 21, Ui.TEXT);
        title.setTypeface(Ui.HEAVY);
        header.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        Ui.Action close = new Ui.Action(activity, "", Ui.Icon.CLOSE, Ui.Style.PLAIN);
        close.setContentDescription("关闭智能融合设置");
        close.setOnClickListener(v -> dialog.dismiss());
        header.addView(close, dp(48), -2);
        content.addView(header, -1, -2);

        TextView desc = Ui.text(activity,
                "人声说话时平滑压低背景音乐，停顿时自然回升，并增强人声清晰度。试听与 MP3 导出同步生效。",
                12, Ui.MUTED);
        desc.setLineSpacing(dp(3), 1f);
        content.addView(desc, -1, -2);
        Ui.gap(content, 14);

        // Master toggle card
        switchCard = Ui.row(activity);
        switchCard.setMinimumHeight(dp(58));
        switchCard.setClickable(true);
        switchCard.setFocusable(true);
        Ui.padding(switchCard, 14, 10);
        LinearLayout switchText = Ui.column(activity);
        TextView switchTitle = Ui.text(activity, "开启智能融合", 15, Ui.TEXT);
        switchTitle.setTypeface(Ui.HEAVY);
        switchText.addView(switchTitle, -1, -2);
        Ui.gap(switchText, 3);
        switchSummary = Ui.text(activity, "", 12, Ui.MUTED);
        switchText.addView(switchSummary, -1, -2);
        switchCard.addView(switchText, new LinearLayout.LayoutParams(0, -2, 1));
        Ui.gap(switchCard, 10);

        switchPill = Ui.text(activity, "", 13, Ui.TEXT);
        switchPill.setTypeface(Ui.HEAVY);
        switchPill.setGravity(Gravity.CENTER);
        switchPill.setMinimumWidth(dp(70));
        Ui.padding(switchPill, 14, 8);
        switchCard.addView(switchPill, -2, -2);
        switchCard.setOnClickListener(v -> activity.toggleSmartBlend());
        content.addView(switchCard, -1, -2);
        Ui.gap(content, 15);

        TextView listTitle = Ui.text(activity, "音轨角色分配", 13, Ui.MUTED);
        listTitle.setTypeface(Ui.MEDIUM);
        content.addView(listTitle, -1, -2);
        Ui.gap(content, 8);

        trackRowsContainer = Ui.column(activity);
        content.addView(trackRowsContainer, -1, -2);
        Ui.gap(content, 16);

        Ui.Action done = new Ui.Action(activity, "完成", Ui.Icon.CHECK, Ui.Style.WHITE_KEY);
        done.setOnClickListener(v -> dialog.dismiss());
        content.addView(done, -1, dp(48));

        refresh();
        area.addView(content, -1, -2);
        dialog.setOnDismissListener(event -> activity.closedBlendSheet(this));
        activity.showSheet(dialog, area);
    }

    void refresh() {
        if (switchCard == null) return;
        boolean enabled = project.smartBlend();
        List<Track> tracks = project.tracks();
        Map<String, SmartBlend.Profile> profiles = project.blendProfiles();

        switchCard.setBackground(Ui.shape(activity,
                enabled ? 0xff1e1b46 : Ui.INK, 15,
                enabled ? Ui.alpha(Ui.ACCENT, 180) : Ui.BORDER));
        switchPill.setText(enabled ? "已开启" : "未开启");
        switchPill.setTextColor(enabled ? Ui.ON_ACCENT : Ui.MUTED);
        switchPill.setBackground(Ui.shape(activity,
                enabled ? Ui.ACCENT_FILL : Ui.SECONDARY_FILL, 20,
                enabled ? Color.TRANSPARENT : Ui.BORDER_STRONG));

        int vocalCount = 0;
        int bgmCount = 0;
        for (Track track : tracks) {
            SmartBlend.Profile profile = profiles.get(track.id);
            boolean vocal = profile != null ? profile.vocal : fallbackVocal(track);
            if (vocal) vocalCount++;
            else bgmCount++;
        }
        if (enabled) {
            if (vocalCount > 0 && bgmCount > 0) {
                switchSummary.setText("动态闪避生效中 · " + vocalCount + " 人声 / " + bgmCount + " 背景");
            } else if (vocalCount > 0) {
                switchSummary.setText("人声增强生效中 · " + vocalCount + " 条人声");
            } else {
                switchSummary.setText("请将人声音轨设为「人声」以触发闪避");
            }
            switchSummary.setTextColor(Ui.ACCENT);
        } else {
            switchSummary.setText("已识别 " + vocalCount + " 人声 / " + bgmCount + " 背景，点右侧开启");
            switchSummary.setTextColor(Ui.MUTED);
        }

        trackRowsContainer.removeAllViews();
        for (int i = 0; i < tracks.size(); i++) {
            if (i > 0) Ui.gap(trackRowsContainer, 8);
            Track track = tracks.get(i);
            SmartBlend.Profile profile = profiles.get(track.id);
            trackRowsContainer.addView(buildTrackRoleRow(track, profile), -1, -2);
        }
    }

    private View buildTrackRoleRow(Track track, SmartBlend.Profile profile) {
        LinearLayout row = Ui.column(activity);
        row.setBackground(Ui.shape(activity, Ui.INK, 14, Ui.BORDER));
        Ui.padding(row, 12, 10);

        boolean resolvedVocal = profile != null ? profile.vocal : fallbackVocal(track);
        String reason = profile != null ? profile.reason
                : (track.role == Track.ROLE_VOCAL ? "已手动设为人声"
                : track.role == Track.ROLE_BGM ? "已手动设为背景" : "正在分析特征…");

        LinearLayout top = Ui.row(activity);
        ImageView roleIcon = new ImageView(activity);
        roleIcon.setImageDrawable(new Ui.Glyph(resolvedVocal ? Ui.Icon.MIC : Ui.Icon.MUSIC,
                resolvedVocal ? Ui.ACCENT : 0xff38d6ff));
        roleIcon.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        top.addView(roleIcon, dp(18), dp(18));
        Ui.gap(top, 8);

        LinearLayout info = Ui.column(activity);
        TextView name = Ui.text(activity, track.name, 14, Ui.TEXT);
        name.setTypeface(Ui.MEDIUM);
        name.setSingleLine(true);
        info.addView(Ui.panText(name), -1, -2);
        Ui.gap(info, 2);
        String subText = (resolvedVocal ? "当前：人声" : "当前：背景") + " · " + reason
                + (track.volume != Track.DEFAULT_VOLUME ? " · 音量 " + track.volume + "%" : "");
        TextView sub = Ui.text(activity, subText, 11, Ui.MUTED);
        sub.setSingleLine(true);
        info.addView(Ui.panText(sub), -1, -2);
        top.addView(info, new LinearLayout.LayoutParams(0, -2, 1));
        row.addView(top, -1, -2);

        Ui.gap(row, 9);
        LinearLayout chips = Ui.row(activity);
        chips.addView(roleChip("自动", track.role == Track.ROLE_AUTO, 0xff2b3f75, Ui.TEXT,
                () -> activity.setTrackRole(track, Track.ROLE_AUTO)),
                new LinearLayout.LayoutParams(0, dp(36), 1));
        Ui.gap(chips, 6);
        chips.addView(roleChip("人声", track.role == Track.ROLE_VOCAL, Ui.ACCENT_FILL, Ui.ON_ACCENT,
                () -> activity.setTrackRole(track, Track.ROLE_VOCAL)),
                new LinearLayout.LayoutParams(0, dp(36), 1));
        Ui.gap(chips, 6);
        chips.addView(roleChip("背景音乐", track.role == Track.ROLE_BGM, 0xff1c4d7a, 0xff9be7ff,
                () -> activity.setTrackRole(track, Track.ROLE_BGM)),
                new LinearLayout.LayoutParams(0, dp(36), 1));
        row.addView(chips, -1, -2);
        return row;
    }

    private TextView roleChip(String label, boolean active, int activeFill, int activeText, Runnable onClick) {
        TextView chip = Ui.text(activity, label, 12, active ? activeText : Ui.MUTED);
        chip.setTypeface(active ? Ui.HEAVY : Ui.MEDIUM);
        chip.setGravity(Gravity.CENTER);
        chip.setSingleLine(true);
        chip.setClickable(true);
        chip.setFocusable(true);
        chip.setBackground(Ui.shape(activity,
                active ? activeFill : Ui.PANEL, 10,
                active ? Color.TRANSPARENT : Ui.BORDER));
        chip.setOnClickListener(v -> onClick.run());
        return chip;
    }

    private static boolean fallbackVocal(Track track) {
        if (track.role == Track.ROLE_VOCAL) return true;
        if (track.role == Track.ROLE_BGM) return false;
        return "录音".equals(track.kind);
    }

    void dismiss() { dialog.dismiss(); }

    private int dp(float size) { return activity.dp(size); }
}
