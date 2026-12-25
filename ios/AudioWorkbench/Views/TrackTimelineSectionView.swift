import SwiftUI
import UIKit

/// Multi-track section with Select All, Time Ticks header, Empty State onboarding, and interactive Track Rows.
struct TrackTimelineSectionView: View {
    @Bindable var vm: ProjectViewModel
    var isIPadWorkbench: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader

            if vm.tracks.isEmpty {
                emptyStateCard
            } else {
                Text("tracks.gesture_hint")
                    .font(.caption)
                    .foregroundStyle(Theme.inkSecondary)

                VStack(spacing: 0) {
                    timeTicksHeader
                    ForEach(Array(vm.tracks.enumerated()), id: \.element.id) { index, track in
                        Divider()
                            .overlay(Theme.border)
                        TrackRowView(vm: vm, track: track, index: index, isIPadWorkbench: isIPadWorkbench)
                    }
                }
                .padding(.vertical, 4)
                .higContentCard(cornerRadius: Theme.innerCardRadius + 4)
            }
        }
    }

    private var sectionHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center) {
                titleBlock
                Spacer(minLength: 8)
                if !vm.tracks.isEmpty {
                    selectAllButton
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                titleBlock
                if !vm.tracks.isEmpty {
                    selectAllButton
                }
            }
        }
    }

    private var titleBlock: some View {
        HStack(spacing: 8) {
            Text(vm.tracks.isEmpty
                 ? NSLocalizedString("tracks.title.empty", comment: "")
                 : String(format: NSLocalizedString("tracks.title.count", comment: ""), vm.tracks.count))
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.inkPrimary)

            if !vm.entitlement.isPro && !vm.tracks.isEmpty {
                Text("\(vm.tracks.count)/\(ProEntitlementManager.freeTrackLimit)")
                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Theme.surfaceSubtle, in: Capsule())
            }
        }
    }

    private var selectAllButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            vm.toggleSelectAll()
        } label: {
            Label(
                vm.allTracksSelected ? "tracks.deselect_all" : "tracks.select_all",
                systemImage: vm.allTracksSelected ? "checkmark.circle.fill" : "checkmark.circle"
            )
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.inkPrimary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!vm.canEdit)
        .accessibilityIdentifier("tracks.selectAllButton")
    }

    private var timeTicksHeader: some View {
        HStack {
            Text(Track.timecode(0))
            Spacer()
            if !dynamicTypeSize.isAccessibilitySize {
                Text(Track.timecode(vm.timelineDuration / 2))
                Spacer()
            }
            Text(Track.timecode(vm.timelineDuration))
        }
        .font(.system(.caption2, design: .monospaced))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .foregroundStyle(Theme.inkTertiary)
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .environment(\.layoutDirection, .leftToRight)
    }

    private var emptyStateCard: some View {
        VStack(spacing: 14) {
            BrandMarkView(size: 56)

            VStack(spacing: 6) {
                Text("empty.title")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Theme.inkPrimary)
                    .accessibilityIdentifier("empty.title")

                Text("empty.subtitle")
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.vertical, 32)
        .higContentCard(cornerRadius: Theme.cardRadius)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tracks.emptyState")
    }
}

private struct TrackRowView: View {
    @Bindable var vm: ProjectViewModel
    let track: Track
    let index: Int
    var isIPadWorkbench: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var previewDraft: Track?
    @State private var previewTrimming = false

    private var isSeniorScale: Bool { dynamicTypeSize.isAccessibilitySize }
    private var trackColor: Color { Theme.trackColor(for: track.colorIndex) }
    private var isInspectedOnIPad: Bool {
        isIPadWorkbench && vm.inspectedTrack?.id == track.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isSeniorScale ? 8 : 6) {
            // Title, badges & overflow menu
            HStack(alignment: isSeniorScale ? .top : .center, spacing: 8) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    if isIPadWorkbench {
                        vm.selectForInspection(track)
                    }
                    vm.toggleInclude(track)
                } label: {
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: track.included ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(track.included ? trackColor : Theme.inkTertiary)

                        Text(track.name)
                            .font((isSeniorScale ? Font.headline : Font.subheadline).weight(.semibold))
                            .foregroundStyle(Theme.inkPrimary)
                            .lineLimit(isSeniorScale ? 2 : 1)
                            .multilineTextAlignment(.leading)
                            .truncationMode(.tail)
                            .accessibilityIdentifier("track.name.\(index)")
                    }
                    .frame(minHeight: isSeniorScale ? 48 : 36, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!vm.canEdit)
                .accessibilityIdentifier("track.select.\(track.id.uuidString)")

                Spacer(minLength: 4)

                if !isSeniorScale {
                    badgeCluster
                }

                Menu {
                    Button {
                        if isIPadWorkbench {
                            vm.selectForInspection(track)
                            vm.isInspectorPresented = true
                        } else {
                            vm.openPrecisionEdit(for: track)
                        }
                    } label: {
                        if vm.entitlement.isPro {
                            Label("track.menu.precision_edit", systemImage: "slider.horizontal.3")
                        } else {
                            Label("track.menu.precision_edit_pro", systemImage: "lock.fill")
                        }
                    }

                    Button {
                        vm.renamingTrack = track
                    } label: {
                        Label("track.menu.rename", systemImage: "pencil")
                    }

                    Divider()

                    Button(role: .destructive) {
                        vm.deletingTrack = track
                    } label: {
                        Label("track.menu.delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.inkSecondary)
                        .frame(width: isSeniorScale ? 48 : 44, height: isSeniorScale ? 48 : 44)
                        .background {
                            if isSeniorScale {
                                Circle().fill(Theme.surfaceSubtle)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .disabled(!vm.canEdit)
                .accessibilityLabel(String(format: NSLocalizedString("track.menu.a11y", comment: ""), track.name))
                .accessibilityIdentifier("track.menu.\(index)")
            }

            if isSeniorScale && (vm.effectiveSmartBlend || track.volume != Track.defaultVolume) {
                badgeCluster
            }

            // Live drag timecode readout or rest metadata
            Text(metaLine)
                .font(.system(isSeniorScale ? .caption : .caption2, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(previewDraft != nil ? trackColor : Theme.inkSecondary)
                .lineLimit(isSeniorScale ? 2 : 1)
                .truncationMode(.tail)
                .padding(.leading, 2)

            // Interactive waveform canvas
            WaveformCanvasView(
                track: track,
                mode: .timeline(
                    timelineFrames: vm.timelineDuration,
                    projectHead: vm.headFrames,
                    projectTail: vm.tailFrames,
                    playheadFrame: vm.playheadFrame,
                    showPlayhead: vm.playheadFrame > 0 || vm.isPlaying,
                    isEnabled: vm.canEdit,
                    onBeginInteraction: { vm.stopPlayback(reset: false) },
                    onPreview: { draft, trimming in
                        previewDraft = draft
                        previewTrimming = trimming
                    },
                    onCommit: { updated in
                        _ = vm.replaceTrack(updated, refreshBlend: false)
                    },
                    onTap: {
                        if isIPadWorkbench {
                            vm.selectForInspection(track)
                        }
                        vm.toggleInclude(track)
                    },
                    onLongPress: {
                        if isIPadWorkbench {
                            vm.selectForInspection(track)
                            vm.isInspectorPresented = true
                        } else {
                            vm.openPrecisionEdit(for: track)
                        }
                    }
                )
            )
            .frame(height: isSeniorScale ? (isIPadWorkbench ? 78 : 70) : (isIPadWorkbench ? 68 : 58))
            .accessibilityIdentifier("track.waveform.\(index)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            if track.included || isInspectedOnIPad {
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .fill(trackColor.opacity(track.included ? 0.08 : 0.04))
                    .overlay {
                        if isInspectedOnIPad {
                            RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                                .strokeBorder(trackColor.opacity(0.55), lineWidth: 1.25)
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var badgeCluster: some View {
        HStack(spacing: 4) {
            if vm.effectiveSmartBlend {
                let isVocal = vm.resolvedIsVocal(track)
                pillBadge(
                    text: isVocal ? NSLocalizedString("smartblend.role.vocal", comment: "") : NSLocalizedString("smartblend.role.bgm_short", comment: ""),
                    color: isVocal ? Theme.accent : Theme.bgmTint
                )
            }
            if track.volume != Track.defaultVolume {
                let isMuted = track.volume == 0
                let isBoosted = track.volume > Track.defaultVolume
                pillBadge(
                    text: isMuted ? NSLocalizedString("volume.muted", comment: "") : "\(track.volume)%",
                    color: isMuted ? Theme.destructive : (isBoosted ? Theme.accent : Theme.inkSecondary)
                )
            }
        }
    }

    private func pillBadge(text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.4), lineWidth: 0.75))
            .lineLimit(1)
    }

    private var metaLine: String {
        if let draft = previewDraft {
            if previewTrimming {
                return String(
                    format: NSLocalizedString("track.meta.trimming", comment: ""),
                    Track.timecode(draft.trimStart),
                    Track.timecode(draft.trimEnd),
                    Track.timecode(draft.clipFrames)
                )
            } else {
                let head = vm.headFrames
                return String(
                    format: NSLocalizedString("track.meta.shifting", comment: ""),
                    Track.timecode(head + draft.leading),
                    Track.timecode(head + draft.audioEnd)
                )
            }
        }
        let dur = Track.timecode(track.clipFrames)
        if track.leading > 0 || vm.headFrames > 0 {
            let head = vm.headFrames
            return "\(dur)  ·  \(Track.timecode(head + track.leading)) – \(Track.timecode(head + track.audioEnd))"
        }
        return "\(track.kind.localizedLabel)  ·  \(dur)"
    }
}
