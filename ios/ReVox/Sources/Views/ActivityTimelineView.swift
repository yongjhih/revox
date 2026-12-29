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
    @Binding var skipSilence: Bool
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

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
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

                Spacer()

                Text("\(TimecodeFormatter.format(scrubPreviewTime ?? currentTime, showTenths: true)) / \(TimecodeFormatter.format(duration, showTenths: true))")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)
            }

            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(trackBg)

                    Canvas { context, size in
                        let padX: CGFloat = 12
                        let plotW = max(1, size.width - padX * 2)
                        let topBandY: CGFloat = 8
                        let plotTop: CGFloat = 20
                        let plotBottom = size.height - 20
                        let plotH = max(20, plotBottom - plotTop)
                        let safeDuration = max(duration, 1)

                        // Top flat activity bands for immediate visual scan
                        for spike in spikes {
                            if let f = filter.activityKind, spike.kind != f { continue }
                            let x1 = padX + (spike.startTime / safeDuration) * plotW
                            let x2 = padX + (spike.endTime / safeDuration) * plotW
                            let rect = CGRect(x: x1, y: topBandY, width: max(3, x2 - x1), height: 4)
                            context.fill(Path(rect), with: .color(spike.kind == .speech ? speechColor : motionColor))
                        }

                        // Dedicated Scanned / Transcribed Progress Track along the timeline base
                        let scanTrackY = plotBottom + 1
                        if !scannedRanges.isEmpty || activeScanRange != nil {
                            context.fill(
                                Path(CGRect(x: padX, y: scanTrackY, width: plotW, height: 3)),
                                with: .color(Color.white.opacity(0.10))
                            )
                            for range in scannedRanges {
                                let x1 = padX + min(1, max(0, range.lowerBound / safeDuration)) * plotW
                                let x2 = padX + min(1, max(0, range.upperBound / safeDuration)) * plotW
                                context.fill(
                                    Path(CGRect(x: x1, y: scanTrackY, width: max(3, x2 - x1), height: 3.5)),
                                    with: .color(scannedColor)
                                )
                            }
                            if let active = activeScanRange {
                                let x1 = padX + min(1, max(0, active.lowerBound / safeDuration)) * plotW
                                let x2 = padX + min(1, max(0, active.upperBound / safeDuration)) * plotW
                                // Soft highlight column + bright progress bar showing live scan frontier from seek point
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

                        // Acoustic energy bars positioned by exact `sample.time / safeDuration` (never drifts on pauses or background timer throttling)
                        if !samples.isEmpty {
                            let nominalStep = plotW / CGFloat(samples.count)
                            let barW = max(2, nominalStep - 1.2)
                            for sample in samples {
                                let frac = min(1.0, max(0.0, sample.time / safeDuration))
                                let x = padX + CGFloat(frac) * max(0, plotW - barW)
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
                                    Path(CGRect(x: x, y: y, width: barW, height: barH)),
                                    with: .color(color.opacity(dimmed ? 0.2 : 1.0))
                                )
                            }
                        }

                        // Bookmark pins
                        for bm in bookmarks {
                            let bx = padX + (bm.time / safeDuration) * plotW
                            context.fill(
                                Path(CGRect(x: bx - 1, y: topBandY - 1, width: 2, height: plotBottom - topBandY)),
                                with: .color(.accentColor)
                            )
                        }

                        // Playhead
                        let activeTime = scrubPreviewTime ?? currentTime
                        let px = padX + min(1, max(0, activeTime / safeDuration)) * plotW
                        context.fill(
                            Path(CGRect(x: px - 1, y: 2, width: 2, height: plotBottom)),
                            with: .color(.white)
                        )
                    }

                    HStack {
                        ForEach([0.0, 0.25, 0.5, 0.75, 1.0], id: \.self) { frac in
                            if frac > 0 { Spacer() }
                            Text(TimecodeFormatter.format(duration * frac))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.62))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 5)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard !isLiveRecording else { return }
                            let padX: CGFloat = 12
                            let ratio = min(1, max(0, (value.location.x - padX) / max(1, geo.size.width - padX * 2)))
                            let target = ratio * max(duration, 0.1)
                            scrubPreviewTime = target
                            onSeek(target)
                        }
                        .onEnded { _ in
                            scrubPreviewTime = nil
                        }
                )
            }
            .frame(height: 112)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Visual speech and movement seek timeline")
            .accessibilityValue("\(TimecodeFormatter.format(currentTime, showTenths: true)) of \(TimecodeFormatter.format(duration, showTenths: true))")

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

                HStack {
                    Toggle(L("timeline.skip_silence"), isOn: $skipSilence)
                        .font(.subheadline)

                    Spacer()

                    Button(action: onCycleRate) {
                        Text(String(format: "%.2gx", playbackRate))
                            .font(.subheadline.monospacedDigit().weight(.medium))
                            .frame(minWidth: 48, minHeight: 36)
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
