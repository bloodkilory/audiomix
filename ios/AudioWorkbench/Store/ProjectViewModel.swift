import AVFoundation
import Foundation
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum AppearancePreference: String, CaseIterable, Identifiable {
    case system
    case dark
    case light

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    var localizedTitle: String {
        switch self {
        case .system: return String(localized: "settings.appearance.system", defaultValue: "System")
        case .dark: return String(localized: "settings.appearance.dark", defaultValue: "Dark")
        case .light: return String(localized: "settings.appearance.light", defaultValue: "Light")
        }
    }
}

enum ActiveSheet: Identifiable {
    case smartBlend
    case precisionEdit(Track)
    case export
    case paywall(ProFeatureReason)
    case settings

    var id: String {
        switch self {
        case .smartBlend: return "smartBlend"
        case .precisionEdit(let track): return "precisionEdit-\(track.id.uuidString)"
        case .export: return "export"
        case .paywall(let reason): return "paywall-\(reason.rawValue)"
        case .settings: return "settings"
        }
    }
}

struct ExportedAudioDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.mpeg4Audio, .wav, UTType(filenameExtension: "flac") ?? .audio] }

    let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: fileURL, options: .immediate)
    }
}

@Observable
@MainActor
final class ProjectViewModel {
    enum PlaybackTarget: Equatable {
        case timeline
        case audition(UUID)
    }

    let store: ProjectStore
    let entitlement: ProEntitlementManager
    private let player = PreviewPlayer()
    private let recorder = AudioRecorderService()

    private(set) var tracks: [Track] = []
    private(set) var headSeconds: Int = 0
    private(set) var tailSeconds: Int = 0
    private(set) var smartBlendEnabled: Bool = false
    private(set) var blendProfiles: [UUID: SmartBlend.Profile] = [:]

    private(set) var isPlaying: Bool = false
    private(set) var playbackTarget: PlaybackTarget = .timeline
    private(set) var playingTrackCount: Int = 0
    var playheadFrame: Int64 = 0

    private(set) var isRecording: Bool = false
    private(set) var recordingElapsed: TimeInterval = 0
    private(set) var recordingMeter: Float = 0

    private(set) var busyMessage: String?
    var bannerMessage: String?
    var activeSheet: ActiveSheet?

    // Rename & Delete dialogs
    var renamingTrack: Track?
    var deletingTrack: Track?

    // iPadOS inline Inspector selection (minimizes modal sheets on large iPad screens)
    var inspectedTrackID: UUID?
    var isInspectorPresented: Bool = true

    var inspectedTrack: Track? {
        if let id = inspectedTrackID, let found = tracks.first(where: { $0.id == id }) {
            return found
        }
        return tracks.first
    }

    func selectForInspection(_ track: Track) {
        inspectedTrackID = track.id
    }

    // Share Sheet & File Exporter triggers
    var shareFileURL: URL?
    var saveDocument: ExportedAudioDocument?
    var saveDocumentType: UTType = .mpeg4Audio
    var saveDefaultFilename: String = "AudioWorkbench"
    var isPresentingFileExporter: Bool = false

    // Appearance preference persisted in UserDefaults
    var appearance: AppearancePreference {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "aw_appearance")
        }
    }

    // Dedicated Senior-Friendly Large Text Mode (100% Free, works alongside iOS Dynamic Type)
    var largeTextMode: Bool {
        didSet {
            UserDefaults.standard.set(largeTextMode, forKey: "aw_large_text_mode")
        }
    }

    private var playTimer: Timer?
    private var bannerDismissTask: Task<Void, Never>?
    private var profileRevision: Int = 0
    private var isSeeking: Bool = false
    private var resumeAfterSeek: Bool = false

    init(store: ProjectStore = ProjectStore(), entitlement: ProEntitlementManager = ProEntitlementManager()) {
        self.store = store
        self.entitlement = entitlement
        let savedAppearance = UserDefaults.standard.string(forKey: "aw_appearance")
        self.appearance = AppearancePreference(rawValue: savedAppearance ?? "") ?? .system
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-UITEST_SENIOR_MODE") {
            self.largeTextMode = true
        } else if args.contains(where: { $0.hasPrefix("-UITEST_") }) {
            self.largeTextMode = false
        } else {
            self.largeTextMode = UserDefaults.standard.bool(forKey: "aw_large_text_mode")
        }
        #else
        self.largeTextMode = UserDefaults.standard.bool(forKey: "aw_large_text_mode")
        #endif

        setupRecorderCallbacks()
        loadInitialState()
    }

    // MARK: - Computed Timeline Properties

    var headFrames: Int64 { Int64(headSeconds) * Int64(Track.sampleRate) }
    var tailFrames: Int64 { Int64(tailSeconds) * Int64(Track.sampleRate) }

    var timelineDuration: Int64 {
        guard !tracks.isEmpty else { return 0 }
        let longest = tracks.map(\.duration).max() ?? 0
        return headFrames + longest + tailFrames
    }

    var selectedTracks: [Track] {
        tracks.filter(\.included)
    }

    var allTracksSelected: Bool {
        !tracks.isEmpty && tracks.allSatisfy(\.included)
    }

    var canEdit: Bool {
        busyMessage == nil && !isRecording
    }

    var effectiveSmartBlend: Bool {
        smartBlendEnabled && entitlement.isPro && !tracks.isEmpty
    }

    var smartBlendCounts: (vocals: Int, bgms: Int) {
        var vocals = 0
        var bgms = 0
        for track in tracks {
            if resolvedIsVocal(track) { vocals += 1 } else { bgms += 1 }
        }
        return (vocals, bgms)
    }

    func resolvedIsVocal(_ track: Track) -> Bool {
        if let profile = blendProfiles[track.id] {
            return profile.vocal
        }
        switch track.role {
        case .vocal: return true
        case .bgm: return false
        case .auto: return track.kind == .recording
        }
    }

    func mix(for audible: [Track]) -> TimelineMix {
        TimelineMix(
            audible: audible,
            headFrames: headFrames,
            duration: timelineDuration,
            smartBlend: effectiveSmartBlend
        )
    }

    // MARK: - Lifecycle & Persistence

    private func loadInitialState() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-UITEST_EMPTY") {
            resetForTesting(trackCount: 0)
            return
        } else if args.contains("-UITEST_FIXTURE_2TRACKS") {
            resetForTesting(trackCount: 2)
            return
        } else if args.contains("-UITEST_FIXTURE_3TRACKS") {
            resetForTesting(trackCount: 3)
            return
        }
        #endif

        do {
            let snapshot = try store.load()
            tracks = snapshot.tracks
            headSeconds = snapshot.headSeconds
            tailSeconds = snapshot.tailSeconds
            smartBlendEnabled = snapshot.smartBlend
            store.pruneOrphanAudioFiles(keeping: Set(tracks.map(\.id)))
            refreshProfiles()
        } catch {
            showBanner(String(localized: "error.load_project", defaultValue: "Could not read saved project."))
        }
    }

    private func commit(
        tracks nextTracks: [Track],
        head nextHead: Int? = nil,
        tail nextTail: Int? = nil,
        smartBlend nextBlend: Bool? = nil,
        refreshBlendProfiles: Bool = false
    ) -> Bool {
        let resolvedHead = nextTracks.isEmpty ? 0 : max(0, nextHead ?? headSeconds)
        let resolvedTail = nextTracks.isEmpty ? 0 : max(0, nextTail ?? tailSeconds)
        let resolvedBlend = !nextTracks.isEmpty && (nextBlend ?? smartBlendEnabled)

        let snapshot = ProjectSnapshot(
            tracks: nextTracks,
            headSeconds: resolvedHead,
            tailSeconds: resolvedTail,
            smartBlend: resolvedBlend
        )
        do {
            try store.save(snapshot)
            tracks = nextTracks
            headSeconds = resolvedHead
            tailSeconds = resolvedTail
            smartBlendEnabled = resolvedBlend
            playheadFrame = min(playheadFrame, timelineDuration)
            if refreshBlendProfiles {
                refreshProfiles()
            }
            return true
        } catch {
            showBanner(String(localized: "error.save_failed", defaultValue: "Could not save project. Check available device storage."))
            return false
        }
    }

    private func refreshProfiles() {
        profileRevision += 1
        let rev = profileRevision
        let snapshot = tracks
        let dir = store.audioDirectory
        if snapshot.isEmpty {
            blendProfiles = [:]
            return
        }
        Task.detached(priority: .userInitiated) { [weak self] in
            let computed = SmartBlend.analyze(audioDirectory: dir, tracks: snapshot)
            await MainActor.run {
                guard let self, self.profileRevision == rev else { return }
                self.blendProfiles = computed
            }
        }
    }

    // MARK: - Track Editing Actions

    func toggleInclude(_ track: Track) {
        guard canEdit else { return }
        stopPlayback(reset: false)
        _ = replaceTrack(track.withIncluded(!track.included), refreshBlend: false)
    }

    func toggleSelectAll() {
        guard canEdit, !tracks.isEmpty else { return }
        stopPlayback(reset: false)
        let nextSelected = !allTracksSelected
        let updated = tracks.map { $0.withIncluded(nextSelected) }
        _ = commit(tracks: updated)
    }

    @discardableResult
    func replaceTrack(_ updated: Track, refreshBlend: Bool = true) -> Bool {
        guard canEdit else { return false }
        guard let idx = tracks.firstIndex(where: { $0.id == updated.id }) else { return false }
        var next = tracks
        next[idx] = updated
        return commit(tracks: next, refreshBlendProfiles: refreshBlend)
    }

    func renameTrack(_ track: Track, to newName: String) -> Bool {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let limited = String(trimmed.prefix(100))
        return replaceTrack(track.edited(name: limited), refreshBlend: true)
    }

    @discardableResult
    func removeTrack(_ track: Track) -> Bool {
        guard canEdit else { return false }
        stopPlayback(reset: false)
        let next = tracks.filter { $0.id != track.id }
        guard next.count != tracks.count else { return false }
        guard commit(tracks: next, refreshBlendProfiles: true) else { return false }
        store.removeAudioFile(for: track.id)
        if case .precisionEdit(let editing) = activeSheet, editing.id == track.id {
            activeSheet = nil
        }
        return true
    }

    func adjustSilence(head: Bool, delta: Int) {
        guard canEdit, !tracks.isEmpty else { return }
        stopPlayback(reset: false)
        let current = head ? headSeconds : tailSeconds
        let next = max(0, min(3600, current + delta))
        guard next != current else { return }
        _ = commit(
            tracks: tracks,
            head: head ? next : headSeconds,
            tail: head ? tailSeconds : next
        )
    }

    // MARK: - Pro-Gated Features

    private func presentSheet(_ next: ActiveSheet) {
        if activeSheet != nil {
            activeSheet = nil
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(360))
                self?.activeSheet = next
            }
        } else {
            activeSheet = next
        }
    }

    func handleTapSmartBlendToggle() {
        guard canEdit, !tracks.isEmpty else { return }
        stopPlayback(reset: false)
        if !entitlement.isPro {
            presentSheet(.paywall(.smartBlend))
            return
        }
        _ = commit(tracks: tracks, smartBlend: !smartBlendEnabled)
    }

    func openSmartBlendSheet() {
        guard canEdit, !tracks.isEmpty else { return }
        stopPlayback(reset: false)
        if !entitlement.isPro {
            presentSheet(.paywall(.smartBlend))
            return
        }
        presentSheet(.smartBlend)
    }

    func setTrackRole(_ track: Track, role: TrackRole) {
        guard canEdit, entitlement.isPro else { return }
        stopPlayback(reset: false)
        _ = replaceTrack(track.withRole(role), refreshBlend: true)
    }

    func openPrecisionEdit(for track: Track) {
        guard canEdit else { return }
        stopPlayback(reset: false)
        if !entitlement.isPro {
            presentSheet(.paywall(.precisionEdit))
            return
        }
        presentSheet(.precisionEdit(track))
    }

    func openExportSheet() {
        guard canEdit, !tracks.isEmpty else { return }
        stopPlayback(reset: false)
        presentSheet(.export)
    }

    func openPaywall(reason: ProFeatureReason = .general) {
        stopPlayback(reset: false)
        presentSheet(.paywall(reason))
    }

    func openSettings() {
        stopPlayback(reset: false)
        presentSheet(.settings)
    }

    var canAddMoreTracksFreeCheck: Bool {
        entitlement.isPro || tracks.count < ProEntitlementManager.freeTrackLimit
    }

    // MARK: - Playback Controls

    func togglePlaySelected() {
        if isPlaying && playbackTarget == .timeline {
            stopPlayback(reset: false)
        } else {
            playSelected(from: playheadFrame)
        }
    }

    func playSelected(from requestedStart: Int64) {
        guard canEdit else { return }
        let audible = selectedTracks
        guard !audible.isEmpty else { return }
        let timelineMix = mix(for: audible)
        startPlayback(target: .timeline, mix: timelineMix, startFrame: requestedStart)
    }

    func toggleAudition(track: Track) {
        if isPlaying, case .audition(let id) = playbackTarget, id == track.id {
            stopPlayback(reset: false)
        } else {
            startPlayback(target: .audition(track.id), mix: .audition(track), startFrame: 0)
        }
    }

    func stopAuditionIfActive() {
        if isPlaying, case .audition = playbackTarget {
            stopPlayback(reset: false)
        }
    }

    func beginScrubbing() {
        isSeeking = true
        resumeAfterSeek = isPlaying && playbackTarget == .timeline
        if isPlaying {
            stopPlayback(reset: false)
        }
    }

    func updateScrub(progress: Double) {
        let clamped = max(0, min(1, progress))
        playheadFrame = Int64((Double(timelineDuration) * clamped).rounded())
    }

    func endScrubbing() {
        isSeeking = false
        if resumeAfterSeek {
            resumeAfterSeek = false
            playSelected(from: playheadFrame)
        }
    }

    func stopPlayback(reset: Bool) {
        playTimer?.invalidate()
        playTimer = nil
        if isPlaying {
            if playbackTarget == .timeline {
                playheadFrame = min(timelineDuration, player.currentPosition)
            }
            player.stop()
            isPlaying = false
            playingTrackCount = 0
        }
        if reset {
            playheadFrame = 0
        }
    }

    private func startPlayback(target: PlaybackTarget, mix: TimelineMix, startFrame: Int64) {
        stopPlayback(reset: false)
        let effectiveStart = startFrame >= mix.duration ? 0 : max(0, startFrame)
        playbackTarget = target
        playingTrackCount = mix.audible.count
        isPlaying = true
        if target == .timeline {
            playheadFrame = effectiveStart
        }

        let endFrame = mix.duration
        player.start(audioDirectory: store.audioDirectory, mix: mix, startFrame: effectiveStart) { [weak self] error in
            guard let self else { return }
            self.playTimer?.invalidate()
            self.playTimer = nil
            if self.playbackTarget == .timeline && error == nil {
                self.playheadFrame = endFrame
            }
            self.isPlaying = false
            self.playingTrackCount = 0
            if error != nil {
                self.showBanner(String(localized: "error.playback_interrupted", defaultValue: "Playback interrupted. Please try again."))
            }
        }

        playTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, self.playbackTarget == .timeline, !self.isSeeking else { return }
                self.playheadFrame = min(self.timelineDuration, self.player.currentPosition)
            }
        }
    }

    // MARK: - Recording

    func requestStartRecording() {
        guard canEdit else { return }
        stopPlayback(reset: false)
        if !canAddMoreTracksFreeCheck {
            activeSheet = .paywall(.unlimitedTracks)
            return
        }

        Task {
            let granted = await recorder.requestPermission()
            guard granted else {
                showBanner(RecordingError.permissionDenied.localizedDescription)
                return
            }
            do {
                try recorder.start()
                isRecording = true
                recordingElapsed = 0
                recordingMeter = 0
                UIApplication.shared.isIdleTimerDisabled = true
            } catch {
                showBanner(error.localizedDescription)
            }
        }
    }

    func finishRecording() {
        guard isRecording else { return }
        UIApplication.shared.isIdleTimerDisabled = false
        isRecording = false
        recordingMeter = 0
        do {
            let url = try recorder.stop()
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm:ss"
            let prefix = String(localized: "track.recording_prefix", defaultValue: "Recording")
            let name = "\(prefix) \(formatter.string(from: Date()))"
            importFiles([(url, name, true)])
        } catch {
            showBanner(error.localizedDescription)
        }
    }

    func handleSceneBackground() {
        stopPlayback(reset: false)
        if isRecording {
            finishRecording()
        }
    }

    private func setupRecorderCallbacks() {
        recorder.onMeterUpdate = { [weak self] elapsed, level in
            self?.recordingElapsed = elapsed
            self?.recordingMeter = level
        }
        recorder.onInterrupted = { [weak self] savedURL in
            guard let self else { return }
            UIApplication.shared.isIdleTimerDisabled = false
            self.isRecording = false
            self.recordingMeter = 0
            if let url = savedURL {
                let formatter = DateFormatter()
                formatter.dateFormat = "HH:mm:ss"
                let prefix = String(localized: "track.recording_prefix", defaultValue: "Recording")
                self.importFiles([(url, "\(prefix) \(formatter.string(from: Date()))", true)])
            } else {
                self.showBanner(String(localized: "error.recording_interrupted", defaultValue: "Recording was interrupted."))
            }
        }
    }

    // MARK: - Importing Audio & Video

    func importPickedURLs(_ urls: [URL], temporaryCopy: Bool = false) {
        guard !urls.isEmpty else { return }
        stopPlayback(reset: false)
        if !canAddMoreTracksFreeCheck {
            if temporaryCopy {
                for u in urls { try? FileManager.default.removeItem(at: u) }
            }
            activeSheet = .paywall(.unlimitedTracks)
            return
        }

        var allowedURLs = urls
        var hitLimit = false
        if !entitlement.isPro {
            let remaining = max(0, ProEntitlementManager.freeTrackLimit - tracks.count)
            if allowedURLs.count > remaining {
                let dropped = Array(allowedURLs.dropFirst(remaining))
                if temporaryCopy {
                    for u in dropped { try? FileManager.default.removeItem(at: u) }
                }
                allowedURLs = Array(allowedURLs.prefix(remaining))
                hitLimit = true
            }
        }

        let items: [(URL, String?, Bool)] = allowedURLs.map { ($0, nil, temporaryCopy) }
        importFiles(items, notifyTrackLimitAfter: hitLimit)
    }

    private func importFiles(_ items: [(url: URL, name: String?, deleteAfter: Bool)], notifyTrackLimitAfter: Bool = false) {
        guard canEdit, !items.isEmpty else { return }
        let isRec = items.count == 1 && items[0].name != nil && items[0].deleteAfter
        busyMessage = isRec
            ? String(localized: "status.saving_recording", defaultValue: "Saving recording…")
            : String(localized: "status.extracting_audio", defaultValue: "Extracting audio track…")

        let initialCount = tracks.count
        let storeRef = store

        Task.detached(priority: .userInitiated) { [weak self] in
            var imported: [Track] = []
            var firstError: String?

            for item in items {
                defer {
                    if item.deleteAfter {
                        try? FileManager.default.removeItem(at: item.url)
                    }
                }
                do {
                    let colorIdx = (initialCount + imported.count) % Theme.trackPalette.count
                    let track = try await MediaImporter.importMedia(
                        from: item.url,
                        displayName: item.name,
                        isRecording: isRec,
                        colorIndex: colorIdx,
                        store: storeRef
                    )
                    imported.append(track)
                } catch {
                    if firstError == nil {
                        firstError = (error as? LocalizedError)?.errorDescription
                            ?? MediaImportError.unreadableFile.localizedDescription
                    }
                }
            }

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.busyMessage = nil
                if imported.isEmpty {
                    if let firstError { self.showBanner(firstError) }
                    return
                }
                var next = self.tracks
                next.append(contentsOf: imported)
                if !self.commit(tracks: next, refreshBlendProfiles: true) {
                    for t in imported { self.store.removeAudioFile(for: t.id) }
                    return
                }
                if notifyTrackLimitAfter {
                    self.showBanner(String(localized: "pro.notice.free_limit_reached", defaultValue: "Free plan supports 2 tracks. Upgrade to Pro for unlimited tracks."))
                } else if firstError != nil {
                    let format = String(localized: "status.partial_import", defaultValue: "Added %lld track(s); %lld file(s) could not be imported.")
                    self.showBanner(String(format: format, imported.count, items.count - imported.count))
                }
            }
        }
    }

    // MARK: - Export & Share

    func exportAudio(tracks chosen: [Track], fileName: String, format: ExportFormat, forShare: Bool) {
        guard canEdit, !chosen.isEmpty else { return }
        if format.isProOnly && !entitlement.isPro {
            activeSheet = .paywall(.losslessExport)
            return
        }
        let isSubset = chosen.count < tracks.count
        if isSubset && !entitlement.isPro {
            activeSheet = .paywall(.selectedTracksExport)
            return
        }
        guard let safeName = AudioExporter.sanitizeFileName(fileName, format: format) else {
            showBanner(AudioExportError.invalidFileName.localizedDescription)
            return
        }

        let exportMix = mix(for: chosen)
        let dir = store.audioDirectory
        activeSheet = nil
        busyMessage = String(localized: "status.exporting", defaultValue: "Exporting \(format.displayName)…")

        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let outputURL = try AudioExporter.exportToCache(
                    audioDirectory: dir,
                    mix: exportMix,
                    rawFileName: safeName,
                    format: format
                )
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.busyMessage = nil
                    if forShare {
                        self.shareFileURL = outputURL
                    } else {
                        self.saveDocument = ExportedAudioDocument(fileURL: outputURL)
                        self.saveDocumentType = format.contentType
                        self.saveDefaultFilename = safeName
                        self.isPresentingFileExporter = true
                    }
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.busyMessage = nil
                    self.showBanner((error as? LocalizedError)?.errorDescription ?? AudioExportError.emptyOutput.localizedDescription)
                }
            }
        }
    }

    // MARK: - Banner Notifications

    func showBanner(_ text: String) {
        bannerDismissTask?.cancel()
        bannerMessage = text
        bannerDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            self?.bannerMessage = nil
        }
    }

    // MARK: - Debug / UI Test Fixtures

    #if DEBUG
    func resetForTesting(trackCount: Int) {
        stopPlayback(reset: true)
        for t in tracks { store.removeAudioFile(for: t.id) }
        try? store.ensureDirectories()

        guard trackCount > 0 else {
            _ = commit(tracks: [], head: 0, tail: 0, smartBlend: false, refreshBlendProfiles: true)
            return
        }

        var generated: [Track] = []
        let specs: [(String, TrackKind, Double, Int, Bool, Int64)] = [
            (String(localized: "fixture.track1", defaultValue: "Podcast Vocal"), .recording, 12.0, 0, true, 0),
            (String(localized: "fixture.track2", defaultValue: "Ambient Piano BGM"), .audio, 18.0, 1, false, 0),
            (String(localized: "fixture.track3", defaultValue: "City Rain Video"), .video, 8.0, 2, false, Int64(Track.sampleRate) * 3)
        ]

        for i in 0..<min(trackCount, specs.count) {
            let (name, kind, secs, colorIdx, isVocalWave, leadingFrames) = specs[i]
            if let track = makeSyntheticTrack(
                name: name,
                kind: kind,
                durationSeconds: secs,
                colorIndex: colorIdx,
                vocalLike: isVocalWave,
                leading: leadingFrames
            ) {
                generated.append(track)
            }
        }

        _ = commit(tracks: generated, head: 0, tail: 0, smartBlend: false, refreshBlendProfiles: true)
    }

    private func makeSyntheticTrack(
        name: String,
        kind: TrackKind,
        durationSeconds: Double,
        colorIndex: Int,
        vocalLike: Bool,
        leading: Int64
    ) -> Track? {
        let frames = Int64(Double(Track.sampleRate) * durationSeconds)
        let id = UUID()
        let url = store.audioFileURL(for: id)
        var peakAcc = MediaImporter.PeakAccumulator(initialPeakFrames: 256, maxBuckets: 2048)

        let chunkFrames = 4096
        var pcm = [Int16](repeating: 0, count: chunkFrames * 2)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: url) else { return nil }
        defer { try? handle.close() }

        var written: Int64 = 0
        while written < frames {
            let count = Int(min(Int64(chunkFrames), frames - written))
            for f in 0..<count {
                let t = Double(written + Int64(f)) / Double(Track.sampleRate)
                let l: Double
                let r: Double
                if vocalLike {
                    // Speech-like syllabic cadence (center-locked mono, 220-1100Hz harmonics, pauses)
                    let phrase = sin(2 * .pi * 0.45 * t) > -0.15 ? 1.0 : 0.03
                    let syll = 0.55 + 0.45 * sin(2 * .pi * 3.8 * t)
                    let sig = phrase * syll * (0.55 * sin(2 * .pi * 240 * t) + 0.35 * sin(2 * .pi * 580 * t) + 0.2 * sin(2 * .pi * 1180 * t))
                    l = sig * 14_000
                    r = l
                } else {
                    // Wide stereo warm BGM chords with sub-bass
                    let env = 0.72 + 0.28 * sin(2 * .pi * 0.25 * t)
                    let bass = 0.48 * sin(2 * .pi * 82.4 * t)
                    let chordL = 0.32 * sin(2 * .pi * 261.6 * t) + 0.22 * sin(2 * .pi * 329.6 * t)
                    let chordR = 0.32 * sin(2 * .pi * 392.0 * t) + 0.22 * sin(2 * .pi * 523.3 * t)
                    l = env * (bass + chordL) * 11_000
                    r = env * (bass + chordR) * 11_000
                }
                pcm[f * 2] = Int16(max(-32767, min(32767, Int(l)))).littleEndian
                pcm[f * 2 + 1] = Int16(max(-32767, min(32767, Int(r)))).littleEndian
            }
            let byteCount = count * Track.frameBytes
            pcm.withUnsafeBytes { raw in
                let data = Data(bytes: raw.baseAddress!, count: byteCount)
                try? handle.write(contentsOf: data)
            }
            pcm.withUnsafeBufferPointer { buf in
                peakAcc.append(interleavedStereo: buf.baseAddress!, frames: count)
            }
            written += Int64(count)
        }

        let (peakFrames, peaks) = peakAcc.finish()
        return try? Track(
            id: id,
            name: name,
            kind: kind,
            colorIndex: colorIndex,
            sourceFrames: frames,
            peakFrames: peakFrames,
            peaks: peaks,
            trimStart: 0,
            trimEnd: frames,
            leading: leading,
            trailing: 0,
            included: true,
            volume: Track.defaultVolume,
            role: .auto
        )
    }
    #endif
}
