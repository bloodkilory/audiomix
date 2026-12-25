import SwiftUI
import UIKit

/// Export & Share Sheet: format selection (M4A Free, WAV/FLAC Pro), scope selection (All / Selected),
/// custom sanitized filename input, and Share Sheet / Save to Files paths.
struct ExportSheet: View {
    @Bindable var vm: ProjectViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isSeniorScale: Bool { dynamicTypeSize.isAccessibilitySize }

    @State private var selectedFormat: ExportFormat = .m4a
    @State private var exportSelectedOnly: Bool = false
    @State private var fileNameInput: String

    init(vm: ProjectViewModel) {
        self.vm = vm
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let prefix = NSLocalizedString("export.default_prefix", comment: "")
        _fileNameInput = State(initialValue: "\(prefix)-\(formatter.string(from: Date()))")
    }

    private var sanitizedName: String? {
        AudioExporter.sanitizeFileName(fileNameInput, format: selectedFormat)
    }

    private var hasSubsetChoice: Bool {
        let sel = vm.selectedTracks.count
        return sel > 0 && sel < vm.tracks.count
    }

    private var chosenTracks: [Track] {
        (exportSelectedOnly && hasSubsetChoice) ? vm.selectedTracks : vm.tracks
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Format selector
                    VStack(alignment: .leading, spacing: 8) {
                        Text("export.format")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.inkSecondary)

                        Group {
                            if isSeniorScale {
                                VStack(spacing: 8) {
                                    ForEach(ExportFormat.allCases) { fmt in
                                        formatChip(fmt)
                                    }
                                }
                            } else {
                                HStack(spacing: 8) {
                                    ForEach(ExportFormat.allCases) { fmt in
                                        formatChip(fmt)
                                    }
                                }
                            }
                        }

                        Text(specLine)
                            .font(.caption)
                            .foregroundStyle(Theme.inkSecondary)
                    }

                    // Export scope selector (shown when partial tracks are selected)
                    if hasSubsetChoice {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("export.scope")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.inkSecondary)

                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 8) {
                                    scopeChip(all: true)
                                    scopeChip(all: false)
                                }
                                VStack(spacing: 8) {
                                    scopeChip(all: true)
                                    scopeChip(all: false)
                                }
                            }
                        }
                    }

                    // Filename field
                    VStack(alignment: .leading, spacing: 6) {
                        Text("export.filename")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.inkSecondary)

                        HStack(spacing: 6) {
                            TextField("export.filename_placeholder", text: $fileNameInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.body)
                                .foregroundStyle(Theme.inkPrimary)
                                .accessibilityIdentifier("export.filenameField")

                            if !fileNameInput.isEmpty {
                                Button {
                                    fileNameInput = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.body)
                                        .foregroundStyle(Theme.inkTertiary)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text("action.close"))
                                .accessibilityIdentifier("export.clearFilename")
                            }

                            Text(".\(selectedFormat.fileExtension)")
                                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                .foregroundStyle(Theme.inkSecondary)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 48)
                        .background(Theme.waveformWell, in: Theme.cardShape(Theme.controlRadius))
                        .overlay(Theme.cardShape(Theme.controlRadius).strokeBorder(
                            sanitizedName == nil ? Theme.destructive : Theme.borderStrong,
                            lineWidth: 1
                        ))

                        if sanitizedName == nil {
                            Label("error.invalid_filename", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(Theme.destructive)
                                .accessibilityIdentifier("export.filenameError")
                        }
                    }

                    // Export buttons
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            shareActionButton
                            saveActionButton
                        }
                        VStack(spacing: 10) {
                            shareActionButton
                            saveActionButton
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }
            .higScrollEdgeSoft()
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("export.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text("action.close"))
                    .accessibilityIdentifier("export.closeButton")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var specLine: String {
        if vm.effectiveSmartBlend {
            return "\(selectedFormat.specSummary) · \(NSLocalizedString("smartblend.title", comment: ""))"
        }
        return selectedFormat.specSummary
    }

    private func formatChip(_ format: ExportFormat) -> some View {
        let selected = selectedFormat == format
        let locked = format.isProOnly && !vm.entitlement.isPro
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if locked {
                vm.openPaywall(reason: .losslessExport)
            } else {
                selectedFormat = format
            }
        } label: {
            HStack(spacing: 4) {
                Text(format.displayName)
                    .font((isSeniorScale ? Font.subheadline : Font.caption).weight(selected ? .bold : .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if locked {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                }
            }
            .foregroundStyle(selected ? .white : Theme.inkPrimary)
            .frame(maxWidth: .infinity, minHeight: isSeniorScale ? 52 : 42)
            .padding(.horizontal, 6)
            .background {
                Theme.cardShape(Theme.controlRadius)
                    .fill(selected ? Theme.accent : Theme.surface)
            }
            .overlay {
                if !selected {
                    Theme.cardShape(Theme.controlRadius)
                        .strokeBorder(Theme.border, lineWidth: 1)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("export.format.\(format.rawValue)")
    }

    private func scopeChip(all: Bool) -> some View {
        let active = all ? !exportSelectedOnly : exportSelectedOnly
        let locked = !all && !vm.entitlement.isPro
        let label = all
            ? String(format: NSLocalizedString("export.scope.all", comment: ""), vm.tracks.count)
            : String(format: NSLocalizedString("export.scope.selected", comment: ""), vm.selectedTracks.count)

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if locked {
                vm.openPaywall(reason: .selectedTracksExport)
            } else {
                exportSelectedOnly = !all
            }
        } label: {
            HStack(spacing: 5) {
                Text(label)
                    .font(.caption.weight(active ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if locked {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                }
            }
            .foregroundStyle(active ? Theme.accent : Theme.inkSecondary)
            .frame(maxWidth: .infinity, minHeight: 42)
            .padding(.horizontal, 10)
            .background {
                Theme.cardShape(Theme.controlRadius)
                    .fill(active ? Theme.accent.opacity(0.14) : Theme.surface)
            }
            .overlay {
                Theme.cardShape(Theme.controlRadius)
                    .strokeBorder(active ? Theme.accent.opacity(0.65) : Theme.border, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(all ? "export.scope.all" : "export.scope.selected")
    }

    private var shareActionButton: some View {
        let valid = sanitizedName != nil && !chosenTracks.isEmpty
        return Button {
            guard let safeName = sanitizedName else { return }
            vm.exportAudio(tracks: chosenTracks, fileName: safeName, format: selectedFormat, forShare: true)
        } label: {
            Label("export.action.share", systemImage: "square.and.arrow.up")
                .font((isSeniorScale ? Font.headline : Font.subheadline).weight(.bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, isSeniorScale ? 10 : 0)
                .frame(maxWidth: .infinity, minHeight: isSeniorScale ? 56 : 50)
                .background(Theme.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!valid)
        .opacity(valid ? 1 : 0.45)
        .accessibilityIdentifier("export.shareButton")
    }

    private var saveActionButton: some View {
        let valid = sanitizedName != nil && !chosenTracks.isEmpty
        return Button {
            guard let safeName = sanitizedName else { return }
            vm.exportAudio(tracks: chosenTracks, fileName: safeName, format: selectedFormat, forShare: false)
        } label: {
            Label("export.action.save", systemImage: "folder")
                .font((isSeniorScale ? Font.headline : Font.subheadline).weight(.semibold))
                .foregroundStyle(Theme.inkPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, isSeniorScale ? 10 : 0)
                .frame(maxWidth: .infinity, minHeight: isSeniorScale ? 56 : 50)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.borderStrong, lineWidth: isSeniorScale ? 1.5 : 1))
        }
        .buttonStyle(.plain)
        .disabled(!valid)
        .opacity(valid ? 1 : 0.45)
        .accessibilityIdentifier("export.saveButton")
    }
}
