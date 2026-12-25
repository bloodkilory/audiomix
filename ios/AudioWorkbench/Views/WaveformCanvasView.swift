import SwiftUI
import UIKit

/// Interactive anchored waveform renderer supporting both:
/// 1. Timeline mode (non-destructive trim handles with grayed ghost preview + body slide + global silence zones + playhead)
/// 2. Precision Edit mode (full-source waveform with left/right trim handles)
struct WaveformCanvasView: View {
    enum Mode {
        case timeline(
            timelineFrames: Int64,
            projectHead: Int64,
            projectTail: Int64,
            playheadFrame: Int64,
            showPlayhead: Bool,
            isEnabled: Bool,
            onBeginInteraction: () -> Void,
            onPreview: (Track?, Bool) -> Void,
            onCommit: (Track) -> Void,
            onTap: () -> Void,
            onLongPress: () -> Void
        )
        case precisionEdit(
            trimStart: Int64,
            trimEnd: Int64,
            onRangeChanged: (Int64, Int64) -> Void
        )
    }

    let track: Track
    let mode: Mode

    private enum DragHit {
        case none, left, body, right
    }

    @Environment(\.isSeniorModeEnabled) private var isSeniorModeEnabled
    @State private var dragHit: DragHit = .none
    @State private var dragStartTrack: Track?
    @State private var draftTrack: Track?
    @State private var precisionStartOrigin: Int64 = 0
    @State private var precisionEndOrigin: Int64 = 0
    @State private var hitBoundaryHaptic = false
    @State private var ignoredVerticalDrag = false

    private let horizontalInset: CGFloat = 14
    private var handleHitWidth: CGFloat { isSeniorModeEnabled ? 44 : 34 }

    private var trackColor: Color {
        Theme.trackColor(for: track.colorIndex)
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let leftEdge = horizontalInset
            let rightEdge = max(leftEdge + 1, size.width - horizontalInset)
            let innerWidth = rightEdge - leftEdge

            Canvas { context, canvasSize in
                drawBackground(context: &context, size: canvasSize)
                switch mode {
                case .timeline(let timelineFrames, let head, let tail, let playhead, let showHead, _, _, _, _, _, _):
                    drawTimeline(
                        context: &context,
                        size: canvasSize,
                        left: leftEdge,
                        right: rightEdge,
                        timelineFrames: max(1, timelineFrames),
                        projectHead: max(0, head),
                        projectTail: max(0, tail),
                        playhead: playhead,
                        showPlayhead: showHead
                    )
                case .precisionEdit(let trimStart, let trimEnd, _):
                    drawGrid(context: &context, size: canvasSize, left: leftEdge, right: rightEdge)
                    drawPrecisionEdit(
                        context: &context,
                        size: canvasSize,
                        left: leftEdge,
                        right: rightEdge,
                        trimStart: trimStart,
                        trimEnd: trimEnd
                    )
                }
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(leftEdge: leftEdge, innerWidth: innerWidth))
            .simultaneousGesture(tapGestureIfTimeline())
            .simultaneousGesture(longPressGestureIfTimeline())
        }
        // Audio timeline progression is always left-to-right even in RTL locales (Apple HIG audio convention).
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        let dur = Track.timecode(track.clipFrames)
        return "\(track.name), \(dur)"
    }

    // MARK: - Gestures

    private func tapGestureIfTimeline() -> some Gesture {
        TapGesture().onEnded {
            if case .timeline(_, _, _, _, _, let isEnabled, _, _, _, let onTap, _) = mode,
               isEnabled, dragHit == .none {
                onTap()
            }
        }
    }

    private func longPressGestureIfTimeline() -> some Gesture {
        LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            if case .timeline(_, _, _, _, _, let isEnabled, _, _, _, _, let onLongPress) = mode,
               isEnabled, dragHit == .none {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onLongPress()
            }
        }
    }

    private func dragGesture(leftEdge: CGFloat, innerWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                switch mode {
                case .timeline(let timelineFrames, let head, let tail, _, _, let isEnabled, let onBegin, let onPreview, _, _, _):
                    guard isEnabled else { return }
                    let total = max(1, timelineFrames)
                    let laneFrames = TrackEditMath.trackLaneFrames(timelineFrames: total, projectHead: head, projectTail: tail)

                    if dragHit == .none {
                        if ignoredVerticalDrag { return }
                        if abs(value.translation.height) > abs(value.translation.width) * 1.15 {
                            ignoredVerticalDrag = true
                            return
                        }
                        let startX = xPosition(frame: head + track.leading, totalFrames: total, left: leftEdge, width: innerWidth)
                        let endX = xPosition(frame: head + track.audioEnd, totalFrames: total, left: leftEdge, width: innerWidth)
                        let x0 = value.startLocation.x
                        let chosen = resolveTimelineHit(
                            x: x0,
                            startX: startX,
                            endX: endX,
                            canSlide: TrackEditMath.canSlideBody(track, trackLaneFrames: laneFrames)
                        )
                        guard chosen != .none else { return }
                        dragHit = chosen
                        dragStartTrack = track
                        draftTrack = track
                        hitBoundaryHaptic = false
                        onBegin()
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }

                    guard let base = dragStartTrack else { return }
                    let dx = value.translation.width
                    let rawDelta = Int64((Double(dx) / Double(max(1, innerWidth)) * Double(total)).rounded())
                    let updated: Track
                    switch dragHit {
                    case .left:
                        updated = TrackEditMath.dragLeft(base, rawDelta: rawDelta, trackLaneFrames: laneFrames)
                    case .right:
                        updated = TrackEditMath.dragRight(base, rawDelta: rawDelta, trackLaneFrames: laneFrames)
                    case .body:
                        updated = TrackEditMath.dragBody(base, rawDelta: rawDelta, trackLaneFrames: laneFrames)
                    case .none:
                        return
                    }

                    // Haptic tick when hitting boundary clamp
                    let hitBound: Bool = {
                        switch dragHit {
                        case .left:
                            return updated.trimStart == 0 || updated.leading == 0 || updated.clipFrames == TrackEditMath.minClipFrames(for: base)
                        case .right:
                            return updated.trimEnd == base.sourceFrames || updated.audioEnd == laneFrames || updated.clipFrames == TrackEditMath.minClipFrames(for: base)
                        case .body:
                            return updated.leading == 0 || updated.audioEnd == laneFrames
                        case .none:
                            return false
                        }
                    }()
                    if hitBound && !hitBoundaryHaptic {
                        hitBoundaryHaptic = true
                        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.65)
                    } else if !hitBound {
                        hitBoundaryHaptic = false
                    }

                    draftTrack = updated
                    onPreview(updated, dragHit == .left || dragHit == .right)

                case .precisionEdit(let trimStart, let trimEnd, let onRangeChanged):
                    let total = max(1, track.sourceFrames)
                    if dragHit == .none {
                        let startX = xPosition(frame: trimStart, totalFrames: total, left: leftEdge, width: innerWidth)
                        let endX = xPosition(frame: trimEnd, totalFrames: total, left: leftEdge, width: innerWidth)
                        let distLeft = abs(value.startLocation.x - startX)
                        let distRight = abs(value.startLocation.x - endX)
                        if distLeft <= distRight {
                            dragHit = .left
                        } else {
                            dragHit = .right
                        }
                        precisionStartOrigin = trimStart
                        precisionEndOrigin = trimEnd
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    let dx = value.translation.width
                    let delta = Int64((Double(dx) / Double(max(1, innerWidth)) * Double(total)).rounded())
                    if dragHit == .left {
                        let nextStart = TrackEditMath.clampEditStart(requested: precisionStartOrigin + delta, currentEnd: precisionEndOrigin, track: track)
                        onRangeChanged(nextStart, precisionEndOrigin)
                    } else if dragHit == .right {
                        let nextEnd = TrackEditMath.clampEditEnd(requested: precisionEndOrigin + delta, currentStart: precisionStartOrigin, track: track)
                        onRangeChanged(precisionStartOrigin, nextEnd)
                    }
                }
            }
            .onEnded { _ in
                ignoredVerticalDrag = false
                switch mode {
                case .timeline(_, _, _, _, _, _, _, let onPreview, let onCommit, _, _):
                    if dragHit != .none, let final = draftTrack {
                        let changed = final != dragStartTrack
                        dragHit = .none
                        dragStartTrack = nil
                        draftTrack = nil
                        onPreview(nil, false)
                        if changed {
                            onCommit(final)
                        }
                    } else {
                        dragHit = .none
                        dragStartTrack = nil
                        draftTrack = nil
                        onPreview(nil, false)
                    }
                case .precisionEdit:
                    dragHit = .none
                }
            }
    }

    private func resolveTimelineHit(x: CGFloat, startX: CGFloat, endX: CGFloat, canSlide: Bool) -> DragHit {
        let halfHit = handleHitWidth * 0.5
        let nearLeft = abs(x - startX) <= halfHit
        let nearRight = abs(x - endX) <= halfHit
        if nearLeft && nearRight {
            return abs(x - startX) <= abs(x - endX) ? .left : .right
        }
        if nearLeft { return .left }
        if nearRight { return .right }
        if x >= startX && x <= endX && canSlide {
            return .body
        }
        return .none
    }

    // MARK: - Canvas Drawing

    private func drawBackground(context: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        context.fill(shape.path(in: rect), with: .color(Theme.waveformWell))
        let isDragging = dragHit != .none
        let strokeColor = isDragging ? trackColor.opacity(0.65) : Theme.border.opacity(0.85)
        context.stroke(shape.path(in: rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(strokeColor), lineWidth: 1)
    }

    private func drawGrid(context: inout GraphicsContext, size: CGSize, left: CGFloat, right: CGFloat) {
        let step = (right - left) / 4.0
        for i in 0...4 {
            let x = left + CGFloat(i) * step
            var path = Path()
            path.move(to: CGPoint(x: x, y: 6))
            path.addLine(to: CGPoint(x: x, y: size.height - 6))
            context.stroke(path, with: .color(Theme.border.opacity(0.45)), lineWidth: 0.75)
        }
    }

    private func drawTimeline(
        context: inout GraphicsContext,
        size: CGSize,
        left: CGFloat,
        right: CGFloat,
        timelineFrames: Int64,
        projectHead: Int64,
        projectTail: Int64,
        playhead: Int64,
        showPlayhead: Bool
    ) {
        let width = right - left
        let laneFrames = TrackEditMath.trackLaneFrames(timelineFrames: timelineFrames, projectHead: projectHead, projectTail: projectTail)
        let laneLeft = xPosition(frame: projectHead, totalFrames: timelineFrames, left: left, width: width)
        let laneRight = xPosition(frame: projectHead + laneFrames, totalFrames: timelineFrames, left: left, width: width)

        if projectHead > 0 && laneLeft > left + 1 {
            drawSilenceZone(context: &context, fromX: left, toX: laneLeft, height: size.height, boundaryOnRight: true)
        }
        if projectTail > 0 && laneRight < right - 1 {
            drawSilenceZone(context: &context, fromX: laneRight, toX: right, height: size.height, boundaryOnRight: false)
        }

        drawGrid(context: &context, size: size, left: left, right: right)

        let active = draftTrack ?? track
        let sourceOrigin = active.leading - active.trimStart
        let sourceStartX = xPosition(frame: projectHead + sourceOrigin, totalFrames: timelineFrames, left: left, width: width)
        let sourceEndX = xPosition(frame: projectHead + sourceOrigin + track.sourceFrames, totalFrames: timelineFrames, left: left, width: width)
        let startX = xPosition(frame: projectHead + active.leading, totalFrames: timelineFrames, left: left, width: width)
        let endX = xPosition(frame: projectHead + active.audioEnd, totalFrames: timelineFrames, left: left, width: width)

        let trimming = dragHit == .left || dragHit == .right
        let dragging = dragHit != .none

        // Non-destructive grayed-out ghost preview during trim
        if trimming {
            let origStartX = xPosition(frame: projectHead + track.leading, totalFrames: timelineFrames, left: left, width: width)
            let origEndX = xPosition(frame: projectHead + track.audioEnd, totalFrames: timelineFrames, left: left, width: width)
            let ghostLeft = max(laneLeft, min(sourceStartX, min(origStartX, startX)))
            let ghostRight = min(laneRight, max(sourceEndX, max(origEndX, endX)))
            if ghostRight - ghostLeft > 1 {
                let ghostRect = CGRect(x: ghostLeft, y: 5, width: ghostRight - ghostLeft, height: size.height - 10)
                let ghostPath = RoundedRectangle(cornerRadius: 6, style: .continuous).path(in: ghostRect)
                context.fill(ghostPath, with: .color(Theme.trimGhost.opacity(0.16)))
                context.stroke(ghostPath, with: .color(Theme.trimGhost.opacity(0.45)), lineWidth: 0.8)

                var clipped = context
                clipped.clip(to: Path(CGRect(x: ghostLeft, y: 0, width: ghostRight - ghostLeft, height: size.height)))
                drawAnchoredBars(
                    context: &clipped,
                    sourceStartX: sourceStartX,
                    sourceEndX: sourceEndX,
                    visibleStart: ghostLeft,
                    visibleEnd: ghostRight,
                    height: size.height,
                    color: Theme.trimGhost.opacity(0.75)
                )
            }
        }

        // Active kept clip window
        let visibleStart = max(laneLeft, startX)
        let visibleEnd = min(laneRight, endX)
        let barColor = track.included ? trackColor : trackColor.opacity(0.55)
        if visibleEnd - visibleStart > 0.5 {
            let clipRect = CGRect(x: visibleStart, y: 5, width: visibleEnd - visibleStart, height: size.height - 10)
            if trimming {
                context.fill(Path(clipRect), with: .color(Theme.waveformWell))
            }
            let fillOpacity: Double = track.included ? (dragging ? 0.28 : 0.19) : (dragging ? 0.18 : 0.09)
            context.fill(
                RoundedRectangle(cornerRadius: 6, style: .continuous).path(in: clipRect),
                with: .color(trackColor.opacity(fillOpacity))
            )

            var clipped = context
            clipped.clip(to: Path(CGRect(x: visibleStart, y: 0, width: visibleEnd - visibleStart, height: size.height)))
            drawAnchoredBars(
                context: &clipped,
                sourceStartX: sourceStartX,
                sourceEndX: sourceEndX,
                visibleStart: visibleStart,
                visibleEnd: visibleEnd,
                height: size.height,
                color: barColor
            )

            if dragging {
                context.fill(Path(CGRect(x: visibleStart, y: 5, width: visibleEnd - visibleStart, height: 1.8)), with: .color(trackColor))
                context.fill(Path(CGRect(x: visibleStart, y: size.height - 6.8, width: visibleEnd - visibleStart, height: 1.8)), with: .color(trackColor))
            }
        }

        // Trim handles
        drawHandle(context: &context, x: startX, height: size.height, active: dragHit == .left, compact: (endX - startX) < 28, isLeft: true)
        drawHandle(context: &context, x: endX, height: size.height, active: dragHit == .right, compact: (endX - startX) < 28, isLeft: false)

        // Playhead
        if showPlayhead {
            let px = xPosition(frame: min(timelineFrames, playhead), totalFrames: timelineFrames, left: left, width: width)
            var glow = Path()
            glow.move(to: CGPoint(x: px, y: 3))
            glow.addLine(to: CGPoint(x: px, y: size.height - 3))
            context.stroke(glow, with: .color(Theme.accent.opacity(0.4)), lineWidth: 3.2)
            context.stroke(glow, with: .color(Theme.inkPrimary), lineWidth: 1.25)
        }
    }

    private func drawPrecisionEdit(
        context: inout GraphicsContext,
        size: CGSize,
        left: CGFloat,
        right: CGFloat,
        trimStart: Int64,
        trimEnd: Int64
    ) {
        let width = right - left
        let total = max(1, track.sourceFrames)
        let startX = xPosition(frame: trimStart, totalFrames: total, left: left, width: width)
        let endX = xPosition(frame: trimEnd, totalFrames: total, left: left, width: width)

        // Full source ghost bars
        drawAnchoredBars(
            context: &context,
            sourceStartX: left,
            sourceEndX: right,
            visibleStart: left,
            visibleEnd: right,
            height: size.height,
            color: Theme.trimGhost.opacity(0.45)
        )

        // Selected kept window
        if endX - startX > 0.5 {
            let rect = CGRect(x: startX, y: 5, width: endX - startX, height: size.height - 10)
            context.fill(Path(rect), with: .color(Theme.waveformWell))
            context.fill(RoundedRectangle(cornerRadius: 6, style: .continuous).path(in: rect), with: .color(trackColor.opacity(0.22)))
            var clipped = context
            clipped.clip(to: Path(CGRect(x: startX, y: 0, width: endX - startX, height: size.height)))
            drawAnchoredBars(
                context: &clipped,
                sourceStartX: left,
                sourceEndX: right,
                visibleStart: startX,
                visibleEnd: endX,
                height: size.height,
                color: trackColor
            )
            context.fill(Path(CGRect(x: startX, y: 5, width: endX - startX, height: 1.8)), with: .color(trackColor))
            context.fill(Path(CGRect(x: startX, y: size.height - 6.8, width: endX - startX, height: 1.8)), with: .color(trackColor))
        }

        drawHandle(context: &context, x: startX, height: size.height, active: dragHit == .left, compact: false, isLeft: true)
        drawHandle(context: &context, x: endX, height: size.height, active: dragHit == .right, compact: false, isLeft: false)
    }

    private func drawSilenceZone(context: inout GraphicsContext, fromX: CGFloat, toX: CGFloat, height: CGFloat, boundaryOnRight: Bool) {
        let rect = CGRect(x: fromX, y: 5, width: max(0, toX - fromX), height: height - 10)
        context.fill(RoundedRectangle(cornerRadius: 4, style: .continuous).path(in: rect), with: .color(Theme.silenceZone.opacity(0.65)))
        let bx = boundaryOnRight ? toX : fromX
        var line = Path()
        line.move(to: CGPoint(x: bx, y: 5))
        line.addLine(to: CGPoint(x: bx, y: height - 5))
        context.stroke(line, with: .color(Theme.inkTertiary.opacity(0.65)), lineWidth: 1)
    }

    private func drawAnchoredBars(
        context: inout GraphicsContext,
        sourceStartX: CGFloat,
        sourceEndX: CGFloat,
        visibleStart: CGFloat,
        visibleEnd: CGFloat,
        height: CGFloat,
        color: Color
    ) {
        let totalSourceWidth = sourceEndX - sourceStartX
        guard totalSourceWidth > 0.5, !track.peaks.isEmpty else { return }

        let pitch: CGFloat = 3.5
        let barWidth: CGFloat = 2.0
        let firstIdx = max(0, Int(floor((visibleStart - sourceStartX) / pitch)))
        let lastIdx = Int(ceil((visibleEnd - sourceStartX) / pitch))
        let midY = height * 0.5
        let maxHalfH = max(4, (height - 16) * 0.5)
        let peakCount = track.peaks.count

        var path = Path()
        for idx in firstIdx...max(firstIdx, lastIdx) {
            let x = sourceStartX + CGFloat(idx) * pitch
            if x + barWidth < visibleStart || x > visibleEnd { continue }
            let ratio = Double(x - sourceStartX) / Double(totalSourceWidth)
            guard ratio >= 0 && ratio <= 1 else { continue }
            let pIndex = min(peakCount - 1, max(0, Int(ratio * Double(peakCount - 1))))
            let rawPeak = Double(track.peaks[pIndex]) / 32767.0
            let shaped = pow(max(0.04, min(1.0, rawPeak)), 0.72)
            let halfH = max(2.0, CGFloat(shaped) * maxHalfH)
            let rect = CGRect(x: x, y: midY - halfH, width: barWidth, height: halfH * 2)
            path.addRoundedRect(in: rect, cornerSize: CGSize(width: 1, height: 1))
        }
        context.fill(path, with: .color(color))
    }

    private func drawHandle(context: inout GraphicsContext, x: CGFloat, height: CGFloat, active: Bool, compact: Bool, isLeft: Bool) {
        let fill: Color = active ? Theme.inkPrimary : trackColor
        if compact {
            let rx = isLeft ? x - 5 : x - 1.5
            let rect = CGRect(x: rx, y: 4, width: 6.5, height: 15)
            context.fill(RoundedRectangle(cornerRadius: 3, style: .continuous).path(in: rect), with: .color(fill))
            return
        }
        let barRect = CGRect(x: x - 3.2, y: 4, width: 6.4, height: height - 8)
        context.fill(RoundedRectangle(cornerRadius: 3.2, style: .continuous).path(in: barRect), with: .color(fill))
        // Subtle center grip dot
        let grip = CGRect(x: x - 1.0, y: height * 0.5 - 5, width: 2.0, height: 10)
        context.fill(Capsule().path(in: grip), with: .color(active ? Theme.canvas : Color.white.opacity(0.85)))
    }

    private func xPosition(frame: Int64, totalFrames: Int64, left: CGFloat, width: CGFloat) -> CGFloat {
        let ratio = Double(frame) / Double(max(1, totalFrames))
        return left + CGFloat(ratio) * width
    }
}
