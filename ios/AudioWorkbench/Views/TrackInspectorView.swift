import SwiftUI
import UIKit

/// Native iPadOS right-side Track Inspector panel (`.inspector(isPresented:)`).
/// Follows Apple HIG "Designing for iPadOS" guidance: minimize modal transitions by exposing
/// per-track volume, precision trim, audition, rename, and delete directly beside the timeline.
struct TrackInspectorView: View {
    @Bindable var vm: ProjectViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isSeniorScale: Bool { dynamicTypeSize.isAccessibilitySize }

    @State private var trimStart: Int64 = 0
    @State private var trimEnd: Int64 = 1
    @State private var leading: Int64 = 0
    @State private var trailing: Int64 = 0
    @State private var volume: Int = Track.defaultVolume
    @State private var lastNonZeroVolume: Int = Track.defaultVolume

    @State private var startText: String = "0.000"
    @State private var endText: String = "0.000"
    @State private var leadingText: String = "0.000"
    @State private var trailingText: String = "0.000"
    @State private var validationError: String?
    @State private var isSyncing = false

    private var track: Track? { vm.inspectedTrack }

    var body: some View {
        Group {
            if let track {
                inspectorContent(for: track)
                    .onAppear { syncFromTrack(track) }
                    .onChange(of: track) { _, updated in
                        syncFromTrack(updated)
                    }
            } else {
                emptyInspector
            }
        }
        .background(Theme.canvas.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ipad.inspector")
    }

    private var emptyInspector: some View {
        VStack(spacing: 12) {
            Image(systemName: "slider.horizontal.3")
                .font(.largeTitle)
                .foregroundStyle(Theme.inkTertiary)
            Text("inspector.empty")
                .font(.subheadline)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func inspectorContent(for track: Track) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Subtle inspector section eyebrow (keeps main top NavigationBar clean)
                Text("inspector.title")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.inkTertiary)
                    .textCase(.uppercase)

                // Header: Track identity + quick Rename / Delete
                HStack(spacing: 10) {
                    Circle()
                        .fill(Theme.trackColor(for: track.colorIndex))
                        .frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.name)
                            .font(.headline)
                            .foregroundStyle(Theme.inkPrimary)
                            .lineLimit(2)
                        Text("\(track.kind.localizedLabel) · \(Track.timecode(track.clipFrames))")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    Spacer(minLength: 4)
                }

                Group {
                    if isSeniorScale {
                        VStack(spacing: 8) {
                            renameButton(track: track)
                            deleteButton(track: track)
                        }
                    } else {
                        HStack(spacing: 8) {
                            renameButton(track: track)
                            deleteButton(track: track)
                        }
                    }
                }

                Divider().overlay(Theme.border)

                if vm.entitlement.isPro {
                    proInspectorControls(for: track)
                } else {
                    lockedProInspectorCard
                }
            }
            .padding(16)
        }
        .higScrollEdgeSoft()
    }

    private func proInspectorControls(for track: Track) -> some View {
        let isMuted = volume == 0
        let isModified = volume != Track.defaultVolume
        let isAuditioning: Bool = {
            if vm.isPlaying, case .audition(let id) = vm.playbackTarget { return id == track.id }
            return false
        }()

        return VStack(alignment: .leading, spacing: 14) {
            // Precision source waveform
            VStack(alignment: .leading, spacing: 6) {
                Text("precision.title")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkSecondary)

                WaveformCanvasView(
                    track: track,
                    mode: .precisionEdit(
                        trimStart: trimStart,
                        trimEnd: trimEnd,
                        onRangeChanged: { s, e in
                            vm.stopAuditionIfActive()
                            trimStart = s
                            trimEnd = e
                            isSyncing = true
                            startText = Track.seconds(s)
                            endText = Track.seconds(e)
                            isSyncing = false
                            validateAndApplyLive(for: track, commitImmediately: true)
                        }
                    )
                )
                .frame(height: 82)
            }

            // Live Volume card (commits immediately on slider adjust)
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if isSeniorScale {
                        VStack(alignment: .leading, spacing: 6) {
                            inspectorMuteButton(isMuted: isMuted, isModified: isModified, for: track)
                            HStack(spacing: 8) {
                                inspectorVolumeReadout(isMuted: isMuted, isModified: isModified)
                                Spacer()
                                if isModified {
                                    inspectorResetButton(for: track)
                                }
                            }
                        }
                    } else {
                        HStack(spacing: 6) {
                            inspectorMuteButton(isMuted: isMuted, isModified: isModified, for: track)
                            Spacer()
                            inspectorVolumeReadout(isMuted: isMuted, isModified: isModified)
                            if isModified {
                                inspectorResetButton(for: track)
                            }
                        }
                    }
                }

                Slider(
                    value: Binding(
                        get: { Double(volume) },
                        set: { val in
                            let raw = Int(val.rounded())
                            let snapped = abs(raw - Track.defaultVolume) <= 2 ? Track.defaultVolume : raw
                            if snapped == Track.defaultVolume && volume != Track.defaultVolume {
                                UISelectionFeedbackGenerator().selectionChanged()
                            }
                            updateVolumeLive(snapped, for: track)
                        }
                    ),
                    in: Double(Track.minVolume)...Double(Track.maxVolume),
                    step: 1
                )
                .tint(Theme.accent)
                .accessibilityIdentifier("inspector.volumeSlider")

                HStack {
                    Text("0%")
                    Spacer()
                    Text("100%")
                    Spacer()
                    Text("200%")
                }
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(Theme.inkTertiary)
            }
            .padding(12)
            .higContentCard(cornerRadius: Theme.innerCardRadius)

            // Numeric millisecond inputs (stack vertically at Senior / Accessibility Large Text)
            VStack(spacing: 8) {
                if isSeniorScale {
                    compactField(titleKey: "precision.trim_start", text: $startText, id: "inspector.startField")
                    compactField(titleKey: "precision.trim_end", text: $endText, id: "inspector.endField")
                    compactField(titleKey: "precision.leading_silence", text: $leadingText, id: "inspector.leadingField")
                    compactField(titleKey: "precision.trailing_silence", text: $trailingText, id: "inspector.trailingField")
                } else {
                    HStack(spacing: 8) {
                        compactField(titleKey: "precision.trim_start", text: $startText, id: "inspector.startField")
                        compactField(titleKey: "precision.trim_end", text: $endText, id: "inspector.endField")
                    }
                    HStack(spacing: 8) {
                        compactField(titleKey: "precision.leading_silence", text: $leadingText, id: "inspector.leadingField")
                        compactField(titleKey: "precision.trailing_silence", text: $trailingText, id: "inspector.trailingField")
                    }
                }
            }
            .onChange(of: startText) { _, _ in if !isSyncing { validateAndApplyLive(for: track, commitImmediately: false) } }
            .onChange(of: endText) { _, _ in if !isSyncing { validateAndApplyLive(for: track, commitImmediately: false) } }
            .onChange(of: leadingText) { _, _ in if !isSyncing { validateAndApplyLive(for: track, commitImmediately: false) } }
            .onChange(of: trailingText) { _, _ in if !isSyncing { validateAndApplyLive(for: track, commitImmediately: false) } }

            if let err = validationError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.destructive)
            } else {
                let kept = Track.seconds(trimEnd - trimStart)
                let total = Track.seconds(leading + (trimEnd - trimStart) + trailing)
                Text(String(format: NSLocalizedString("precision.summary", comment: ""), kept, total))
                    .font(.caption)
                    .foregroundStyle(Theme.inkSecondary)
            }

            Group {
                if isSeniorScale {
                    VStack(spacing: 8) {
                        applyInspectorButton(for: track)
                        auditionInspectorButton(for: track, isAuditioning: isAuditioning)
                    }
                } else {
                    HStack(spacing: 8) {
                        auditionInspectorButton(for: track, isAuditioning: isAuditioning)
                        applyInspectorButton(for: track)
                    }
                }
            }
        }
    }

    private func inspectorMuteButton(isMuted: Bool, isModified: Bool, for track: Track) -> some View {
        Button {
            vm.stopAuditionIfActive()
            let next = isMuted ? lastNonZeroVolume : 0
            updateVolumeLive(next, for: track)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(isMuted ? Theme.destructive : (isModified ? Theme.accent : Theme.inkSecondary))
                Text("precision.volume")
                    .font((isSeniorScale ? Font.subheadline : Font.caption).weight(.semibold))
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("inspector.muteButton")
    }

    private func inspectorVolumeReadout(isMuted: Bool, isModified: Bool) -> some View {
        Text(Track.volumeLabel(volume))
            .font(.system(isSeniorScale ? .subheadline : .caption, design: .monospaced).weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(isMuted ? Theme.destructive : (isModified ? Theme.accent : Theme.inkPrimary))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    private func inspectorResetButton(for track: Track) -> some View {
        Button("action.reset") {
            updateVolumeLive(Track.defaultVolume, for: track)
        }
        .font((isSeniorScale ? Font.caption : Font.caption2).weight(.bold))
        .foregroundStyle(Theme.accent)
        .buttonStyle(.plain)
        .accessibilityIdentifier("inspector.volumeReset")
    }

    private func renameButton(track: Track) -> some View {
        Button {
            vm.renamingTrack = track
        } label: {
            Label("track.menu.rename", systemImage: "pencil")
                .font((isSeniorScale ? Font.subheadline : Font.caption).weight(.semibold))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: isSeniorScale ? 48 : 36)
                .background(Theme.surfaceSubtle, in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.inkPrimary)
    }

    private func deleteButton(track: Track) -> some View {
        Button(role: .destructive) {
            vm.deletingTrack = track
        } label: {
            Label("action.delete", systemImage: "trash")
                .font((isSeniorScale ? Font.subheadline : Font.caption).weight(.semibold))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: isSeniorScale ? 48 : 36)
                .background(Theme.destructive.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.destructive)
    }

    private func auditionInspectorButton(for track: Track, isAuditioning: Bool) -> some View {
        Button {
            if validateAndApplyLive(for: track, commitImmediately: false) {
                let draft = track.edited(trimStart: trimStart, trimEnd: trimEnd, leading: leading, trailing: trailing, volume: volume)
                vm.toggleAudition(track: draft)
            }
        } label: {
            Label(isAuditioning ? "precision.stop_audition" : "precision.audition",
                  systemImage: isAuditioning ? "stop.fill" : "play.fill")
                .font((isSeniorScale ? Font.subheadline : Font.caption).weight(.semibold))
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: isSeniorScale ? 50 : 42)
                .background(Theme.surfaceSubtle, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.borderStrong, lineWidth: isSeniorScale ? 1.5 : 1))
        }
        .buttonStyle(.plain)
        .disabled(validationError != nil)
    }

    private func applyInspectorButton(for track: Track) -> some View {
        Button {
            _ = validateAndApplyLive(for: track, commitImmediately: true)
        } label: {
            Label("precision.apply", systemImage: "checkmark")
                .font((isSeniorScale ? Font.subheadline : Font.caption).weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: isSeniorScale ? 50 : 42)
                .background(Theme.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(validationError != nil)
        .accessibilityIdentifier("inspector.applyButton")
    }

    private var lockedProInspectorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(Theme.accent)
                Text("pro.benefit.precision.title")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.inkPrimary)
            }
            Text("pro.reason.precision_edit")
                .font(.caption)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                vm.openPaywall(reason: .precisionEdit)
            } label: {
                Text(String(format: NSLocalizedString("pro.cta.unlock", comment: ""), vm.entitlement.displayPrice))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("inspector.unlockProButton")
        }
        .padding(14)
        .higContentCard(cornerRadius: Theme.innerCardRadius)
    }

    private func compactField(titleKey: LocalizedStringKey, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titleKey)
                .font((isSeniorScale ? Font.caption : Font.caption2).weight(.medium))
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(isSeniorScale ? 2 : 1)
            TextField("0.000", text: text)
                .keyboardType(.decimalPad)
                .font(.system(isSeniorScale ? .body : .footnote, design: .monospaced))
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 10)
                .frame(minHeight: isSeniorScale ? 48 : 38)
                .background(Theme.waveformWell, in: Theme.cardShape(10))
                .overlay(Theme.cardShape(10).strokeBorder(Theme.borderStrong, lineWidth: isSeniorScale ? 1.5 : 1))
                .accessibilityIdentifier(id)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func syncFromTrack(_ t: Track) {
        isSyncing = true
        trimStart = t.trimStart
        trimEnd = t.trimEnd
        leading = t.leading
        trailing = t.trailing
        volume = t.volume
        if t.volume > 0 { lastNonZeroVolume = t.volume }
        startText = Track.seconds(t.trimStart)
        endText = Track.seconds(t.trimEnd)
        leadingText = Track.seconds(t.leading)
        trailingText = Track.seconds(t.trailing)
        validationError = nil
        isSyncing = false
    }

    private func updateVolumeLive(_ next: Int, for track: Track) {
        let clamped = max(Track.minVolume, min(Track.maxVolume, next))
        volume = clamped
        if clamped > 0 { lastNonZeroVolume = clamped }
        let updated = track.edited(volume: clamped)
        _ = vm.replaceTrack(updated, refreshBlend: false)
    }

    @discardableResult
    private func validateAndApplyLive(for track: Track, commitImmediately: Bool) -> Bool {
        do {
            let s = try parseField(startText, previous: trimStart)
            var e = try parseField(endText, previous: trimEnd)
            let l = try parseField(leadingText, previous: leading)
            let r = try parseField(trailingText, previous: trailing)
            if endText.trimmingCharacters(in: .whitespacesAndNewlines) == Track.seconds(track.sourceFrames) {
                e = track.sourceFrames
            }
            if s >= e || e > track.sourceFrames {
                validationError = String(format: NSLocalizedString("precision.error.range", comment: ""), Track.seconds(track.sourceFrames))
                return false
            }
            trimStart = s
            trimEnd = e
            leading = l
            trailing = r
            validationError = nil
            if commitImmediately {
                let updated = track.edited(trimStart: s, trimEnd: e, leading: l, trailing: r, volume: volume)
                _ = vm.replaceTrack(updated, refreshBlend: true)
            }
            return true
        } catch {
            validationError = NSLocalizedString("precision.error.format", comment: "")
            return false
        }
    }

    private func parseField(_ text: String, previous: Int64) throws -> Int64 {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == Track.seconds(previous) { return previous }
        return try Track.parseFrames(trimmed)
    }
}
