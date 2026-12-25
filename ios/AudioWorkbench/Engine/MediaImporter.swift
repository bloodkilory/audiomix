import AVFoundation
import Foundation

enum MediaImportError: Error, Equatable, LocalizedError {
    case noAudioTrack
    case unreadableFile
    case emptyAudio
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .noAudioTrack:
            return String(localized: "error.no_audio_track", defaultValue: "The selected file has no audio track.")
        case .unreadableFile:
            return String(localized: "error.unreadable_media", defaultValue: "Could not read audio. Check the file format and available storage.")
        case .emptyAudio:
            return String(localized: "error.empty_audio", defaultValue: "The audio track is empty.")
        case .writeFailed:
            return String(localized: "error.save_failed", defaultValue: "Could not save project. Check available device storage.")
        }
    }
}

enum MediaImporter {
    private static let initialPeakFrames = 256
    private static let maxPeakBuckets = 2048

    /// Decodes any audio or video URL into 44.1 kHz / 16-bit Stereo PCM saved inside `store.audioDirectory`,
    /// returning an immutable `Track` ready for the timeline.
    static func importMedia(
        from sourceURL: URL,
        displayName: String?,
        isRecording: Bool,
        colorIndex: Int,
        store: ProjectStore
    ) async throws -> Track {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let asset = AVURLAsset(url: sourceURL)
        let audioTracks: [AVAssetTrack]
        let videoTracks: [AVAssetTrack]
        do {
            audioTracks = try await asset.loadTracks(withMediaType: .audio)
            videoTracks = try await asset.loadTracks(withMediaType: .video)
        } catch {
            throw MediaImportError.unreadableFile
        }
        guard !audioTracks.isEmpty else {
            throw MediaImportError.noAudioTrack
        }

        let kind: TrackKind = isRecording ? .recording : (!videoTracks.isEmpty ? .video : .audio)
        let resolvedName: String = {
            if let name = displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                return name
            }
            let base = sourceURL.deletingPathExtension().lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return base.isEmpty ? String(localized: "track.default_name", defaultValue: "Imported Track") : base
        }()

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw MediaImportError.unreadableFile
        }

        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: Double(Track.sampleRate),
            AVNumberOfChannelsKey: Track.channels,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]

        let output = AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: outputSettings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw MediaImportError.unreadableFile
        }
        reader.add(output)
        guard reader.startReading() else {
            throw MediaImportError.unreadableFile
        }

        try store.ensureDirectories()
        let trackID = UUID()
        let finalURL = store.audioFileURL(for: trackID)
        let tempURL = store.audioDirectory.appendingPathComponent("\(trackID.uuidString).part")
        FileManager.default.createFile(atPath: tempURL.path, contents: nil)

        var peakAcc = PeakAccumulator(initialPeakFrames: initialPeakFrames, maxBuckets: maxPeakBuckets)
        var totalFrames: Int64 = 0

        do {
            let handle = try FileHandle(forWritingTo: tempURL)
            defer { try? handle.close() }

            while reader.status == .reading {
                guard let sampleBuffer = output.copyNextSampleBuffer() else { break }
                guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
                var length = 0
                var dataPointer: UnsafeMutablePointer<Int8>?
                let status = CMBlockBufferGetDataPointer(
                    blockBuffer,
                    atOffset: 0,
                    lengthAtOffsetOut: nil,
                    totalLengthOut: &length,
                    dataPointerOut: &dataPointer
                )
                guard status == kCMBlockBufferNoErr, let ptr = dataPointer, length >= Track.frameBytes else { continue }
                let usableBytes = (length / Track.frameBytes) * Track.frameBytes
                let frameCount = usableBytes / Track.frameBytes
                if frameCount <= 0 { continue }

                let chunk = Data(bytesNoCopy: ptr, count: usableBytes, deallocator: .none)
                try handle.write(contentsOf: chunk)

                ptr.withMemoryRebound(to: Int16.self, capacity: frameCount * Track.channels) { samples in
                    peakAcc.append(interleavedStereo: samples, frames: frameCount)
                }
                totalFrames += Int64(frameCount)
            }
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            throw MediaImportError.writeFailed
        }

        if reader.status == .failed || totalFrames <= 0 {
            try? FileManager.default.removeItem(at: tempURL)
            throw totalFrames <= 0 ? MediaImportError.emptyAudio : MediaImportError.unreadableFile
        }

        do {
            if FileManager.default.fileExists(atPath: finalURL.path) {
                try FileManager.default.removeItem(at: finalURL)
            }
            try FileManager.default.moveItem(at: tempURL, to: finalURL)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            throw MediaImportError.writeFailed
        }

        let (peakFrames, peaks) = peakAcc.finish()
        do {
            return try Track(
                id: trackID,
                name: resolvedName,
                kind: kind,
                colorIndex: colorIndex,
                sourceFrames: totalFrames,
                peakFrames: peakFrames,
                peaks: peaks,
                trimStart: 0,
                trimEnd: totalFrames,
                leading: 0,
                trailing: 0,
                included: true,
                volume: Track.defaultVolume,
                role: .auto
            )
        } catch {
            try? FileManager.default.removeItem(at: finalURL)
            throw error
        }
    }

    /// Generates peaks while streaming PCM samples with O(maxBuckets) bounded memory.
    struct PeakAccumulator {
        private var peakFrames: Int
        private let maxBuckets: Int
        private var buckets: [Int] = []
        private var currentMax: Int = 0
        private var currentCount: Int = 0

        init(initialPeakFrames: Int = 256, maxBuckets: Int = 2048) {
            self.peakFrames = max(1, initialPeakFrames)
            self.maxBuckets = max(16, maxBuckets)
            self.buckets.reserveCapacity(self.maxBuckets + 2)
        }

        mutating func append(interleavedStereo samples: UnsafePointer<Int16>, frames: Int) {
            for f in 0..<frames {
                let l = abs(Int(Int16(littleEndian: samples[f * 2])))
                let r = abs(Int(Int16(littleEndian: samples[f * 2 + 1])))
                let amp = max(l, r)
                if amp > currentMax { currentMax = amp }
                currentCount += 1
                if currentCount >= peakFrames {
                    buckets.append(min(32767, currentMax))
                    currentMax = 0
                    currentCount = 0
                    if buckets.count >= maxBuckets {
                        compact()
                    }
                }
            }
        }

        mutating func finish() -> (peakFrames: Int, peaks: [Int]) {
            if currentCount > 0 || buckets.isEmpty {
                buckets.append(min(32767, currentMax))
                currentMax = 0
                currentCount = 0
            }
            return (peakFrames, buckets)
        }

        private mutating func compact() {
            var merged: [Int] = []
            merged.reserveCapacity((buckets.count + 1) / 2)
            var i = 0
            while i < buckets.count {
                let a = buckets[i]
                let b = (i + 1 < buckets.count) ? buckets[i + 1] : 0
                merged.append(max(a, b))
                i += 2
            }
            buckets = merged
            peakFrames *= 2
        }
    }
}
