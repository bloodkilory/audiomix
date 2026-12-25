import SwiftUI
import UIKit

/// Master Project Timeline Transport Card + Head/Tail Silence Steppers.
/// Adapts across compact portrait, compact-height landscape, and regular iPad split view.
struct TransportDeckView: View {
    @Bindable var vm: ProjectViewModel
    var isCompactHeight: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isDraggingRuler = false

    private var isSeniorScale: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        VStack(spacing: isCompactHeight ? 8 : 10) {
            transportCard
            silenceRow
        }
    }

    private var transportCard: some View {
        VStack(alignment: .leading, spacing: isCompactHeight ? 8 : 11) {
            // Header row: Timeline title + selection/playback badge
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    timelineTitle
                    Spacer(minLength: 8)
                    scopeBadge
                }
                VStack(alignment: .leading, spacing: 2) {
                    timelineTitle
                    scopeBadge
                }
            }

            // Timecode readout
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    clockText
                    Spacer(minLength: 6)
                    totalDurationText
                }
                VStack(alignment: .leading, spacing: 2) {
                    clockText
                    totalDurationText
                }
            }

            // Interactive overview waveform scrubber
            ProjectOverviewRulerView(
                tracks: vm.tracks,
                headFrames: vm.headFrames,
                timelineDuration: vm.timelineDuration,
                playheadFrame: vm.playheadFrame,
                isEnabled: vm.canEdit && !vm.tracks.isEmpty,
                onScrubBegan: { vm.beginScrubbing() },
                onScrubChanged: { vm.updateScrub(progress: $0) },
                onScrubEnded: { vm.endScrubbing() }
            )
            .frame(height: isCompactHeight ? 32 : 40)

            // Play Selected + Stop controls (stacks into full-width labeled buttons at Accessibility / Senior Large Text)
            Group {
                if isSeniorScale {
                    VStack(spacing: 10) {
                        playButton
                        stopButton
                    }
                } else {
                    HStack(spacing: 10) {
                        playButton
                        stopButton
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, isCompactHeight ? 11 : 14)
        .background {
            Theme.cardShape(Theme.cardRadius)
                .fill(
                    LinearGradient(
                        colors: [Theme.transportTop, Theme.transportBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .overlay {
            Theme.cardShape(Theme.cardRadius)
                .strokeBorder(Theme.borderStrong, lineWidth: 1)
        }
    }

    private var timelineTitle: some View {
        Text("transport.title", bundle: .main)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.inkSecondary)
    }

    private var scopeBadge: some View {
        let text: String
        let activeColor: Color
        if vm.isPlaying {
            if vm.playbackTarget == .timeline {
                text = String(format: NSLocalizedString("transport.playing_count", comment: ""), vm.playingTrackCount)
            } else {
                text = NSLocalizedString("transport.auditioning", comment: "")
            }
            activeColor = Theme.accent
        } else if !vm.tracks.isEmpty {
            text = String(format: NSLocalizedString("transport.selected_count", comment: ""), vm.selectedTracks.count)
            activeColor = vm.selectedTracks.isEmpty ? Theme.inkTertiary : Theme.accent
        } else {
            text = ""
            activeColor = Theme.inkTertiary
        }

        return Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(activeColor)
            .accessibilityIdentifier("transport.scopeBadge")
    }

    private var clockText: some View {
        Text(Track.timecode(vm.playheadFrame))
            .font(.system(isCompactHeight ? .title2 : .largeTitle, design: .monospaced).weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Theme.inkPrimary)
            .minimumScaleFactor(0.55)
            .lineLimit(1)
            .accessibilityIdentifier("transport.clock")
    }

    private var totalDurationText: some View {
        Text("/ \(Track.timecode(vm.timelineDuration))")
            .font(.system(.caption, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(Theme.inkSecondary)
            .minimumScaleFactor(0.7)
            .lineLimit(1)
            .accessibilityIdentifier("transport.totalDuration")
    }

    private var playButton: some View {
        let isTimelinePlaying = vm.isPlaying && vm.playbackTarget == .timeline
        let enabled = vm.canEdit && !vm.selectedTracks.isEmpty
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            vm.togglePlaySelected()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isTimelinePlaying ? "pause.fill" : "play.fill")
                    .font(.body.weight(.semibold))
                Text(isTimelinePlaying ? "transport.pause" : "transport.play_selected")
                    .font(.body.weight(.semibold))
                    .lineLimit(isSeniorScale ? 2 : 1)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(Theme.inkPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, isSeniorScale ? 10 : 6)
            .frame(maxWidth: .infinity)
            .frame(minHeight: isSeniorScale ? 56 : 48)
            .background {
                Theme.cardShape(Theme.innerCardRadius)
                    .fill(isTimelinePlaying ? Theme.accent.opacity(0.18) : Theme.surfaceSubtle)
            }
            .overlay {
                if isTimelinePlaying {
                    PlayingPrismRim(cornerRadius: Theme.innerCardRadius)
                } else {
                    Theme.cardShape(Theme.innerCardRadius)
                        .strokeBorder(Theme.borderStrong, lineWidth: isSeniorScale ? 1.5 : 1)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityIdentifier("transport.playButton")
    }

    private var stopButton: some View {
        let enabled = vm.isPlaying || vm.playheadFrame > 0
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            vm.stopPlayback(reset: true)
        } label: {
            Group {
                if isSeniorScale {
                    Label("transport.stop", systemImage: "stop.fill")
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 52)
                } else {
                    Image(systemName: "stop.fill")
                        .font(.body.weight(.semibold))
                        .frame(width: 52, height: 48)
                }
            }
            .foregroundStyle(Theme.inkPrimary)
            .background {
                Theme.cardShape(Theme.innerCardRadius)
                    .fill(Theme.surfaceSubtle)
            }
            .overlay {
                Theme.cardShape(Theme.innerCardRadius)
                    .strokeBorder(Theme.borderStrong, lineWidth: isSeniorScale ? 1.5 : 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
        .accessibilityLabel(Text("transport.stop_a11y"))
        .accessibilityIdentifier("transport.stopButton")
    }

    private var silenceRow: some View {
        let enabled = vm.canEdit && !vm.tracks.isEmpty
        return Group {
            if isSeniorScale {
                VStack(spacing: 10) {
                    SilenceStepperCard(
                        titleKey: "silence.head",
                        icon: "arrow.right.to.line",
                        seconds: vm.headSeconds,
                        isEnabled: enabled,
                        accessibilityPrefix: "silence.head",
                        onAdjust: { vm.adjustSilence(head: true, delta: $0) }
                    )
                    SilenceStepperCard(
                        titleKey: "silence.tail",
                        icon: "arrow.left.to.line",
                        seconds: vm.tailSeconds,
                        isEnabled: enabled,
                        accessibilityPrefix: "silence.tail",
                        onAdjust: { vm.adjustSilence(head: false, delta: $0) }
                    )
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        SilenceStepperCard(
                            titleKey: "silence.head",
                            icon: "arrow.right.to.line",
                            seconds: vm.headSeconds,
                            isEnabled: enabled,
                            accessibilityPrefix: "silence.head",
                            onAdjust: { vm.adjustSilence(head: true, delta: $0) }
                        )
                        SilenceStepperCard(
                            titleKey: "silence.tail",
                            icon: "arrow.left.to.line",
                            seconds: vm.tailSeconds,
                            isEnabled: enabled,
                            accessibilityPrefix: "silence.tail",
                            onAdjust: { vm.adjustSilence(head: false, delta: $0) }
                        )
                    }
                    VStack(spacing: 8) {
                        SilenceStepperCard(
                            titleKey: "silence.head",
                            icon: "arrow.right.to.line",
                            seconds: vm.headSeconds,
                            isEnabled: enabled,
                            accessibilityPrefix: "silence.head",
                            onAdjust: { vm.adjustSilence(head: true, delta: $0) }
                        )
                        SilenceStepperCard(
                            titleKey: "silence.tail",
                            icon: "arrow.left.to.line",
                            seconds: vm.tailSeconds,
                            isEnabled: enabled,
                            accessibilityPrefix: "silence.tail",
                            onAdjust: { vm.adjustSilence(head: false, delta: $0) }
                        )
                    }
                }
            }
        }
    }
}

private struct SilenceStepperCard: View {
    let titleKey: LocalizedStringKey
    let icon: String
    let seconds: Int
    let isEnabled: Bool
    let accessibilityPrefix: String
    let onAdjust: (Int) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var isSeniorScale: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        VStack(spacing: isSeniorScale ? 8 : 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text(titleKey)
                    .font((isSeniorScale ? Font.subheadline : Font.caption).weight(.semibold))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(isSeniorScale ? 2 : 1)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: isSeniorScale ? 8 : 4) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onAdjust(-1)
                } label: {
                    Image(systemName: "minus")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.inkPrimary)
                        .frame(minWidth: isSeniorScale ? 52 : 44, minHeight: isSeniorScale ? 52 : 44)
                        .background {
                            if isSeniorScale {
                                Theme.cardShape(12)
                                    .fill(Theme.surfaceSubtle)
                                    .overlay(Theme.cardShape(12).strokeBorder(Theme.borderStrong, lineWidth: 1))
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled || seconds <= 0)
                .opacity(isEnabled && seconds > 0 ? 1 : 0.35)
                .accessibilityIdentifier("\(accessibilityPrefix).minus")

                Text("\(seconds) s")
                    .font(.system(isSeniorScale ? .headline : .subheadline, design: .monospaced).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkPrimary)
                    .frame(maxWidth: .infinity)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityIdentifier("\(accessibilityPrefix).value")

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onAdjust(1)
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.inkPrimary)
                        .frame(minWidth: isSeniorScale ? 52 : 44, minHeight: isSeniorScale ? 52 : 44)
                        .background {
                            if isSeniorScale {
                                Theme.cardShape(12)
                                    .fill(Theme.surfaceSubtle)
                                    .overlay(Theme.cardShape(12).strokeBorder(Theme.borderStrong, lineWidth: 1))
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
                .opacity(isEnabled ? 1 : 0.35)
                .accessibilityIdentifier("\(accessibilityPrefix).plus")
            }
        }
        .padding(.horizontal, isSeniorScale ? 12 : 8)
        .padding(.vertical, isSeniorScale ? 10 : 8)
        .higContentCard(cornerRadius: Theme.innerCardRadius)
    }
}

/// Smooth luminous rotating rim shown on Play button during active playback (60fps TimelineView).
private struct PlayingPrismRim: View {
    let cornerRadius: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let angle = Angle.degrees(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4.0) * 90.0)
            Theme.cardShape(cornerRadius)
                .strokeBorder(
                    AngularGradient(
                        gradient: Gradient(colors: [
                            Theme.accent,
                            Theme.bgmTint,
                            .white.opacity(0.9),
                            Theme.accent
                        ]),
                        center: .center,
                        angle: angle
                    ),
                    lineWidth: 1.8
                )
        }
    }
}

/// Interactive summed-waveform timeline scrubber ruler.
struct ProjectOverviewRulerView: View {
    let tracks: [Track]
    let headFrames: Int64
    let timelineDuration: Int64
    let playheadFrame: Int64
    let isEnabled: Bool
    let onScrubBegan: () -> Void
    let onScrubChanged: (Double) -> Void
    let onScrubEnded: () -> Void

    @State private var scrubbing = false

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = geo.size.height
            let progress: Double = timelineDuration > 0
                ? max(0, min(1, Double(playheadFrame) / Double(timelineDuration)))
                : 0
            let thumbX = 8 + CGFloat(progress) * max(1, w - 16)

            Canvas { context, size in
                let left: CGFloat = 8
                let right = size.width - 8
                let span = max(1, right - left)

                // Overview summed waveform bars
                let barPitch: CGFloat = 3.5
                let barCount = max(1, Int(span / barPitch))
                let midY = size.height * 0.44
                let maxHalf = max(3, size.height * 0.30)

                var playedPath = Path()
                var unplayedPath = Path()

                for i in 0..<barCount {
                    let ratio = Double(i) / Double(max(1, barCount - 1))
                    let x = left + CGFloat(i) * barPitch
                    let amp = sampleOverviewPeak(atRatio: ratio)
                    let halfH = max(1.5, CGFloat(amp) * maxHalf)
                    let rect = CGRect(x: x, y: midY - halfH, width: 2.0, height: halfH * 2)
                    if x <= thumbX {
                        playedPath.addRoundedRect(in: rect, cornerSize: CGSize(width: 1, height: 1))
                    } else {
                        unplayedPath.addRoundedRect(in: rect, cornerSize: CGSize(width: 1, height: 1))
                    }
                }
                context.fill(unplayedPath, with: .color(Theme.inkTertiary.opacity(0.45)))
                context.fill(playedPath, with: .color(Theme.accent))

                // Bottom ruler ticks
                let tickCount = 24
                for t in 0...tickCount {
                    let tx = left + CGFloat(t) / CGFloat(tickCount) * span
                    let major = t % 4 == 0
                    var tick = Path()
                    tick.move(to: CGPoint(x: tx, y: size.height - (major ? 7 : 4)))
                    tick.addLine(to: CGPoint(x: tx, y: size.height - 1))
                    context.stroke(tick, with: .color(Theme.inkTertiary.opacity(major ? 0.55 : 0.28)), lineWidth: 1)
                }

                // Scrubber thumb capsule
                let thumbRect = CGRect(x: thumbX - 2.5, y: 2, width: 5, height: size.height - 6)
                context.fill(Capsule().path(in: thumbRect), with: .color(Theme.inkPrimary))
                context.stroke(Capsule().path(in: thumbRect), with: .color(Theme.accent), lineWidth: 1.5)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard isEnabled, timelineDuration > 0 else { return }
                        let dx = abs(value.translation.width)
                        let dy = abs(value.translation.height)
                        if !scrubbing {
                            // Yield immediately to vertical ScrollView drags; only lock horizontal scrubs.
                            if dy > 8 && dy > dx * 1.15 { return }
                            guard dx >= 8 && dx >= dy else { return }
                            scrubbing = true
                            onScrubBegan()
                        }
                        let ratio = Double((value.location.x - 8) / max(1, w - 16))
                        onScrubChanged(max(0, min(1, ratio)))
                    }
                    .onEnded { value in
                        guard isEnabled, timelineDuration > 0 else {
                            scrubbing = false
                            return
                        }
                        if scrubbing {
                            scrubbing = false
                            onScrubEnded()
                        } else if abs(value.translation.width) < 8 && abs(value.translation.height) < 8 {
                            // Clean tap-to-seek without hijacking vertical scrolling
                            let ratio = Double((value.location.x - 8) / max(1, w - 16))
                            onScrubBegan()
                            onScrubChanged(max(0, min(1, ratio)))
                            onScrubEnded()
                        }
                    }
            )
            .frame(height: h)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("transport.scrubber_a11y"))
        .accessibilityValue(Text(Track.timecode(playheadFrame)))
        .accessibilityIdentifier("transport.ruler")
    }

    private func sampleOverviewPeak(atRatio ratio: Double) -> Double {
        guard timelineDuration > 0, !tracks.isEmpty else { return 0.08 }
        let frame = Int64(Double(timelineDuration) * ratio)
        let local = frame - headFrames
        var maxPeak = 0.0
        for track in tracks where track.included {
            guard local >= track.leading && local < track.audioEnd, !track.peaks.isEmpty else { continue }
            let sourceFrame = track.trimStart + (local - track.leading)
            let idx = min(track.peaks.count - 1, max(0, Int(sourceFrame / Int64(max(1, track.peakFrames)))))
            let amp = Double(track.peaks[idx]) / 32767.0
            if amp > maxPeak { maxPeak = amp }
        }
        return pow(max(0.06, min(1.0, maxPeak)), 0.75)
    }
}
