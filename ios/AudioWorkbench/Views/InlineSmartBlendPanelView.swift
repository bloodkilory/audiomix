import SwiftUI
import UIKit

/// Inline Smart Blend Studio Panel displayed directly in the iPadOS left console column,
/// eliminating unnecessary modal sheets on large iPad displays per Apple HIG "Designing for iPadOS".
struct InlineSmartBlendPanelView: View {
    @Bindable var vm: ProjectViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isActive: Bool { vm.effectiveSmartBlend }
    private var isEnabled: Bool { vm.canEdit && !vm.tracks.isEmpty }
    private var isSeniorScale: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if isSeniorScale {
                    VStack(alignment: .leading, spacing: 10) {
                        headerCopy
                        toggleButton
                    }
                } else {
                    HStack(spacing: 10) {
                        headerCopy
                        Spacer(minLength: 4)
                        toggleButton
                    }
                }
            }

            // Inline role assignment rows when Pro is active and tracks exist
            if vm.entitlement.isPro && !vm.tracks.isEmpty {
                Divider().overlay(Theme.border)
                VStack(spacing: 8) {
                    ForEach(Array(vm.tracks.enumerated()), id: \.element.id) { index, track in
                        inlineRoleRow(track: track, index: index)
                    }
                }
            }
        }
        .padding(14)
        .higContentCard(
            cornerRadius: Theme.cardRadius,
            fill: isActive ? Theme.accent.opacity(0.09) : Theme.surface,
            border: isActive ? Theme.accent.opacity(0.55) : Theme.border
        )
        .opacity(isEnabled || !vm.entitlement.isPro ? 1 : 0.5)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ipad.inlineSmartBlend")
    }

    private func inlineRoleRow(track: Track, index: Int) -> some View {
        let isVocal = vm.resolvedIsVocal(track)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: isVocal ? "mic.fill" : "music.note")
                    .font(.caption)
                    .foregroundStyle(isVocal ? Theme.accent : Theme.bgmTint)
                Text(track.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(isVocal ? "smartblend.role.vocal" : "smartblend.role.bgm_short")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(isVocal ? Theme.accent : Theme.bgmTint)
            }

            Group {
                if isSeniorScale {
                    VStack(spacing: 6) {
                        roleButtons(track: track, index: index)
                    }
                } else {
                    HStack(spacing: 5) {
                        roleButtons(track: track, index: index)
                    }
                }
            }
        }
    }

    private var headerCopy: some View {
        Group {
            if isSeniorScale {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isActive ? Theme.accent : Theme.inkSecondary)
                        Text("smartblend.title")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.inkPrimary)
                        if !vm.entitlement.isPro {
                            Text("PRO")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.accent, in: Capsule())
                        }
                    }
                    Text(statusLine)
                        .font(.caption)
                        .foregroundStyle(isActive ? Theme.accent : Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isActive ? Theme.accent : Theme.inkSecondary)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("smartblend.title")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Theme.inkPrimary)
                            if !vm.entitlement.isPro {
                                Text("PRO")
                                    .font(.caption2.weight(.heavy))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.accent, in: Capsule())
                            }
                        }
                        Text(statusLine)
                            .font(.caption)
                            .foregroundStyle(isActive ? Theme.accent : Theme.inkSecondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var toggleButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            vm.handleTapSmartBlendToggle()
        } label: {
            Text(isActive ? "smartblend.on" : "smartblend.enable")
                .font((isSeniorScale ? Font.subheadline : Font.caption).weight(.bold))
                .foregroundStyle(isActive ? .white : Theme.inkPrimary)
                .contentTransition(.identity)
                .transaction { $0.animation = nil }
                .padding(.horizontal, 14)
                .padding(.vertical, isSeniorScale ? 10 : 7)
                .frame(maxWidth: isSeniorScale ? .infinity : nil, minHeight: isSeniorScale ? 46 : 32)
                .background(isActive ? Theme.accent : Theme.surfaceSubtle, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityIdentifier("smartBlend.togglePill")
    }

    @ViewBuilder
    private func roleButtons(track: Track, index: Int) -> some View {
        ForEach(TrackRole.allCases) { role in
            let selected = track.role == role
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                vm.setTrackRole(track, role: role)
            } label: {
                Text(role.localizedTitle)
                    .font((isSeniorScale ? Font.footnote : Font.caption2).weight(selected ? .bold : .medium))
                    .foregroundStyle(selected ? (role == .auto ? Theme.inkPrimary : .white) : Theme.inkSecondary)
                    .frame(maxWidth: .infinity, minHeight: isSeniorScale ? 44 : 28)
                    .background {
                        Theme.cardShape(8)
                            .fill(selected
                                  ? (role == .vocal ? Theme.accent : role == .bgm ? Theme.bgmTint : Theme.borderStrong)
                                  : Theme.surfaceSubtle)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("smartBlend.role.\(index).\(role.rawValue)")
        }
    }

    private var statusLine: String {
        if isActive {
            let c = vm.smartBlendCounts
            if c.vocals > 0 && c.bgms > 0 {
                return String(format: NSLocalizedString("smartblend.sheet.status_ducking", comment: ""), c.vocals, c.bgms)
            } else if c.vocals > 0 {
                return String(format: NSLocalizedString("smartblend.sheet.status_vocal_only", comment: ""), c.vocals)
            }
            return NSLocalizedString("smartblend.sheet.status_need_vocal", comment: "")
        }
        return NSLocalizedString("smartblend.subtitle.idle", comment: "")
    }
}
