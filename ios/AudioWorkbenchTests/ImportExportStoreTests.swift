import AVFoundation
import XCTest
@testable import AudioWorkbench

final class ImportExportStoreTests: XCTestCase {
    private var rootDir: URL!
    private var store: ProjectStore!

    override func setUpWithError() throws {
        rootDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ImportExportStoreTests-\(UUID().uuidString)", isDirectory: true)
        store = ProjectStore(baseDirectory: rootDir)
        try store.ensureDirectories()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: rootDir)
    }

    // MARK: - Filename Sanitization Exhaustive Cases

    func testSanitizeFileNameEdgeCases() {
        XCTAssertEqual(AudioExporter.sanitizeFileName("My Mix", format: .m4a), "My Mix.m4a")
        XCTAssertEqual(AudioExporter.sanitizeFileName("My Mix.m4a.M4A", format: .m4a), "My Mix.m4a")
        XCTAssertEqual(AudioExporter.sanitizeFileName("Song.wav", format: .flac), "Song.flac")
        XCTAssertEqual(AudioExporter.sanitizeFileName("a/b\\c:d*e?f\"g<h>i|j", format: .wav), "abcdefghij.wav")
        XCTAssertEqual(AudioExporter.sanitizeFileName("  hello   world  ", format: .m4a), "hello world.m4a")
        XCTAssertEqual(AudioExporter.sanitizeFileName("..secret..file..", format: .m4a), "secret.file.m4a")
        XCTAssertEqual(AudioExporter.sanitizeFileName("音軌工坊-2026", format: .flac), "音軌工坊-2026.flac")

        // Over 80 chars gets truncated cleanly
        let longName = String(repeating: "a", count: 120)
        let sanitizedLong = AudioExporter.sanitizeFileName(longName, format: .m4a)
        XCTAssertEqual(sanitizedLong?.count, 80 + 4)

        // Illegal-only / empty returns nil
        XCTAssertNil(AudioExporter.sanitizeFileName(nil, format: .m4a))
        XCTAssertNil(AudioExporter.sanitizeFileName("", format: .m4a))
        XCTAssertNil(AudioExporter.sanitizeFileName("   ", format: .m4a))
        XCTAssertNil(AudioExporter.sanitizeFileName("/\\:*?\"<>|", format: .wav))
        XCTAssertNil(AudioExporter.sanitizeFileName("....", format: .flac))
        XCTAssertNil(AudioExporter.sanitizeFileName(".m4a", format: .m4a))
    }

    // MARK: - Real End-to-End Export & Decode Verification (M4A, WAV, FLAC)

    func testRealAudioExportAndDecodeForAllThreeFormats() throws {
        let track = try writeSamplePcmTrack(name: "MasterTest", seconds: 1.5)
        let mix = TimelineMix(audible: [track], headFrames: 0, duration: track.duration, smartBlend: false)

        for format in ExportFormat.allCases {
            let outURL = rootDir.appendingPathComponent("output.\(format.fileExtension)")
            try AudioExporter.encode(audioDirectory: store.audioDirectory, mix: mix, destinationURL: outURL, format: format)

            XCTAssertTrue(FileManager.default.fileExists(atPath: outURL.path), "Missing output for \(format)")
            let audioFile = try AVAudioFile(forReading: outURL)
            XCTAssertEqual(audioFile.fileFormat.sampleRate, Double(Track.sampleRate), accuracy: 1.0)
            XCTAssertEqual(audioFile.fileFormat.channelCount, 2)
            let actualSeconds = Double(audioFile.length) / audioFile.fileFormat.sampleRate
            XCTAssertEqual(actualSeconds, 1.5, accuracy: 0.12, "Duration mismatch for \(format)")
        }
    }

    func testExportRejectsEmptyTracks() {
        let emptyMix = TimelineMix(audible: [], headFrames: 0, duration: 0, smartBlend: false)
        let outURL = rootDir.appendingPathComponent("empty.m4a")
        XCTAssertThrowsError(try AudioExporter.encode(audioDirectory: store.audioDirectory, mix: emptyMix, destinationURL: outURL, format: .m4a))
    }

    // MARK: - MediaImporter (Audio File, Corrupt File, Silent Video Without Audio)

    func testMediaImporterDecodesGeneratedWavAndM4a() async throws {
        let seed = try writeSamplePcmTrack(name: "Seed", seconds: 1.0)
        let wavURL = rootDir.appendingPathComponent("input.wav")
        try AudioExporter.encode(
            audioDirectory: store.audioDirectory,
            mix: TimelineMix(audible: [seed], headFrames: 0, duration: seed.duration, smartBlend: false),
            destinationURL: wavURL,
            format: .wav
        )

        let imported = try await MediaImporter.importMedia(
            from: wavURL,
            displayName: nil,
            isRecording: false,
            colorIndex: 2,
            store: store
        )
        XCTAssertEqual(imported.name, "input")
        XCTAssertEqual(imported.kind, .audio)
        XCTAssertEqual(imported.sourceFrames, Int64(Track.sampleRate), accuracy: 512)
        XCTAssertFalse(imported.peaks.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.audioFileURL(for: imported.id).path))
    }

    func testMediaImporterRejectsCorruptFileAndSilentVideo() async throws {
        let corruptURL = rootDir.appendingPathComponent("corrupt.mp3")
        try Data("not-real-audio-bytes".utf8).write(to: corruptURL)
        do {
            _ = try await MediaImporter.importMedia(from: corruptURL, displayName: "Bad", isRecording: false, colorIndex: 0, store: store)
            XCTFail("Expected corrupt file to fail")
        } catch let error as MediaImportError {
            XCTAssertTrue(error == .noAudioTrack || error == .unreadableFile)
        }

        // Create a real video-only MP4 with zero audio tracks -> must throw .noAudioTrack
        let silentVideoURL = try createSilentVideo(at: rootDir.appendingPathComponent("silent.mov"))
        do {
            _ = try await MediaImporter.importMedia(from: silentVideoURL, displayName: "Silent", isRecording: false, colorIndex: 0, store: store)
            XCTFail("Expected silent video to throw noAudioTrack")
        } catch let error as MediaImportError {
            XCTAssertEqual(error, .noAudioTrack)
        }
    }

    // MARK: - ProjectStore Atomic Persistence & Orphan Cleanup

    func testProjectStoreRoundTripAndOrphanCleanup() throws {
        let t1 = try writeSamplePcmTrack(name: "One", seconds: 1.0)
        let t2 = try writeSamplePcmTrack(name: "Two", seconds: 2.0)
        let orphanID = UUID()
        let orphanURL = store.audioFileURL(for: orphanID)
        try Data([0, 1, 2, 3]).write(to: orphanURL)

        let snap = ProjectSnapshot(tracks: [t1, t2], headSeconds: 2, tailSeconds: 3, smartBlend: true)
        try store.save(snap)

        let loaded = try store.load()
        XCTAssertEqual(loaded, snap)

        store.pruneOrphanAudioFiles(keeping: Set([t1.id, t2.id]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.audioFileURL(for: t1.id).path))

        // Delete one track's PCM -> store.load safely skips corrupted/missing track
        store.removeAudioFile(for: t2.id)
        let recovered = try store.load()
        XCTAssertEqual(recovered.tracks.map(\.id), [t1.id])
    }

    // MARK: - Helpers

    private func writeSamplePcmTrack(name: String, seconds: Double) throws -> Track {
        let frames = Int64(Double(Track.sampleRate) * seconds)
        let id = UUID()
        let url = store.audioFileURL(for: id)
        var samples = [Int16](repeating: 0, count: Int(frames) * 2)
        for f in 0..<Int(frames) {
            let t = Double(f) / Double(Track.sampleRate)
            let v = Int16(sin(2 * .pi * 440.0 * t) * 14_000).littleEndian
            samples[f * 2] = v
            samples[f * 2 + 1] = v
        }
        try samples.withUnsafeBytes { try Data($0).write(to: url) }
        return try Track(id: id, name: name, kind: .audio, colorIndex: 0, sourceFrames: frames, peakFrames: 256, peaks: [14_000], trimStart: 0, trimEnd: frames, leading: 0, trailing: 0)
    }

    private func createSilentVideo(at url: URL) throws -> URL {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 64,
            AVVideoHeightKey: 64
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: 64,
                kCVPixelBufferHeightKey as String: 64
            ]
        )
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        var pb: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 64, 64, kCVPixelFormatType_32ARGB, nil, &pb)
        if let pixelBuffer = pb {
            for frame in 0..<5 {
                while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.01) }
                adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
            }
        }
        input.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        writer.finishWriting { sem.signal() }
        sem.wait()
        return url
    }
}
