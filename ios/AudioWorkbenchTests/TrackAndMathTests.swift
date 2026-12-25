import XCTest
@testable import AudioWorkbench

final class TrackAndMathTests: XCTestCase {

    // MARK: - Track Validation & Range Invariants

    func testTrackValidationRejectsInvalidRanges() {
        XCTAssertThrowsError(try Track(name: "Bad", kind: .audio, colorIndex: 0, sourceFrames: 0, peakFrames: 256, peaks: [100], trimStart: 0, trimEnd: 0, leading: 0, trailing: 0))
        XCTAssertThrowsError(try Track(name: "Bad", kind: .audio, colorIndex: 0, sourceFrames: 44100, peakFrames: 0, peaks: [100], trimStart: 0, trimEnd: 44100, leading: 0, trailing: 0))
        XCTAssertThrowsError(try Track(name: "Bad", kind: .audio, colorIndex: 0, sourceFrames: 44100, peakFrames: 256, peaks: [100], trimStart: -1, trimEnd: 44100, leading: 0, trailing: 0))
        XCTAssertThrowsError(try Track(name: "Bad", kind: .audio, colorIndex: 0, sourceFrames: 44100, peakFrames: 256, peaks: [100], trimStart: 1000, trimEnd: 1000, leading: 0, trailing: 0))
        XCTAssertThrowsError(try Track(name: "Bad", kind: .audio, colorIndex: 0, sourceFrames: 44100, peakFrames: 256, peaks: [100], trimStart: 0, trimEnd: 44101, leading: 0, trailing: 0))
        XCTAssertThrowsError(try Track(name: "Bad", kind: .audio, colorIndex: 0, sourceFrames: 44100, peakFrames: 256, peaks: [100], trimStart: 0, trimEnd: 44100, leading: -5, trailing: 0))
        XCTAssertThrowsError(try Track(name: "Bad", kind: .audio, colorIndex: 0, sourceFrames: 44100, peakFrames: 256, peaks: [100], trimStart: 0, trimEnd: 44100, leading: 0, trailing: -5))
    }

    func testTrackVolumeClampingAndGainCurve() throws {
        let low = try makeTrack(frames: 44100, volume: -50)
        XCTAssertEqual(low.volume, 0)
        XCTAssertEqual(low.gain, 0)

        let mid = try makeTrack(frames: 44100, volume: 100)
        XCTAssertEqual(mid.volume, 100)
        XCTAssertEqual(mid.gain, 1.0, accuracy: 1e-6)

        let high = try makeTrack(frames: 44100, volume: 350)
        XCTAssertEqual(high.volume, 200)
        XCTAssertEqual(high.gain, 2.0, accuracy: 1e-6)

        // Monotonic perceptual curve from 0% to 200%
        var prev: Float = -1
        for v in 0...200 {
            let g = Track.gainFor(v)
            XCTAssertGreaterThan(g, prev)
            prev = g
        }
        XCTAssertTrue(Track.volumeLabel(0).hasPrefix("0%"))
        XCTAssertEqual(Track.volumeLabel(100), "100% (0.0 dB)")
        XCTAssertTrue(Track.volumeLabel(200).contains("+6.0 dB"))
        XCTAssertTrue(Track.volumeLabel(50).contains("-"))
    }

    // MARK: - Timecode Formatting & Parsing Exhaustive Cases

    func testTimecodeAndSecondsFormatting() {
        XCTAssertEqual(Track.timecode(0), "00:00.000")
        XCTAssertEqual(Track.timecode(44_100), "00:01.000")
        XCTAssertEqual(Track.timecode(44_100 * 65 + 22_050), "01:05.500")
        XCTAssertEqual(Track.timecode(44_100 * 3661), "1:01:01.000")
        XCTAssertEqual(Track.seconds(44_100 * 12 + 4410), "12.100")
        XCTAssertEqual(Track.millis(0), 0)
        XCTAssertEqual(Track.millis(44_100), 1000)
        XCTAssertEqual(Track.millis(-100), 0)
    }

    func testParseFramesValidCases() throws {
        XCTAssertEqual(try Track.parseFrames("0"), 0)
        XCTAssertEqual(try Track.parseFrames("1"), 44_100)
        XCTAssertEqual(try Track.parseFrames("1.5"), 66_150)
        XCTAssertEqual(try Track.parseFrames(".25"), 11_025)
        XCTAssertEqual(try Track.parseFrames("2."), 88_200)
        XCTAssertEqual(try Track.parseFrames("1:05.500"), 44_100 * 65 + 22_050)
        XCTAssertEqual(try Track.parseFrames("1:01:01.000"), 44_100 * 3661)
        // Full-width CJK punctuation & comma decimal
        XCTAssertEqual(try Track.parseFrames("01：02。500"), 44_100 * 62 + 22_050)
        XCTAssertEqual(try Track.parseFrames("3,5"), 44_100 * 3 + 22_050)
    }

    func testParseFramesRejectsInvalidCases() {
        let invalidInputs = [
            "", "   ", "-1", "-0.5", "1.2345", "abc", "1:60", "1:60.0",
            "1:2:3:4", "1:60:00", ":30", "1::2", ".", "1..2", "999999999999999999"
        ]
        for bad in invalidInputs {
            XCTAssertThrowsError(try Track.parseFrames(bad), "Should reject '\(bad)'")
        }
    }

    // MARK: - TrackEditMath Exhaustive Clamping & Boundary Cases

    func testCanSlideBodyLocksFullLaneTrack() throws {
        let sr = Int64(Track.sampleRate)
        let full = try makeTrack(frames: sr * 10)
        XCTAssertFalse(TrackEditMath.canSlideBody(full, trackLaneFrames: sr * 10))

        let shorter = try makeTrack(frames: sr * 5)
        XCTAssertTrue(TrackEditMath.canSlideBody(shorter, trackLaneFrames: sr * 10))

        let shifted = try makeTrack(frames: sr * 10, leading: sr * 2)
        XCTAssertTrue(TrackEditMath.canSlideBody(shifted, trackLaneFrames: sr * 10))
    }

    func testDragLeftPreservesMinClipAndClampsAtZero() throws {
        let sr = Int64(Track.sampleRate)
        let track = try makeTrack(frames: sr * 10, trimStart: sr * 2, trimEnd: sr * 6, leading: sr * 2)
        let lane = sr * 10

        // Pull left past zero -> clamps at leading = 0, trimStart = 0
        let expanded = TrackEditMath.dragLeft(track, rawDelta: -sr * 5, trackLaneFrames: lane)
        XCTAssertEqual(expanded.trimStart, 0)
        XCTAssertEqual(expanded.leading, 0)
        XCTAssertEqual(expanded.trimEnd, sr * 6)

        // Push right past trimEnd -> clamps at 100ms minimum clip
        let squeezed = TrackEditMath.dragLeft(track, rawDelta: sr * 10, trackLaneFrames: lane)
        XCTAssertEqual(squeezed.clipFrames, TrackEditMath.minClipFrames)
        XCTAssertEqual(squeezed.trimEnd, sr * 6)
    }

    func testDragRightPreservesMinClipSourceAndLaneBounds() throws {
        let sr = Int64(Track.sampleRate)
        let track = try makeTrack(frames: sr * 10, trimStart: sr * 1, trimEnd: sr * 5, leading: sr * 2, trailing: sr * 2)
        let lane = sr * 8

        // Push left past start -> clamps at 100ms min clip
        let squeezed = TrackEditMath.dragRight(track, rawDelta: -sr * 10, trackLaneFrames: lane)
        XCTAssertEqual(squeezed.clipFrames, TrackEditMath.minClipFrames)
        XCTAssertEqual(squeezed.trimStart, sr * 1)

        // Push right past lane end -> clamps audioEnd to lane and shrinks overflow trailing
        let expanded = TrackEditMath.dragRight(track, rawDelta: sr * 20, trackLaneFrames: lane)
        XCTAssertEqual(expanded.audioEnd, lane)
        XCTAssertEqual(expanded.trailing, 0)
        XCTAssertLessThanOrEqual(expanded.trimEnd, track.sourceFrames)
    }

    func testDragBodyClampsInsideLaneAndHandlesShortClipsUnder100ms() throws {
        let sr = Int64(Track.sampleRate)
        let track = try makeTrack(frames: sr * 4, leading: sr * 2, trailing: sr * 2)
        let lane = sr * 10

        let farLeft = TrackEditMath.dragBody(track, rawDelta: -sr * 10, trackLaneFrames: lane)
        XCTAssertEqual(farLeft.leading, 0)

        let farRight = TrackEditMath.dragBody(track, rawDelta: sr * 20, trackLaneFrames: lane)
        XCTAssertEqual(farRight.leading, sr * 6)
        XCTAssertEqual(farRight.audioEnd, lane)
        XCTAssertEqual(farRight.trailing, 0)

        // Ultra-short track (< 100ms) never crashes or violates trimEnd > trimStart
        let tiny = try makeTrack(frames: 500)
        XCTAssertEqual(TrackEditMath.minClipFrames(for: tiny), 500)
        let tinyRight = TrackEditMath.dragRight(tiny, rawDelta: -400, trackLaneFrames: 500)
        XCTAssertEqual(tinyRight.clipFrames, 500)
    }

    func testClampEditStartAndEnd() throws {
        let sr = Int64(Track.sampleRate)
        let track = try makeTrack(frames: sr * 5)
        XCTAssertEqual(TrackEditMath.clampEditStart(requested: -100, currentEnd: sr * 3, track: track), 0)
        XCTAssertEqual(TrackEditMath.clampEditStart(requested: sr * 3, currentEnd: sr * 3, track: track), sr * 3 - TrackEditMath.minClipFrames)
        XCTAssertEqual(TrackEditMath.clampEditEnd(requested: 0, currentStart: sr * 2, track: track), sr * 2 + TrackEditMath.minClipFrames)
        XCTAssertEqual(TrackEditMath.clampEditEnd(requested: sr * 99, currentStart: sr * 2, track: track), sr * 5)
    }

    private func makeTrack(
        frames: Int64,
        trimStart: Int64 = 0,
        trimEnd: Int64? = nil,
        leading: Int64 = 0,
        trailing: Int64 = 0,
        volume: Int = 100
    ) throws -> Track {
        try Track(
            name: "Test",
            kind: .audio,
            colorIndex: 0,
            sourceFrames: frames,
            peakFrames: 256,
            peaks: [1000, 2000],
            trimStart: trimStart,
            trimEnd: trimEnd ?? frames,
            leading: leading,
            trailing: trailing,
            included: true,
            volume: volume,
            role: .auto
        )
    }
}
