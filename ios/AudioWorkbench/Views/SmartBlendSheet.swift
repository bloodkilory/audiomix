import SwiftUI
import UIKit

/// Smart Blend Configuration Sheet: master toggle + transparent acoustic reason + per-track role override.
struct SmartBlendSheet: View {
    @Bindable var vm: ProjectViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("smartblend.sheet.desc")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkSecondary)

                    masterToggleCard

                    Text("smartblend.sheet.roles_header")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.inkSecondary)
                        .padding(.top, 4)

                    VStack(spacing: 10) {
                        ForEach(Array(vm.tracks.enumerated()), id: \.element.id) { index, track in
                            trackRoleCard(for: track, index: index)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .higScrollEdgeSoft()
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("smartblend.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("smartBlend.doneButton")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var masterToggleCard: some View {
        let active = vm.effectiveSmartBlend
        let counts = vm.smartBlendCounts

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            vm.handleTapSmartBlendToggle()
        } label: {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 10) {
                        masterToggleCopy(active: active, counts: counts)
                        masterTogglePill(active: active)
                    }
                } else {
                    HStack(spacing: 12) {
                        masterToggleCopy(active: active, counts: counts)
                        Spacer(minLength: 8)
                        masterTogglePill(active: active)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .higContentCard(
                cornerRadius: Theme.innerCardRadius + 2,
                fill: active ? Theme.accent.opacity(0.12) : Theme.surface,
                border: active ? Theme.accent.opacity(0.7) : Theme.border
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("smartBlend.masterToggle")
    }

    private func masterToggleCopy(active: Bool, counts: (vocals: Int, bgms: Int)) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("smartblend.sheet.enable_title")
                .font(.headline)
                .foregroundStyle(Theme.inkPrimary)

            let summary: String = {
                if active {
                    if counts.vocals > 0 && counts.bgms > 0 {
                        return String(format: NSLocalizedString("smartblend.sheet.status_ducking", comment: ""), counts.vocals, counts.bgms)
                    } else if counts.vocals > 0 {
                        return String(format: NSLocalizedString("smartblend.sheet.status_vocal_only", comment: ""), counts.vocals)
                    } else {
                        return NSLocalizedString("smartblend.sheet.status_need_vocal", comment: "")
                    }
                } else {
                    return String(format: NSLocalizedString("smartblend.sheet.status_detected", comment: ""), counts.vocals, counts.bgms)
                }
            }()

            Text(summary)
                .font(.caption)
                .foregroundStyle(active ? Theme.accent : Theme.inkSecondary)
                .multilineTextAlignment(.leading)
        }
    }

    private func masterTogglePill(active: Bool) -> some View {
        Text(active ? "smartblend.on" : "smartblend.off")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(active ? .white : Theme.inkSecondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(active ? Theme.accent : Theme.surfaceSubtle, in: Capsule())
    }

    private func trackRoleCard(for track: Track, index: Int) -> some View {
        let profile = vm.blendProfiles[track.id]
        let isVocal = vm.resolvedIsVocal(track)
        let reasonText: String = {
            if let profile { return profile.reason.localizedDescription }
            switch track.role {
            case .vocal: return SmartBlend.Reason.manualVocal.localizedDescription
            case .bgm: return SmartBlend.Reason.manualBgm.localizedDescription
            case .auto: return NSLocalizedString("smartblend.analyzing", comment: "")
            }
        }()

        let rolePrefix = isVocal
            ? NSLocalizedString("smartblend.current.vocal", comment: "")
            : NSLocalizedString("smartblend.current.bgm", comment: "")
        let volSuffix = track.volume != Track.defaultVolume ? " · \(track.volume)%" : ""

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: isVocal ? "mic.fill" : "music.note")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isVocal ? Theme.accent : Theme.bgmTint)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    Text("\(rolePrefix) · \(reasonText)\(volSuffix)")
                        .font(.caption)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 8) {
                        roleChip(track: track, index: index, role: .auto, activeColor: Theme.borderStrong, activeText: Theme.inkPrimary)
                        roleChip(track: track, index: index, role: .vocal, activeColor: Theme.accent, activeText: .white)
                        roleChip(track: track, index: index, role: .bgm, activeColor: Theme.bgmTint, activeText: .white)
                    }
                } else {
                    HStack(spacing: 8) {
                        roleChip(track: track, index: index, role: .auto, activeColor: Theme.borderStrong, activeText: Theme.inkPrimary)
                        roleChip(track: track, index: index, role: .vocal, activeColor: Theme.accent, activeText: .white)
                        roleChip(track: track, index: index, role: .bgm, activeColor: Theme.bgmTint, activeText: .white)
                    }
                }
            }
        }
        .padding(12)
        .higContentCard(cornerRadius: Theme.innerCardRadius)
    }

    private func roleChip(track: Track, index: Int, role: TrackRole, activeColor: Color, activeText: Color) -> some View {
        let selected = track.role == role
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            vm.setTrackRole(track, role: role)
        } label: {
            Text(role.localizedTitle)
                .font((dynamicTypeSize.isAccessibilitySize ? Font.subheadline : Font.caption).weight(selected ? .bold : .medium))
                .foregroundStyle(selected ? activeText : Theme.inkSecondary)
                .frame(maxWidth: .infinity, minHeight: dynamicTypeSize.isAccessibilitySize ? 48 : 38)
                .background {
                    Theme.cardShape(10)
                        .fill(selected ? activeColor : Theme.surfaceSubtle)
                }
                .overlay {
                    if !selected {
                        Theme.cardShape(10)
                            .strokeBorder(Theme.border, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("smartBlend.role.\(index).\(role.rawValue)")
    }
}
