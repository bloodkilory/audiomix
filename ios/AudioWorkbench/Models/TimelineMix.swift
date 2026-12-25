import Foundation

struct TimelineMix: Sendable, Equatable {
    let audible: [Track]
    let headFrames: Int64
    let duration: Int64
    let smartBlend: Bool

    init(audible: [Track], headFrames: Int64, duration: Int64, smartBlend: Bool) {
        self.audible = audible
        self.headFrames = max(0, headFrames)
        self.duration = max(0, duration)
        self.smartBlend = smartBlend
    }

    static func audition(_ track: Track) -> TimelineMix {
        TimelineMix(audible: [track], headFrames: 0, duration: track.duration, smartBlend: false)
    }
}
