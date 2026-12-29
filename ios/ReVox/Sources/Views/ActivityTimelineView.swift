import SwiftUI

public enum TimelineActivityFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case speech = "Speech"
    case motion = "Movement"

    public var id: String { rawValue }

    public var activityKind: ActivityKind? {
        switch self {
        case .all: return nil
        case .speech: return .speech
        case .motion: return .ambientMotion
        }
    }
}

public struct ActivityTimelineView: View {
    let samples: [ActivitySample]
    let spikes: [ActivitySpike]
    let bookmarks: [BookmarkMarker]
    let duration: Double
    let currentTime: Double
    let isPlaying: Bool
    let isLiveRecording: Bool
    @Binding var filter: TimelineActivityFilter
    @Binding var skipMode: PlaybackSkipMode
    let playbackRate: Float
    var scannedRanges: [ClosedRange<Double>] = []
    var activeScanRange: ClosedRange<Double>? = nil

    let onSeek: (Double) -> Void
    let onTogglePlay: () -> Void
    let onPrevSpike: () -> Void
    let onNextSpike: () -> Void
    let onCycleRate: () -> Void
    let onBookmark: () -> Void

    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue
    @State private var scrubPreviewTime: Double?

    // Pinch-to-zoom & pan state (1.0x ... 12.0x)
    @State private var zoomScale: Double = 1.0
    @State private var gestureBaseZoom: Double? = nil
    @State private var gestureAnchorTime: Double? = nil
    @State private var gestureAnchorViewportFrac: Double = 0.5
    @State private var leadingFraction: Double = 0.0
    @State private var panStartLeadingFraction: Double? = nil
    @State private var isScrubbingPlayhead: Bool = false

    private var uiLanguage: AppUILanguage {
        AppUILanguage(rawValue: uiLanguageRaw) ?? .auto
    }

    private func L(_ key: String) -> String {
        ReVoxL10n.text(key, language: uiLanguage)
    }

    private func filterLabel(_ item: TimelineActivityFilter) -> String {
        switch item {
        case .all: return L("activity.all")
        case .speech: return L("activity.speech")
        case .motion: return L("activity.movement")
        }
    }

    private let speechColor = Color(red: 0.84, green: 0.23, blue: 0.18)
    private let motionColor = Color(red: 0.78, green: 0.48, blue: 0.10)
    private let quietColor = Color(red: 0.26, green: 0.30, blue: 0.38)
    private let scannedColor = Color(red: 0.16, green: 0.62, blue: 0.56)
    private let activeScanColor = Color(red: 0.22, green: 0.78, blue: 0.72)
    private let trackBg = Color(red: 0.09, green: 0.10, blue: 0.14)

    private var visibleWindow: ClosedRange<Double> {
        TimelineZoomMath.visibleWindow(duration: max(duration, 1.0), scale: zoomScale, leadingFraction: leadingFraction)
    }

    private func applyZoom(_ targetScale: Double, anchorTime: Double? = nil, anchorViewportFraction: Double = 0.5) {
        let clamped = TimelineZoomMath.clampScale(targetScale)
        let safeDur = max(duration, 1.0)
        let anchor = anchorTime ?? (scrubPreviewTime ?? currentTime)
        withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.85)) {
            zoomScale = clamped
            leadingFraction = TimelineZoomMath.anchoredLeadingFraction(
                duration: safeDur,
                newScale: clamped,
                anchorTime: anchor,
                anchorViewportFraction: anchorViewportFraction
            )
        }
    }

    public var body: some View {
        let safeDuration = max(duration, 1.0)
        let window = visibleWindow
        let visStart = window.lowerBound
        let visEnd = window.upperBound
        let visSpan = max(0.2, visEnd - visStart)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 10) {
                    legendDot(color: speechColor, text: L("activity.speech"))
                    legendDot(color: motionColor, text: L("activity.movement"))
                    legendDot(color: quietColor, text: L("activity.quiet"))
                    if !scannedRanges.isEmpty || activeScanRange != nil {
                        legendDot(color: activeScanRange != nil ? activeScanColor : scannedColor, text: activeScanRange != nil ? L("timeline.scanning") : L("timeline.scanned"))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                Spacer(minLength: 4)

                // Compact Pinch / Tap Zoom Controls (1.0x – 12.0x)
                if !isLiveRecording {
                    HStack(spacing: 4) {
                        Button {
                            applyZoom(zoomScale / 1.6)
                        } label: {
                            Image(systemName: "minus.magnifyingglass")
                                .font(.caption2.weight(.semibold))
                                .frame(width: 24, height: 22)
                        }
                        .disabled(zoomScale <= 1.01)

                        Button {
                            applyZoom(zoomScale > 1.05 ? 1.0 : 3.0)
                        } label: {
                            Text(String(format: "%.1fx", zoomScale))
                                .font(.caption2.monospacedDigit().weight(.bold))
                                .frame(minWidth: 32, minHeight: 22)
                        }
                        .accessibilityLabel(L("timeline.zoom_reset"))

                        Button {
                            applyZoom(zoomScale * 1.6)
                        } label: {
                            Image(systemName: "plus.magnifyingglass")
                                .font(.caption2.weight(.semibold))
                                .frame(width: 24, height: 22)
                        }
                        .disabled(zoomScale >= TimelineZoomMath.maxScale - 0.05)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(zoomScale > 1.05 ? Color.accentColor : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(.secondarySystemFill), in: Capsule())
                }

                Text("\(TimecodeFormatter.format(scrubPreviewTime ?? currentTime, showTenths: true)) / \(TimecodeFormatter.format(duration, showTenths: true))")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)
            }

            GeometryReader { geo in
                let padX: CGFloat = 12
                let plotW = max(1, geo.size.width - padX * 2)
                let ticks = TimelineZoomMath.tickTimestamps(
                    duration: safeDuration,
                    visibleStart: visStart,
                    visibleEnd: visEnd,
                    targetTickCount: 5
                )

                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(trackBg)

                    Canvas { context, size in
                        let cPlotW = max(1, size.width - padX * 2)
                        let topBandY: CGFloat = 8
                        let plotTop: CGFloat = 20
                        let plotBottom = size.height - 22
                        let plotH = max(20, plotBottom - plotTop)

                        func xForTime(_ t: Double) -> CGFloat {
                            padX + CGFloat((t - visStart) / visSpan) * cPlotW
                        }

                        // Subtle minimap viewport rail at top when zoomed in
                        if zoomScale > 1.02 {
                            let railY: CGFloat = 2
                            context.fill(
                                Path(CGRect(x: padX, y: railY, width: cPlotW, height: 2.5)),
                                with: .color(Color.white.opacity(0.12))
                            )
                            let thumbX = padX + CGFloat(visStart / safeDuration) * cPlotW
                            let thumbW = max(16, CGFloat(visSpan / safeDuration) * cPlotW)
                            context.fill(
                                Path(roundedRect: CGRect(x: thumbX, y: railY, width: thumbW, height: 2.5), cornerRadius: 1.5),
                                with: .color(Color.accentColor.opacity(0.85))
                            )
                        }

                        // Top flat activity bands (clipped to visible zoomed window)
                        for spike in spikes {
                            if let f = filter.activityKind, spike.kind != f { continue }
                            if spike.endTime < visStart || spike.startTime > visEnd { continue }
                            let x1 = max(padX, xForTime(spike.startTime))
                            let x2 = min(padX + cPlotW, xForTime(spike.endTime))
                            let rect = CGRect(x: x1, y: topBandY, width: max(3, x2 - x1), height: 4)
                            context.fill(Path(rect), with: .color(spike.kind == .speech ? speechColor : motionColor))
                        }

                        // Dedicated Scanned / Transcribed Progress Track along the timeline base
                        let scanTrackY = plotBottom + 1
                        if !scannedRanges.isEmpty || activeScanRange != nil {
                            context.fill(
                                Path(CGRect(x: padX, y: scanTrackY, width: cPlotW, height: 3)),
                                with: .color(Color.white.opacity(0.10))
                            )
                            for range in scannedRanges {
                                if range.upperBound < visStart || range.lowerBound > visEnd { continue }
                                let x1 = max(padX, xForTime(range.lowerBound))
                                let x2 = min(padX + cPlotW, xForTime(range.upperBound))
                                context.fill(
                                    Path(CGRect(x: x1, y: scanTrackY, width: max(3, x2 - x1), height: 3.5)),
                                    with: .color(scannedColor)
                                )
                            }
                            if let active = activeScanRange, active.upperBound >= visStart && active.lowerBound <= visEnd {
                                let x1 = max(padX, xForTime(active.lowerBound))
                                let x2 = min(padX + cPlotW, xForTime(active.upperBound))
                                context.fill(
                                    Path(CGRect(x: x1, y: plotTop, width: max(2, x2 - x1), height: plotH)),
                                    with: .color(activeScanColor.opacity(0.14))
                                )
                                context.fill(
                                    Path(CGRect(x: x1, y: scanTrackY - 0.5, width: max(4, x2 - x1), height: 4.5)),
                                    with: .color(activeScanColor)
                                )
                            }
                        }

                        // Acoustic energy bars mapped dynamically into `[visStart, visEnd]`
                        if !samples.isEmpty {
                            let visibleSamples = samples.filter { $0.time >= visStart - 0.5 && $0.time <= visEnd + 0.5 }
                            let sampleStepSec = samples.count > 1 ? max(0.05, safeDuration / Double(samples.count)) : 0.2
                            let barW = min(14, max(2.0, CGFloat(sampleStepSec / visSpan) * cPlotW * 0.78))
                            for sample in visibleSamples {
                                let x = xForTime(sample.time) - barW / 2
                                if x + barW < padX || x > padX + cPlotW { continue }
                                let clampedX = max(padX, min(padX + cPlotW - barW, x))
                                let barH = max(4, CGFloat(sample.level) * plotH)
                                let y = plotBottom - barH
                                let dimmed = filter.activityKind != nil && filter.activityKind != sample.kind
                                let color: Color
                                switch sample.kind {
                                case .speech: color = speechColor
                                case .ambientMotion: color = motionColor
                                case .quiet: color = quietColor
                                }
                                context.fill(
                                    Path(roundedRect: CGRect(x: clampedX, y: y, width: barW, height: barH), cornerRadius: barW >= 4 ? 1.5 : 0.5),
                                    with: .color(color.opacity(dimmed ? 0.2 : 1.0))
                                )
                            }
                        }

                        // Bookmark pins inside visible window
                        for bm in bookmarks where bm.time >= visStart && bm.time <= visEnd {
                            let bx = xForTime(bm.time)
                            context.fill(
                                Path(CGRect(x: bx - 1, y: topBandY - 1, width: 2, height: plotBottom - topBandY)),
                                with: .color(.accentColor)
                            )
                        }

                        // Playhead + top grip pill when inside visible window
                        let activeTime = scrubPreviewTime ?? currentTime
                        if activeTime >= visStart - 0.05 && activeTime <= visEnd + 0.05 {
                            let px = max(padX, min(padX + cPlotW, xForTime(activeTime)))
                            context.fill(
                                Path(CGRect(x: px - 1, y: 6, width: 2, height: plotBottom - 4)),
                                with: .color(.white)
                            )
                            context.fill(
                                Path(ellipseIn: CGRect(x: px - 4.5, y: 4, width: 9, height: 9)),
                                with: .color(.white)
                            )
                        }
                    }

                    // Dynamic Timecode Ticks synced with zoomed window
                    ZStack(alignment: .leading) {
                        ForEach(ticks, id: \.self) { tick in
                            let frac = (tick - visStart) / visSpan
                            let tx = padX + CGFloat(frac) * plotW
                            Text(TimecodeFormatter.format(tick, showTenths: visSpan < 10))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.65))
                                .position(x: min(geo.size.width - 24, max(24, tx)), y: 8)
                        }
                    }
                    .frame(height: 16)
                    .padding(.bottom, 3)
                }
                .contentShape(Rectangle())
                // Double-tap zooms in to 3x around tap or resets back to 1x
                .onTapGesture(count: 2) { location in
                    guard !isLiveRecording else { return }
                    let ratio = min(1, max(0, (location.x - padX) / plotW))
                    let tappedTime = visStart + ratio * visSpan
                    if zoomScale > 1.05 {
                        applyZoom(1.0, anchorTime: tappedTime, anchorViewportFraction: ratio)
                    } else {
                        applyZoom(3.0, anchorTime: tappedTime, anchorViewportFraction: ratio)
                    }
                }
                // Single-tap immediately seeks to exact zoomed timestamp
                .onTapGesture(count: 1) { location in
                    guard !isLiveRecording else { return }
                    let ratio = min(1, max(0, (location.x - padX) / plotW))
                    let target = min(safeDuration, max(0, visStart + ratio * visSpan))
                    onSeek(target)
                }
                // Drag: at 1x scrubs directly; when zoomed in, dragging near playhead scrubs, dragging elsewhere pans the zoomed waveform!
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { value in
                            guard !isLiveRecording else { return }
                            if zoomScale <= 1.02 {
                                let ratio = min(1, max(0, (value.location.x - padX) / plotW))
                                let target = ratio * safeDuration
                                scrubPreviewTime = target
                                onSeek(target)
                            } else {
                                if panStartLeadingFraction == nil && !isScrubbingPlayhead {
                                    let activeT = scrubPreviewTime ?? currentTime
                                    let playheadX = padX + CGFloat((activeT - visStart) / visSpan) * plotW
                                    if abs(value.startLocation.x - playheadX) <= 24 {
                                        isScrubbingPlayhead = true
                                    } else {
                                        panStartLeadingFraction = leadingFraction
                                    }
                                }
                                if isScrubbingPlayhead {
                                    let ratio = min(1, max(0, (value.location.x - padX) / plotW))
                                    let target = min(safeDuration, max(0, visStart + ratio * visSpan))
                                    scrubPreviewTime = target
                                    onSeek(target)
                                } else if let baseLeading = panStartLeadingFraction {
                                    let deltaFrac = Double(-value.translation.width / plotW) * (visSpan / safeDuration)
                                    let maxLeading = max(0.0, 1.0 - (1.0 / zoomScale))
                                    leadingFraction = min(maxLeading, max(0.0, baseLeading + deltaFrac))
                                }
                            }
                        }
                        .onEnded { _ in
                            scrubPreviewTime = nil
                            panStartLeadingFraction = nil
                            isScrubbingPlayhead = false
                        }
                )
                // Two-finger Pinch-to-Zoom (anchored directly between your fingers!)
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            guard !isLiveRecording else { return }
                            if gestureBaseZoom == nil {
                                gestureBaseZoom = zoomScale
                                let anchorFrac = min(1.0, max(0.0, Double(value.startAnchor.x)))
                                gestureAnchorViewportFrac = anchorFrac
                                gestureAnchorTime = visStart + anchorFrac * visSpan
                            }
                            let nextScale = TimelineZoomMath.clampScale((gestureBaseZoom ?? 1.0) * Double(value.magnification))
                            zoomScale = nextScale
                            leadingFraction = TimelineZoomMath.anchoredLeadingFraction(
                                duration: safeDuration,
                                newScale: nextScale,
                                anchorTime: gestureAnchorTime ?? currentTime,
                                anchorViewportFraction: gestureAnchorViewportFrac
                            )
                        }
                        .onEnded { _ in
                            gestureBaseZoom = nil
                            gestureAnchorTime = nil
                            if zoomScale < 1.04 {
                                applyZoom(1.0)
                            }
                        }
                )
            }
            .frame(height: 122)
            .onChange(of: currentTime) { _, newTime in
                // Auto-follow playhead smoothly while playing when zoomed in (unless user is actively panning)
                guard isPlaying, zoomScale > 1.05, panStartLeadingFraction == nil, gestureBaseZoom == nil else { return }
                let w = visibleWindow
                let margin = (w.upperBound - w.lowerBound) * 0.12
                if newTime > w.upperBound - margin || newTime < w.lowerBound {
                    leadingFraction = TimelineZoomMath.anchoredLeadingFraction(
                        duration: max(duration, 1.0),
                        newScale: zoomScale,
                        anchorTime: newTime,
                        anchorViewportFraction: 0.25
                    )
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Visual speech and movement seek timeline")
            .accessibilityValue("\(TimecodeFormatter.format(currentTime, showTenths: true)) of \(TimecodeFormatter.format(duration, showTenths: true)), zoom \(String(format: "%.1fx", zoomScale))")

            if !isLiveRecording {
                Picker(L("activity.all"), selection: $filter) {
                    ForEach(TimelineActivityFilter.allCases) { item in
                        Text(filterLabel(item)).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 10) {
                    Button(action: onPrevSpike) {
                        Image(systemName: "backward.end.fill")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L("common.prev"))

                    Button(action: onTogglePlay) {
                        Label(isPlaying ? L("timeline.pause") : L("timeline.play"), systemImage: isPlaying ? "pause.fill" : "play.fill")
                            .frame(minHeight: 32)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button(action: onNextSpike) {
                        Image(systemName: "forward.end.fill")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L("common.next"))

                    Button(action: onBookmark) {
                        Image(systemName: "bookmark.fill")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L("record.bookmark"))
                }

                HStack(spacing: 10) {
                    Picker(L("skip.mode_label"), selection: $skipMode) {
                        ForEach(PlaybackSkipMode.allCases) { mode in
                            Text(ReVoxL10n.playbackSkipLabel(mode, language: uiLanguage)).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Button(action: onCycleRate) {
                        Text(String(format: "%.2gx", playbackRate))
                            .font(.subheadline.monospacedDigit().weight(.medium))
                            .frame(minWidth: 48, minHeight: 34)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Change playback speed")
                }
            }
        }
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 9, height: 9)
            Text(text)
        }
    }
}
