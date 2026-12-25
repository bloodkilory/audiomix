import SwiftUI
import UIKit

/// Top Smart Blend control card: shows live vocal/BGM separation summary, Pro badge when Free,
/// and provides both one-tap toggle and full configuration sheet entry.
struct SmartBlendBannerView: View {
    @Bindable var vm: ProjectViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isActive: Bool { vm.effectiveSmartBlend }
    private var isEnabled: Bool { vm.canEdit && !vm.tracks.isEmpty }

    var body: some View {
        Button {
            vm.openSmartBlendSheet()
        } label: {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 10) {
                        leadingContent
                        togglePill
                    }
                } else {
                    HStack(spacing: 12) {
                        leadingContent
                        Spacer(minLength: 8)
                        togglePill
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .higContentCard(
                cornerRadius: Theme.innerCardRadius + 2,
                fill: isActive ? Theme.accent.opacity(0.11) : Theme.surface,
                border: isActive ? Theme.accent.opacity(0.65) : Theme.border
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.48)
        .accessibilityIdentifier("smartBlend.banner")
    }

    private var leadingContent: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(isActive ? Theme.accent : Theme.inkSecondary)
                        Text("smartblend.title")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Theme.inkPrimary)
                        if !vm.entitlement.isPro {
                            Text("PRO")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Theme.accent, in: Capsule())
                        }
                    }

                    Text(subtitleText)
                        .font(.subheadline)
                        .foregroundStyle(isActive ? Theme.accent : Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isActive ? Theme.accent : Theme.inkSecondary)
                        .frame(width: 24)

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

                        Text(subtitleText)
                            .font(.caption)
                            .foregroundStyle(isActive ? Theme.accent : Theme.inkSecondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
        }
    }

    private var togglePill: some View {
        let senior = dynamicTypeSize.isAccessibilitySize
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            vm.handleTapSmartBlendToggle()
        } label: {
            Text(isActive ? "smartblend.on" : "smartblend.enable")
                .font((senior ? Font.subheadline : Font.caption).weight(.bold))
                .foregroundStyle(isActive ? .white : Theme.inkPrimary)
                .contentTransition(.identity)
                .transaction { $0.animation = nil }
                .padding(.horizontal, 16)
                .padding(.vertical, senior ? 10 : 8)
                .frame(maxWidth: senior ? .infinity : nil, minHeight: senior ? 48 : 36)
                .frame(minWidth: 64)
                .background {
                    Capsule()
                        .fill(isActive ? Theme.accent : Theme.surfaceSubtle)
                }
                .overlay {
                    if !isActive {
                        Capsule()
                            .strokeBorder(Theme.borderStrong, lineWidth: senior ? 1.5 : 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityIdentifier("smartBlend.togglePill")
    }

    private var subtitleText: String {
        if isActive {
            let counts = vm.smartBlendCounts
            if counts.vocals > 0 && counts.bgms > 0 {
                return String(
                    format: NSLocalizedString("smartblend.subtitle.active_mix", comment: ""),
                    counts.vocals, counts.bgms
                )
            } else if counts.vocals > 0 {
                return NSLocalizedString("smartblend.subtitle.active_vocal", comment: "")
            } else {
                return NSLocalizedString("smartblend.subtitle.assign_vocal", comment: "")
            }
        }
        return NSLocalizedString("smartblend.subtitle.idle", comment: "")
    }
}
