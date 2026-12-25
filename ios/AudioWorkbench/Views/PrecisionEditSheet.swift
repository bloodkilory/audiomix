import SwiftUI
import UIKit

/// Pro Precision Editor & Per-Track Volume Sheet.
/// Supports full-source waveform trimming, 0%–200% (+6 dB) volume with 100% magnetic snap,
/// millisecond-exact start/end/silence input validation, and single-track audition playback.
struct PrecisionEditSheet: View {
    @Bindable var vm: ProjectViewModel
    let track: Track
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isSeniorScale: Bool { dynamicTypeSize.isAccessibilitySize }

    @State private var trimStart: Int64
    @State private var trimEnd: Int64
    @State private var leading: Int64
    @State private var trailing: Int64
    @State private var volume: Int
    @State private var lastNonZeroVolume: Int

    @State private var startText: String
    @State private var endText: String
    @State private var leadingText: String
    @State private var trailingText: String
    @State private var validationError: String?
    @State private var isSyncingText = false
    @State private var showDeleteConfirm = false

    init(vm: ProjectViewModel, track: Track) {
        self.vm = vm
        self.track = track
        _trimStart = State(initialValue: track.trimStart)
        _trimEnd = State(initialValue: track.trimEnd)
        _leading = State(initialValue: track.leading)
        _trailing = State(initialValue: track.trailing)
        _volume = State(initialValue: track.volume)
        _lastNonZeroVolume = State(initialValue: track.volume > 0 ? track.volume : Track.defaultVolume)
        _startText = State(initialValue: Track.seconds(track.trimStart))
        _endText = State(initialValue: Track.seconds(track.trimEnd))
        _leadingText = State(initialValue: Track.seconds(track.leading))
        _trailingText = State(initialValue: Track.seconds(track.trailing))
    }

    private var isAuditioningThisTrack: Bool {
        if vm.isPlaying, case .audition(let id) = vm.playbackTarget {
            return id == track.id
        }
        return false
    }

    private var draftTrack: Track {
        track.edited(
            trimStart: trimStart,
            trimEnd: trimEnd,
            leading: leading,
            trailing: trailing,
            volume: volume
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(track.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(2)

                    // Full-source precision waveform editor
                    VStack(alignment: .leading, spacing: 6) {
                        WaveformCanvasView(
                            track: track,
                            mode: .precisionEdit(
                                trimStart: trimStart,
                                trimEnd: trimEnd,
                                onRangeChanged: { nextStart, nextEnd in
                                    vm.stopAuditionIfActive()
                                    trimStart = nextStart
                                    trimEnd = nextEnd
                                    isSyncingText = true
                                    startText = Track.seconds(nextStart)
                                    endText = Track.seconds(nextEnd)
                                    isSyncingText = false
                                    validateInputs()
                                }
                            )
                        )
                        .frame(height: 96)
                        .accessibilityIdentifier("precision.waveform")

                        Text("precision.drag_hint")
                            .font(.caption)
                            .foregroundStyle(Theme.inkSecondary)
                    }

                    volumeCard
                    timeFieldsGrid
                    summaryOrErrorBlock
                    if isSeniorScale {
                        bottomActionBar
                            .padding(.top, 6)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .higScrollEdgeSoft()
            .background(Theme.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                if !isSeniorScale {
                    bottomActionBar
                }
            }
            .navigationTitle("precision.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        vm.stopAuditionIfActive()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text("action.close"))
                    .accessibilityIdentifier("precision.closeButton")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        vm.stopAuditionIfActive()
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .tint(Theme.destructive)
                    .accessibilityLabel(Text("track.menu.delete"))
                    .accessibilityIdentifier("precision.deleteButton")
                }
            }
            .alert(
                "delete.confirm.title",
                isPresented: $showDeleteConfirm
            ) {
                Button("action.delete", role: .destructive) {
                    if vm.removeTrack(track) {
                        dismiss()
                    }
                }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text(track.name)
            }
            .onDisappear {
                vm.stopAuditionIfActive()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Volume Card

    private var volumeCard: some View {
        let isMuted = volume == 0
        let isModified = volume != Track.defaultVolume

        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    muteToggleButton(isMuted: isMuted, isModified: isModified)
                    Spacer(minLength: 6)
                    volumeReadoutText(isMuted: isMuted, isModified: isModified)
                    if isModified {
                        resetVolumeButton
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    muteToggleButton(isMuted: isMuted, isModified: isModified)
                    HStack(spacing: 8) {
                        volumeReadoutText(isMuted: isMuted, isModified: isModified)
                        Spacer()
                        if isModified {
                            resetVolumeButton
                        }
                    }
                }
            }

            Slider(
                value: Binding(
                    get: { Double(volume) },
                    set: { newVal in
                        vm.stopAuditionIfActive()
                        let raw = Int(newVal.rounded())
                        let snapped = abs(raw - Track.defaultVolume) <= 2 ? Track.defaultVolume : raw
                        if snapped == Track.defaultVolume && volume != Track.defaultVolume {
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                        setVolume(snapped)
                    }
                ),
                in: Double(Track.minVolume)...Double(Track.maxVolume),
                step: 1
            )
            .tint(Theme.accent)
            .accessibilityLabel(Text("precision.volume"))
            .accessibilityValue(Text(Track.volumeLabel(volume)))
            .accessibilityIdentifier("precision.volumeSlider")

            HStack {
                Text("0%")
                Spacer()
                Text("100%")
                Spacer()
                Text("200% (+6 dB)")
            }
            .font(.system(.caption2, design: .monospaced))
            .foregroundStyle(Theme.inkTertiary)
        }
        .padding(14)
        .higContentCard(cornerRadius: Theme.innerCardRadius)
    }

    private func muteToggleButton(isMuted: Bool, isModified: Bool) -> some View {
        Button {
            vm.stopAuditionIfActive()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            setVolume(isMuted ? lastNonZeroVolume : 0)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(isMuted ? Theme.destructive : (isModified ? Theme.accent : Theme.inkSecondary))
                Text("precision.volume")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.inkPrimary)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("precision.muteButton")
    }

    private func volumeReadoutText(isMuted: Bool, isModified: Bool) -> some View {
        Text(Track.volumeLabel(volume))
            .font(.system(.subheadline, design: .monospaced).weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(isMuted ? Theme.destructive : (isModified ? Theme.accent : Theme.inkPrimary))
            .accessibilityIdentifier("precision.volumeReadout")
    }

    private var resetVolumeButton: some View {
        Button {
            vm.stopAuditionIfActive()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            setVolume(Track.defaultVolume)
        } label: {
            Text("action.reset")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.accent.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("precision.volumeReset")
    }

    private func setVolume(_ next: Int) {
        let clamped = max(Track.minVolume, min(Track.maxVolume, next))
        volume = clamped
        if clamped > 0 { lastNonZeroVolume = clamped }
    }

    // MARK: - Numeric Time Inputs

    private var timeFieldsGrid: some View {
        VStack(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    timeInputField(titleKey: "precision.trim_start", text: $startText, id: "precision.startField")
                    timeInputField(titleKey: "precision.trim_end", text: $endText, id: "precision.endField")
                }
                VStack(spacing: 10) {
                    timeInputField(titleKey: "precision.trim_start", text: $startText, id: "precision.startField")
                    timeInputField(titleKey: "precision.trim_end", text: $endText, id: "precision.endField")
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    timeInputField(titleKey: "precision.leading_silence", text: $leadingText, id: "precision.leadingField")
                    timeInputField(titleKey: "precision.trailing_silence", text: $trailingText, id: "precision.trailingField")
                }
                VStack(spacing: 10) {
                    timeInputField(titleKey: "precision.leading_silence", text: $leadingText, id: "precision.leadingField")
                    timeInputField(titleKey: "precision.trailing_silence", text: $trailingText, id: "precision.trailingField")
                }
            }
        }
        .onChange(of: startText) { _, _ in handleTextEdited() }
        .onChange(of: endText) { _, _ in handleTextEdited() }
        .onChange(of: leadingText) { _, _ in handleTextEdited() }
        .onChange(of: trailingText) { _, _ in handleTextEdited() }
    }

    private func timeInputField(titleKey: LocalizedStringKey, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(titleKey)
                .font((isSeniorScale ? Font.subheadline : Font.caption).weight(.medium))
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(isSeniorScale ? 2 : 1)
            TextField("0.000", text: text)
                .keyboardType(.decimalPad)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 12)
                .frame(minHeight: isSeniorScale ? 54 : 46)
                .background(Theme.waveformWell, in: Theme.cardShape(Theme.controlRadius))
                .overlay(Theme.cardShape(Theme.controlRadius).strokeBorder(Theme.borderStrong, lineWidth: isSeniorScale ? 1.5 : 1))
                .accessibilityIdentifier(id)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summaryOrErrorBlock: some View {
        Group {
            if let error = validationError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.destructive)
                    .accessibilityIdentifier("precision.errorText")
            } else {
                let kept = Track.seconds(trimEnd - trimStart)
                let total = Track.seconds(leading + (trimEnd - trimStart) + trailing)
                Text(String(format: NSLocalizedString("precision.summary", comment: ""), kept, total))
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSecondary)
                    .accessibilityIdentifier("precision.summaryText")
            }
        }
        .padding(.top, 2)
    }

    private var bottomActionBar: some View {
        let valid = validationError == nil
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                auditionButton(valid: valid)
                applyButton(valid: valid)
            }
            VStack(spacing: 8) {
                applyButton(valid: valid)
                auditionButton(valid: valid)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .higLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous), interactive: false)
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private func auditionButton(valid: Bool) -> some View {
        Button {
            if validateInputs() {
                vm.toggleAudition(track: draftTrack)
            }
        } label: {
            Label(
                isAuditioningThisTrack ? "precision.stop_audition" : "precision.audition",
                systemImage: isAuditioningThisTrack ? "stop.fill" : "play.fill"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.inkPrimary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Theme.surfaceSubtle, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.borderStrong, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!valid)
        .opacity(valid ? 1 : 0.45)
        .accessibilityIdentifier("precision.auditionButton")
    }

    private func applyButton(valid: Bool) -> some View {
        Button {
            if validateInputs() && vm.replaceTrack(draftTrack, refreshBlend: true) {
                vm.stopAuditionIfActive()
                dismiss()
            }
        } label: {
            Label("precision.apply", systemImage: "checkmark")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Theme.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!valid)
        .opacity(valid ? 1 : 0.45)
        .accessibilityIdentifier("precision.applyButton")
    }

    // MARK: - Validation

    private func handleTextEdited() {
        guard !isSyncingText else { return }
        vm.stopAuditionIfActive()
        _ = validateInputs()
    }

    @discardableResult
    private func validateInputs() -> Bool {
        do {
            let parsedStart = try parseField(startText, previous: trimStart)
            var parsedEnd = try parseField(endText, previous: trimEnd)
            let parsedLead = try parseField(leadingText, previous: leading)
            let parsedTrail = try parseField(trailingText, previous: trailing)

            if endText.trimmingCharacters(in: .whitespacesAndNewlines) == Track.seconds(track.sourceFrames) {
                parsedEnd = track.sourceFrames
            }

            if parsedStart >= parsedEnd || parsedEnd > track.sourceFrames {
                validationError = String(
                    format: NSLocalizedString("precision.error.range", comment: ""),
                    Track.seconds(track.sourceFrames)
                )
                return false
            }

            let clipLen = parsedEnd - parsedStart
            let (s1, ov1) = parsedLead.addingReportingOverflow(clipLen)
            let (total, ov2) = s1.addingReportingOverflow(parsedTrail)
            if ov1 || ov2 || total > Track.maxTimeFrames {
                validationError = NSLocalizedString("precision.error.format", comment: "")
                return false
            }

            trimStart = parsedStart
            trimEnd = parsedEnd
            leading = parsedLead
            trailing = parsedTrail
            validationError = nil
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
