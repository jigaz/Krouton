import AudioKit
import SwiftUI

// MARK: - MontageCanvasArea

struct MontageCanvasArea: View {
    let snapshot: MontageCanvasSnapshot
    let palette: MontagePalette
    let trackNumber: Int
    let outgoingTitle: String
    let incomingTitle: String
    var outgoingBPM: Double? = nil
    var incomingBPM: Double? = nil
    @Binding var rubberBandSpan: Double?
    let onPreview: (TrackTransitionSpec) -> Void
    let onCommit: (TrackTransitionSpec) -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @State private var auditioner = MontageAudioAuditioner.shared
    @State private var hoverPoint: CGPoint?
    @State private var activeTarget: MontageDragTarget?
    @State private var hoveredHiddenHandle: MontageDragTarget?

    var body: some View {
        GeometryReader { proxy in
            let geometry = MontageCanvasGeometry(
                size: proxy.size,
                spec: snapshot.spec,
                horizontalZoom: snapshot.horizontalZoom,
                rubberBandSpan: rubberBandSpan
            )
            ZStack(alignment: .topLeading) {
                MontageWaveformCanvas(snapshot: snapshot, geometry: geometry, palette: palette)
                    .equatable()

                MontageHandleOverlay(
                    snapshot: snapshot,
                    geometry: geometry,
                    palette: palette,
                    trackNumber: trackNumber,
                    outgoingTitle: outgoingTitle,
                    incomingTitle: incomingTitle,
                    outgoingBPM: outgoingBPM,
                    incomingBPM: incomingBPM,
                    hoverPoint: hoverPoint,
                    activeTarget: activeTarget,
                    hoveredHiddenHandle: hoveredHiddenHandle,
                    playheadProgress: auditioner.isPlaying ? auditioner.playheadProgress : nil
                )
            }
            .modifier(MontageDragModifier(
                spec: snapshot.spec,
                hoverPoint: $hoverPoint,
                activeTarget: $activeTarget,
                hoveredHiddenHandle: $hoveredHiddenHandle,
                geometry: geometry,
                rubberBandSpan: $rubberBandSpan,
                onPreview: onPreview
            ) { _, new in
                onCommit(new)
            })
        }
        .background(Color(red: 0.05, green: 0.06, blue: 0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(contrast == .increased ? Color.white : Color.white.opacity(0.18), lineWidth: 1)
        )
    }
}

// MARK: - MontageHandleOverlay (Bezier Diamond Curve Nodes & BPM Track Badges)

private struct MontageHandleOverlay: View {
    let snapshot: MontageCanvasSnapshot
    let geometry: MontageCanvasGeometry
    let palette: MontagePalette
    let trackNumber: Int
    let outgoingTitle: String
    let incomingTitle: String
    let outgoingBPM: Double?
    let incomingBPM: Double?
    let hoverPoint: CGPoint?
    let activeTarget: MontageDragTarget?
    let hoveredHiddenHandle: MontageDragTarget?
    let playheadProgress: Double?

    private var spec: TrackTransitionSpec { snapshot.spec }
    private var topY: CGFloat { MontageCanvasGeometry.rulerHeight }

    private var outgoingBadgeText: String {
        if let bpm = outgoingBPM {
            return String(format: KroutonL10n.tr("OUT: %02d %@ • %.0f BPM"), trackNumber, outgoingTitle, bpm)
        }
        return String(format: KroutonL10n.tr("OUT: %02d %@"), trackNumber, outgoingTitle)
    }

    private var incomingBadgeText: String {
        if let bpm = incomingBPM {
            return String(format: KroutonL10n.tr("IN: %02d %@ • %.0f BPM"), trackNumber + 1, incomingTitle, bpm)
        }
        return String(format: KroutonL10n.tr("IN: %02d %@"), trackNumber + 1, incomingTitle)
    }

    var body: some View {
        let h = geometry.size.height
        let zoneX0 = geometry.zoneX0
        let zoneX1 = geometry.zoneX1
        let index01X = geometry.index01X
        let isRubberBanding = (geometry.rubberBandSpan != nil)

        ZStack(alignment: .topLeading) {
            HStack(spacing: 5) {
                Circle().fill(palette.outgoing).frame(width: 6, height: 6)
                Text(verbatim: outgoingBadgeText)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
            }
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(Color.black.opacity(0.68))
            .clipShape(Capsule())
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: snapshot.superimposed ? .bottomLeading : .topLeading)
            .padding(.leading, 42)
            .padding(.top, snapshot.superimposed ? 0 : topY + 28)
            .padding(.bottom, snapshot.superimposed ? 6 : 0)

            HStack(spacing: 5) {
                Circle().fill(palette.incoming).frame(width: 6, height: 6)
                Text(verbatim: incomingBadgeText)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
            }
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(Color.black.opacity(0.68))
            .clipShape(Capsule())
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, 8).padding(.bottom, 6)

            // Red Book INDEX 01 Marker
            Path { path in
                path.move(to: CGPoint(x: index01X, y: 0))
                path.addLine(to: CGPoint(x: index01X, y: h))
            }
            .stroke(Color.orange, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))

            let idx01Sec = snapshot.mode == .crossfade ? (spec.overlapSeconds * spec.index01Ratio) : (snapshot.mode == .gap ? spec.pregapSeconds : 0)
            HStack(spacing: 3) {
                Text(verbatim: String(format: "INDEX 01 • %02d • %@", trackNumber + 1, formatMMSSFF(idx01Sec)))
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                Image(systemName: "play.fill").font(.system(size: 9))
            }
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Color.orange)
            .foregroundStyle(.black)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .position(x: min(geometry.size.width - 75, max(75, index01X)), y: 11)

            // Track-Aware Red Book Sub-Index Markers (INDEX 02..99)
            ForEach(geometry.subIndexDescriptors) { desc in
                let flagColor = desc.isIncomingTrack ? palette.incoming : palette.outgoing
                let owningTrackNum = desc.isIncomingTrack ? (trackNumber + 1) : trackNumber
                Path { path in
                    path.move(to: CGPoint(x: desc.x, y: 0))
                    path.addLine(to: CGPoint(x: desc.x, y: h))
                }
                .stroke(flagColor.opacity(0.90), style: StrokeStyle(lineWidth: 1.3, dash: [3, 3]))

                Text(verbatim: String(format: "%02d • IDX %02d", owningTrackNum, desc.redBookIndexNumber))
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                    .background(flagColor)
                    .foregroundStyle(.black)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .position(x: min(geometry.size.width - 38, max(38, desc.x)), y: 11)
            }

            if snapshot.mode == .crossfade {
                railBadge(number: 1, color: palette.outgoing, seconds: 0)
                    .position(x: zoneX0, y: topY + 13)
                railBadge(number: 2, color: palette.incoming, seconds: spec.overlapSeconds)
                    .position(x: zoneX1, y: topY + 13)

                // Track-colored Start (1) and End (2) Pull Handles for dragging rails
                startEndPullHandle(color: palette.outgoing).position(x: zoneX0, y: topY + (h - topY) * 0.25)
                startEndPullHandle(color: palette.incoming).position(x: zoneX1, y: topY + (h - topY) * 0.75)

                if isRubberBanding {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.left.and.right")
                        Text(verbatim: String(format: "X-FADE %.2fs • %df", spec.overlapSeconds, spec.overlapRedBookFrames))
                    }
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.orange)
                    .foregroundStyle(.black)
                    .clipShape(Capsule())
                    .position(x: geometry.centerHandle.x, y: topY + 16)
                }

                // Ghost Bezier Diamonds when hovering in the vicinity of any unspawned 1/4 or 3/4 handle
                if hoveredHiddenHandle == .fadeOutQuarterHandle, geometry.fadeOutQuarterHandle == nil {
                    ghostBezierDiamond(color: palette.outgoing).position(geometry.fadeOutQuarterAnchor)
                }
                if hoveredHiddenHandle == .fadeOutThreeQuarterHandle, geometry.fadeOutThreeQuarterHandle == nil {
                    ghostBezierDiamond(color: palette.outgoing).position(geometry.fadeOutThreeQuarterAnchor)
                }
                if hoveredHiddenHandle == .fadeInQuarterHandle, geometry.fadeInQuarterHandle == nil {
                    ghostBezierDiamond(color: palette.incoming).position(geometry.fadeInQuarterAnchor)
                }
                if hoveredHiddenHandle == .fadeInThreeQuarterHandle, geometry.fadeInThreeQuarterHandle == nil {
                    ghostBezierDiamond(color: palette.incoming).position(geometry.fadeInThreeQuarterAnchor)
                }

                // Spawned Track-Colored Bezier Diamond Handles (1/4 and 3/4 on Outgoing & Incoming curves)
                if let pt = geometry.fadeOutQuarterHandle {
                    bezierDiamondHandle(color: palette.outgoing, isActive: activeTarget == .fadeOutQuarterHandle).position(pt)
                }
                if let pt = geometry.fadeOutThreeQuarterHandle {
                    bezierDiamondHandle(color: palette.outgoing, isActive: activeTarget == .fadeOutThreeQuarterHandle).position(pt)
                }
                if let pt = geometry.fadeInQuarterHandle {
                    bezierDiamondHandle(color: palette.incoming, isActive: activeTarget == .fadeInQuarterHandle).position(pt)
                }
                if let pt = geometry.fadeInThreeQuarterHandle {
                    bezierDiamondHandle(color: palette.incoming, isActive: activeTarget == .fadeInThreeQuarterHandle).position(pt)
                }

                // Center Tension Bezier Diamond Node
                bezierDiamondHandle(
                    color: activeTarget == .curveBody ? PillMetrics.activeFill : Color.white,
                    isActive: activeTarget == .curveBody,
                    isCenterNode: true
                )
                .position(geometry.centerHandle)
            } else if snapshot.mode == .gap {
                railBadge(number: 1, color: .white.opacity(0.75), seconds: 0)
                    .position(x: zoneX0, y: topY + 13)
                railBadge(number: 2, color: .white.opacity(0.75), seconds: spec.pregapSeconds)
                    .position(x: zoneX1, y: topY + 13)

                Text(verbatim: String(format: "INDEX 00 SILENCE • %@ (%df)", formatMMSSFF(spec.pregapSeconds), spec.pregapRedBookFrames))
                    .kroutonReadout()
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.black.opacity(0.75))
                    .clipShape(Capsule())
                    .position(x: (zoneX0 + zoneX1) * 0.5, y: topY + (h - topY) * 0.5)
            }

            if let pt = hoverPoint {
                hoverCallout(at: pt)
            }

            if let progress = playheadProgress {
                let px = geometry.size.width * CGFloat(progress)
                Rectangle().fill(Color.green).frame(width: 2, height: h).position(x: px, y: h * 0.5)
            }
        }
    }

    @ViewBuilder
    private func ghostBezierDiamond(color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2.5)
            .strokeBorder(color.opacity(0.92), style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
            .background(RoundedRectangle(cornerRadius: 2.5).fill(Color.black.opacity(0.45)))
            .frame(width: 11, height: 11)
            .rotationEffect(.degrees(45))
    }

    @ViewBuilder
    private func bezierDiamondHandle(color: Color, isActive: Bool, isCenterNode: Bool = false) -> some View {
        let side: CGFloat = isActive ? 13 : (isCenterNode ? 11.5 : 10.5)
        ZStack {
            RoundedRectangle(cornerRadius: 2.5)
                .fill(color)
                .frame(width: side, height: side)
            RoundedRectangle(cornerRadius: 2.5)
                .strokeBorder(Color.white, lineWidth: isActive ? 1.8 : 1.3)
                .frame(width: side, height: side)
            Circle()
                .fill(Color.black.opacity(0.82))
                .frame(width: 3.6, height: 3.6)
        }
        .rotationEffect(.degrees(45))
        .shadow(color: .black.opacity(0.65), radius: 2.5)
    }

    @ViewBuilder
    private func railBadge(number: Int, color: Color, seconds: Double) -> some View {
        HStack(spacing: 3) {
            Text("\(number)")
                .font(.system(size: 9, weight: .heavy, design: .monospaced))
                .frame(width: 15, height: 15)
                .background(color)
                .foregroundStyle(.black)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white, lineWidth: 1))
            Text(verbatim: formatMMSSFF(seconds))
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 4).padding(.vertical, 1)
                .background(Color.black.opacity(0.75))
                .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .fixedSize()
    }

    @ViewBuilder
    private func hoverCallout(at pt: CGPoint) -> some View {
        let w = geometry.size.width
        let x0 = geometry.zoneX0, x1 = geometry.zoneX1
        let tOverlap = max(0.0, min(1.0, Double((pt.x - x0) / max(1.0, x1 - x0))))
        let gOut = pt.x < x0 ? 1.0 : (pt.x > x1 ? 0.0 : spec.effectiveGainOut(at: tOverlap))
        let gIn = pt.x > x1 ? 1.0 : (pt.x < x0 ? 0.0 : spec.effectiveGainIn(at: tOverlap))
        let dbOut = gOut > 0.001 ? formatDB(20.0 * log10(gOut)) : "-∞ dB"
        let dbIn = gIn > 0.001 ? formatDB(20.0 * log10(gIn)) : "-∞ dB"
        let relSec = (Double(pt.x / max(1.0, w)) - 0.5) * geometry.effectiveSpanSeconds
        let hint: String = {
            switch hoveredHiddenHandle {
            case .fadeOutQuarterHandle?: return " • Click to add 1/4 Fade-Out Handle"
            case .fadeOutThreeQuarterHandle?:  return " • Click to add 3/4 Fade-Out Handle"
            case .fadeInQuarterHandle?:   return " • Click to add 1/4 Fade-In Handle"
            case .fadeInThreeQuarterHandle?:  return " • Click to add 3/4 Fade-In Handle"
            default: break
            }
            switch activeTarget {
            case .fadeOutQuarterHandle?, .fadeOutThreeQuarterHandle?, .fadeInQuarterHandle?, .fadeInThreeQuarterHandle?:
                return KroutonL10n.tr(" • Double-click handle to hide")
            default:
                return ""
            }
        }()
        let label = String(format: KroutonL10n.tr("%@ • Out %@ • In %@%@"), formatMMSSFF(abs(relSec)), dbOut, dbIn, hint)

        Text(verbatim: label)
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Color.black.opacity(0.88))
            .foregroundStyle(.white)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 0.8))
            .position(x: min(w - 145, max(145, pt.x)), y: max(36, min(geometry.size.height - 16, pt.y - 16)))
            .allowsHitTesting(false)
    }

    private func formatDB(_ db: Double) -> String {
        abs(db) < 0.05 ? "0.0 dB" : String(format: "%+.1f dB", db)
    }

    private func formatMMSSFF(_ seconds: Double) -> String {
        let frames = Int64((max(0.0, seconds) * 75.0).rounded())
        return RedBookAudio.formatFramesToMMSSFF(frames)
    }
}

    @ViewBuilder
    private func startEndPullHandle(color: Color) -> some View {
        Capsule()
            .fill(color)
            .frame(width: 8, height: 26)
            .overlay(Capsule().stroke(Color.white, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.5), radius: 3)
    }
