import AudioToolbox
import AVFoundation
import Foundation
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case m4a
    case wav
    case flac

    var id: String { rawValue }

    var fileExtension: String { rawValue }

    var isProOnly: Bool {
        switch self {
        case .m4a: return false
        case .wav, .flac: return true
        }
    }

    var displayName: String {
        switch self {
        case .m4a: return "M4A (AAC)"
        case .wav: return "WAV"
        case .flac: return "FLAC"
        }
    }

    var specSummary: String {
        switch self {
        case .m4a: return String(localized: "export.spec.m4a", defaultValue: "Stereo · 44.1 kHz · AAC 256 kbps")
        case .wav: return String(localized: "export.spec.wav", defaultValue: "Stereo · 44.1 kHz · 16-bit Lossless PCM")
        case .flac: return String(localized: "export.spec.flac", defaultValue: "Stereo · 44.1 kHz · Lossless FLAC")
        }
    }

    var contentType: UTType {
        switch self {
        case .m4a: return .mpeg4Audio
        case .wav: return .wav
        case .flac: return UTType(filenameExtension: "flac") ?? .audio
        }
    }
}

enum AudioExportError: Error, Equatable, LocalizedError {
    case noTracksSelected
    case invalidFileName
    case encoderSetupFailed(OSStatus)
    case encodingFailed(OSStatus)
    case emptyOutput

    var errorDescription: String? {
        switch self {
        case .noTracksSelected:
            return String(localized: "error.export_no_tracks", defaultValue: "Select at least one track to export.")
        case .invalidFileName:
            return String(localized: "error.invalid_filename", defaultValue: "Enter a valid file name without / \\ : * ? \" < > |")
        case .encoderSetupFailed, .encodingFailed, .emptyOutput:
            return String(localized: "error.export_failed", defaultValue: "Export failed. Check available storage and try again.")
        }
    }
}

enum AudioExporter {
    private static let maxBaseNameLength = 80
    private static let shareTTL: TimeInterval = 3600
    private static let knownExtensions = [".m4a", ".wav", ".flac", ".mp3", ".aac"]

    /// Cleans a user-entered file name into a safe single-segment file name with the target format's extension.
    /// Returns `nil` if nothing usable remains after removing illegal characters.
    static func sanitizeFileName(_ raw: String?, format: ExportFormat) -> String? {
        guard let raw else { return nil }
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        var stripped = true
        while stripped {
            stripped = false
            let lower = base.lowercased()
            for ext in knownExtensions where lower.hasSuffix(ext) {
                base = String(base.dropLast(ext.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                stripped = true
            }
        }

        let forbidden: Set<Character> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]
        var clean = ""
        clean.reserveCapacity(base.count)
        var lastSpace = false

        for ch in base {
            if let ascii = ch.asciiValue, (ascii < 0x20 || ascii == 0x7F) {
                continue
            }
            if forbidden.contains(ch) {
                continue
            }
            if ch.isWhitespace {
                if !lastSpace && !clean.isEmpty {
                    clean.append(" ")
                    lastSpace = true
                }
            } else {
                clean.append(ch)
                lastSpace = false
            }
        }

        var normalized = clean.trimmingCharacters(in: .whitespacesAndNewlines)
        while normalized.contains("..") {
            normalized = normalized.replacingOccurrences(of: "..", with: ".")
        }
        while normalized.hasPrefix(".") {
            normalized = String(normalized.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        while normalized.hasSuffix(".") {
            normalized = String(normalized.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !normalized.isEmpty else { return nil }

        if normalized.count > maxBaseNameLength {
            normalized = String(normalized.prefix(maxBaseNameLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !normalized.isEmpty else { return nil }
        return "\(normalized).\(format.fileExtension)"
    }

    static func shareCacheDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("AudioWorkbenchExports", isDirectory: true)
    }

    static func pruneOldExports() {
        let dir = shareCacheDirectory()
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-shareTTL)
        for url in files {
            if let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               date < cutoff {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// Encodes `mix` to a clean named file in the temporary export cache, ready for Share Sheet or File Exporter.
    static func exportToCache(
        audioDirectory: URL,
        mix: TimelineMix,
        rawFileName: String,
        format: ExportFormat
    ) throws -> URL {
        guard let safeName = sanitizeFileName(rawFileName, format: format) else {
            throw AudioExportError.invalidFileName
        }
        let dir = shareCacheDirectory()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        pruneOldExports()

        let finalURL = dir.appendingPathComponent(safeName)
        let tempURL = dir.appendingPathComponent("tmp-\(UUID().uuidString).\(format.fileExtension)")
        do {
            try encode(audioDirectory: audioDirectory, mix: mix, destinationURL: tempURL, format: format)
            if FileManager.default.fileExists(atPath: finalURL.path) {
                try FileManager.default.removeItem(at: finalURL)
            }
            try FileManager.default.moveItem(at: tempURL, to: finalURL)
            return finalURL
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }
    }

    /// Native CoreAudio `ExtAudioFile` encoding directly from `PcmMixer` into M4A (AAC), WAV (PCM), or FLAC.
    static func encode(
        audioDirectory: URL,
        mix: TimelineMix,
        destinationURL: URL,
        format: ExportFormat
    ) throws {
        guard !mix.audible.isEmpty else {
            throw AudioExportError.noTracksSelected
        }

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try? FileManager.default.removeItem(at: destinationURL)
        }

        var clientDesc = AudioStreamBasicDescription(
            mSampleRate: Float64(Track.sampleRate),
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(Track.frameBytes),
            mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(Track.frameBytes),
            mChannelsPerFrame: UInt32(Track.channels),
            mBitsPerChannel: 16,
            mReserved: 0
        )

        let fileType: AudioFileTypeID
        var destDesc: AudioStreamBasicDescription
        switch format {
        case .wav:
            fileType = kAudioFileWAVEType
            destDesc = clientDesc
        case .m4a:
            fileType = kAudioFileM4AType
            destDesc = AudioStreamBasicDescription(
                mSampleRate: Float64(Track.sampleRate),
                mFormatID: kAudioFormatMPEG4AAC,
                mFormatFlags: 0,
                mBytesPerPacket: 0,
                mFramesPerPacket: 1024,
                mBytesPerFrame: 0,
                mChannelsPerFrame: UInt32(Track.channels),
                mBitsPerChannel: 0,
                mReserved: 0
            )
        case .flac:
            fileType = kAudioFileFLACType
            destDesc = AudioStreamBasicDescription(
                mSampleRate: Float64(Track.sampleRate),
                mFormatID: kAudioFormatFLAC,
                mFormatFlags: kAppleLosslessFormatFlag_16BitSourceData,
                mBytesPerPacket: 0,
                mFramesPerPacket: 0,
                mBytesPerFrame: 0,
                mChannelsPerFrame: UInt32(Track.channels),
                mBitsPerChannel: 0,
                mReserved: 0
            )
        }

        var extFileRef: ExtAudioFileRef?
        let createStatus = ExtAudioFileCreateWithURL(
            destinationURL as CFURL,
            fileType,
            &destDesc,
            nil,
            AudioFileFlags.eraseFile.rawValue,
            &extFileRef
        )
        guard createStatus == noErr, let extFile = extFileRef else {
            throw AudioExportError.encoderSetupFailed(createStatus)
        }
        defer { ExtAudioFileDispose(extFile) }

        let clientStatus = ExtAudioFileSetProperty(
            extFile,
            kExtAudioFileProperty_ClientDataFormat,
            UInt32(MemoryLayout<AudioStreamBasicDescription>.size),
            &clientDesc
        )
        guard clientStatus == noErr else {
            throw AudioExportError.encoderSetupFailed(clientStatus)
        }

        if format == .m4a {
            var converter: AudioConverterRef?
            var propSize = UInt32(MemoryLayout<AudioConverterRef?>.size)
            if ExtAudioFileGetProperty(extFile, kExtAudioFileProperty_AudioConverter, &propSize, &converter) == noErr,
               let conv = converter {
                var bitRate: UInt32 = 256_000
                _ = AudioConverterSetProperty(
                    conv,
                    kAudioConverterEncodeBitRate,
                    UInt32(MemoryLayout<UInt32>.size),
                    &bitRate
                )
            }
        }

        let mixer = try PcmMixer(audioDirectory: audioDirectory, mix: mix, startFrame: 0)
        defer { mixer.close() }

        var sampleBuffer = [Int16](repeating: 0, count: PcmMixer.blockFrames * Track.channels)
        while true {
            let framesRead = try mixer.readInt16(into: &sampleBuffer, maxFrames: PcmMixer.blockFrames)
            if framesRead <= 0 { break }
            let byteCount = UInt32(framesRead * Track.frameBytes)
            let writeStatus: OSStatus = sampleBuffer.withUnsafeMutableBytes { rawBuf in
                var abl = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: UInt32(Track.channels),
                        mDataByteSize: byteCount,
                        mData: rawBuf.baseAddress
                    )
                )
                return ExtAudioFileWrite(extFile, UInt32(framesRead), &abl)
            }
            guard writeStatus == noErr else {
                throw AudioExportError.encodingFailed(writeStatus)
            }
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: destinationURL.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else {
            throw AudioExportError.emptyOutput
        }
    }
}
