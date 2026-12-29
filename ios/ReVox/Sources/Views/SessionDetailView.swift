import MapKit
import SwiftUI

public struct SessionDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let session: RecordingSession
    @ObservedObject var recorder: AudioRecorderEngine
    @ObservedObject var store: RecordingStore
    @ObservedObject var passkeyManager: PasskeyAccessManager

    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue
    @AppStorage("revox.speechLocale") private var speechLocaleRaw: String = SpeechLocaleChoice.auto.rawValue
    @State private var searchQuery: String = ""

    private var uiLanguage: AppUILanguage {
        AppUILanguage(rawValue: uiLanguageRaw) ?? .auto
    }

    private var speechChoice: SpeechLocaleChoice {
        SpeechLocaleChoice(rawValue: speechLocaleRaw) ?? .auto
    }

    private func L(_ key: String) -> String {
        ReVoxL10n.text(key, language: uiLanguage)
    }
    @State private var filter: TimelineActivityFilter = .all
    @State private var selectedSpeakerId: String? = nil
    @State private var showExportSheet: Bool = false
    @State private var showEditPlaceAlert: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var draftPlaceName: String = ""
    @State private var isRetranscribing: Bool = false
    @State private var retranscribeMessage: String? = nil
    @State private var isScanningSleep: Bool = false
    @State private var hasScannedSleep: Bool = false
    @State private var showCCSubtitles: Bool = true
    @State private var ytSeekTrigger: Int = 0
    @State private var ytPlayTrigger: Int = 0
    @State private var ytPauseTrigger: Int = 0
    @State private var showYouTubeVideo: Bool = true
    @State private var ytAutoScanOnPlay: Bool = true
    @State private var isCapturingYouTube: Bool = false
    @State private var ytCaptureStartOffset: Double = 0
    @State private var completedScanRanges: [ClosedRange<Double>] = []

    private var activeCaptionIndex: Int? {
        if let exact = session.transcript.firstIndex(where: {
            activePlaybackTime >= $0.startTime && activePlaybackTime <= $0.endTime + 0.35
        }) {
            return exact
        }
        return session.transcript.lastIndex(where: { $0.startTime <= activePlaybackTime })
    }

    private let rates: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]

    private var isLocked: Bool {
        passkeyManager.isLocked(session)
    }

    private var filteredSegments: [TranscriptSegment] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return session.transcript.filter { seg in
            if let f = filter.activityKind, seg.kind != f { return false }
            if let spk = selectedSpeakerId, seg.speakerId != spk { return false }
            if q.isEmpty { return true }
            return seg.text.lowercased().contains(q) || seg.speakerLabel.lowercased().contains(q)
        }
    }

    private var visibleSpikes: [ActivitySpike] {
        session.activitySpikes.filter { spike in
            if let spk = selectedSpeakerId, spike.speakerId != spk { return false }
            return true
        }
    }

    private var activePlaybackTime: Double {
        recorder.playingSessionId == session.id ? recorder.playbackTime : 0
    }

    private var isPlayingThisSession: Bool {
        recorder.playingSessionId == session.id && recorder.isPlaying
    }

    /// Merged chronological time spans already scanned/transcribed (shown as a dedicated teal progress bar on the timeline).
    private var scannedRanges: [ClosedRange<Double>] {
        var raw: [ClosedRange<Double>] = completedScanRanges
        for seg in session.transcript {
            let s = max(0, seg.startTime)
            let e = max(s + 0.5, seg.endTime)
            raw.append(s...e)
        }
        guard !raw.isEmpty else { return [] }
        let sorted = raw.sorted { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<Double>] = [sorted[0]]
        for r in sorted.dropFirst() {
            let last = merged[merged.count - 1]
            if r.lowerBound <= last.upperBound + 3.0 {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, r.upperBound)
            } else {
                merged.append(r)
            }
        }
        return merged
    }

    /// Returns `true` when `time` is already covered by a previously scanned/saved transcript range
    /// (so pressing Play simply plays back cleanly without triggering audio capture or ReplayKit!).
    private func isTimeAlreadyScanned(_ time: Double) -> Bool {
        scannedRanges.contains { r in
            time >= r.lowerBound - 2.0 && time <= r.upperBound + 2.0
        }
    }

    /// True if the whole session already has saved transcript/CC covering its timeline (no live scan needed on Play).
    private var isMostlyScanned: Bool {
        guard !session.transcript.isEmpty else { return false }
        let covered = scannedRanges.reduce(0.0) { $0 + ($1.upperBound - $1.lowerBound) }
        return covered >= min(30.0, session.duration * 0.4)
    }

    /// Live scan frontier growing from the user's playback seek position (`ytCaptureStartOffset`) up to current playback time.
    private var activeScanRange: ClosedRange<Double>? {
        guard isCapturingYouTube else { return nil }
        let start = ytCaptureStartOffset
        let end = max(start + 0.5, max(activePlaybackTime, start + recorder.elapsed))
        return start...end
    }

    public var body: some View {
        Group {
            if isLocked {
                passkeyLockGateView
            } else {
                unlockedContentView
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onDisappear {
            if isCapturingYouTube {
                finishYouTubeScan(pauseVideo: true)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    if session.isPasskeyProtected {
                        if !isLocked {
                            Button {
                                recorder.pausePlayback()
                                passkeyManager.lock(sessionId: session.id)
                            } label: {
                                Label("Lock Now", systemImage: "lock.fill")
                            }
                        }
                        Button(role: .destructive) {
                            Task {
                                let ok = await passkeyManager.authorize(
                                    reason: "Disable Passkey lock for \"\(session.title)\""
                                )
                                if ok {
                                    store.setPasskeyProtection(sessionId: session.id, enabled: false)
                                }
                            }
                        } label: {
                            Label("Remove Passkey Requirement", systemImage: "lock.slash")
                        }
                    } else {
                        Button {
                            Task {
                                let ok = await passkeyManager.authorize(
                                    reason: "Require Passkey authorization before listening to \"\(session.title)\""
                                )
                                if ok {
                                    recorder.pausePlayback()
                                    store.setPasskeyProtection(sessionId: session.id, enabled: true)
                                    passkeyManager.lock(sessionId: session.id)
                                }
                            }
                        } label: {
                            Label("Require Passkey to Listen", systemImage: "person.badge.key.fill")
                        }
                    }
                } label: {
                    Label(
                        session.isPasskeyProtected ? "Passkey Protected" : "Passkey Lock",
                        systemImage: session.isPasskeyProtected ? (isLocked ? "lock.fill" : "lock.open.fill") : "lock.open"
                    )
                }

                if !isLocked {
                    Menu {
                        Button {
                            clearAndRescanSession()
                        } label: {
                            Label("Clear Transcript & Re-Scan", systemImage: "arrow.counterclockwise")
                        }
                        Button {
                            showExportSheet = true
                        } label: {
                            Label("Export Markdown", systemImage: "square.and.arrow.up")
                        }
                        Divider()
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("Delete Recording", systemImage: "trash")
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .confirmationDialog(
            "Delete \"\(session.title)\"?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Recording", role: .destructive) {
                if isCapturingYouTube {
                    finishYouTubeScan(pauseVideo: true)
                }
                if recorder.playingSessionId == session.id {
                    recorder.stopPlayback()
                }
                store.delete(id: session.id)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the recording, its transcript, and any local audio file from this device.")
        }
        .sheet(isPresented: $showExportSheet) {
            NavigationStack {
                ScrollView {
                    Text(store.exportMarkdown(for: session))
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("Export Transcript")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showExportSheet = false }
                    }
                }
            }
        }
    }

    // MARK: - Passkey Authorization Gate

    private var passkeyLockGateView: some View {
        VStack(spacing: 20) {
            Spacer()

            Image(systemName: "person.badge.key.fill")
                .font(.system(size: 46))
                .foregroundStyle(.tint)

            VStack(spacing: 8) {
                Text("Passkey Authorization Required")
                    .font(.title3.weight(.semibold))
                Text("This recording is individually protected. Authenticate with \(passkeyManager.biometryDisplayName) to listen to audio and view its transcript.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }

            HStack(spacing: 14) {
                Label(TimecodeFormatter.format(session.duration), systemImage: "clock")
                Label(session.participantSummary.conciseLabel, systemImage: "person.2.fill")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let err = passkeyManager.lastAuthError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            Button {
                Task {
                    _ = await passkeyManager.authorize(
                        reason: "Unlock \"\(session.title)\" to listen",
                        sessionId: session.id
                    )
                }
            } label: {
                Label("Unlock with \(passkeyManager.biometryDisplayName)", systemImage: "faceid")
                    .font(.headline)
                    .frame(minWidth: 240, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)

            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Unlocked Studio View

    private var unlockedContentView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header metadata
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        if session.isSample {
                            Text("Sample")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.secondary.opacity(0.16), in: Capsule())
                        }
                        Label(
                            session.channelCount >= 2 ? "\(session.audioCaptureMode.title) · \(session.channelCount)ch" : session.audioCaptureMode.title,
                            systemImage: session.audioCaptureMode == .spatialAudio ? "airpodspro" : "waveform"
                        )
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())

                        Text(session.localeIdentifier)
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.secondary.opacity(0.14), in: Capsule())

                        if session.isPasskeyProtected {
                            Label("Passkey Unlocked", systemImage: "lock.open.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tint)
                        }
                        Spacer()
                        Text("\(Int(session.speechRatio * 100))% speech")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    // Recording Location Card (Google Photos-style venue pin)
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.and.ellipse")
                            .foregroundStyle(.tint)
                        if let loc = session.location {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(loc.shortDisplayName)
                                    .font(.caption.weight(.semibold))
                                if abs(loc.latitude) > 0.0001 || abs(loc.longitude) > 0.0001 {
                                    Text(String(format: "%.4f, %.4f", loc.latitude, loc.longitude))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("Edit") {
                                draftPlaceName = loc.placeName
                                showEditPlaceAlert = true
                            }
                            .font(.caption.weight(.semibold))
                        } else {
                            Text("No location tagged")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Add Place") {
                                draftPlaceName = ""
                                showEditPlaceAlert = true
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .alert("Tag Recording Place", isPresented: $showEditPlaceAlert) {
                    TextField("Venue or Room (e.g. Taipei Studio)", text: $draftPlaceName)
                    Button("Cancel", role: .cancel) {}
                    Button("Save") {
                        let trimmed = draftPlaceName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        let base = session.location
                        store.updateLocation(
                            sessionId: session.id,
                            location: RecordingLocation(
                                latitude: base?.latitude ?? 0,
                                longitude: base?.longitude ?? 0,
                                placeName: trimmed,
                                locality: base?.locality ?? "Custom Place",
                                administrativeArea: base?.administrativeArea,
                                country: base?.country
                            )
                        )
                    }
                } message: {
                    Text("Label where this recording was captured so it groups neatly in Places.")
                }

                // Live Model Download / Transcription / YouTube Scan Progress Banner on Details Page
                if let dl = store.modelDownload {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(.tint)
                            Text("Downloading Apple Speech Model (\(dl.locale))")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text("\(Int((dl.fraction * 100).rounded()))%")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: dl.fraction)
                            .tint(.accentColor)
                    }
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if let prog = store.sessionProgress[session.id] {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text(prog.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color(red: 0.16, green: 0.62, blue: 0.56))
                            Spacer()
                            if let frac = prog.fraction {
                                Text("\(Int((frac * 100).rounded()))%")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if let frac = prog.fraction {
                            ProgressView(value: frac)
                                .tint(Color(red: 0.16, green: 0.62, blue: 0.56))
                        } else {
                            ProgressView()
                                .progressViewStyle(.linear)
                                .tint(Color(red: 0.16, green: 0.62, blue: 0.56))
                        }
                        if let detail = prog.detail {
                            Text(detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else if session.youtubeVideoId != nil {
                    let coverage = RecordingStore.scannedCoverageFraction(for: session)
                    if coverage < 0.85 {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: coverage == 0 ? "waveform.badge.magnifyingglass" : "waveform.circle.fill")
                                    .foregroundStyle(Color(red: 0.16, green: 0.62, blue: 0.56))
                                Text(coverage == 0 ? "Transcript Not Scanned Yet" : "YouTube Transcript Scan Progress")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Text("\(Int((coverage * 100).rounded()))%")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: coverage)
                                .tint(Color(red: 0.16, green: 0.62, blue: 0.56))
                            Text("Seek to any part of the video and press Play to scan & transcribe from there first.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                // Inline synchronized YouTube player (single Play flow: playing automatically scans from your seek position!)
                if let videoId = session.youtubeVideoId {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("YouTube Test Input", systemImage: "play.rectangle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color(red: 0.84, green: 0.23, blue: 0.18))
                            Spacer()
                            Button {
                                ytAutoScanOnPlay.toggle()
                                if !ytAutoScanOnPlay && isCapturingYouTube {
                                    finishYouTubeScan(pauseVideo: false)
                                } else if ytAutoScanOnPlay && isPlayingThisSession && !isCapturingYouTube && !isTimeAlreadyScanned(activePlaybackTime) {
                                    beginYouTubeScan(from: activePlaybackTime, triggerPlay: false)
                                }
                            } label: {
                                Label(
                                    isCapturingYouTube
                                        ? "Scanning"
                                        : (isMostlyScanned ? "Scanned" : (ytAutoScanOnPlay ? "Scan Unscanned" : "Scan OFF")),
                                    systemImage: isCapturingYouTube
                                        ? "waveform.circle.fill"
                                        : (isMostlyScanned ? "checkmark.circle.fill" : (ytAutoScanOnPlay ? "waveform" : "waveform.slash"))
                                )
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    ((isCapturingYouTube || isMostlyScanned) ? Color(red: 0.16, green: 0.62, blue: 0.56) : Color.secondary).opacity(0.18),
                                    in: Capsule()
                                )
                                .foregroundStyle((isCapturingYouTube || isMostlyScanned) ? Color(red: 0.22, green: 0.78, blue: 0.72) : .secondary)
                            }
                            .buttonStyle(.plain)

                            Button(showYouTubeVideo ? "Hide Video" : "Show Video") {
                                showYouTubeVideo.toggle()
                            }
                            .font(.caption.weight(.semibold))
                        }

                        if showYouTubeVideo {
                            YouTubePlayerView(
                                videoId: videoId,
                                seekTrigger: ytSeekTrigger,
                                seekSeconds: activePlaybackTime,
                                playTrigger: ytPlayTrigger,
                                pauseTrigger: ytPauseTrigger,
                                onTimeUpdate: { time, playing in
                                    recorder.syncExternalPlaybackTime(time, isPlaying: playing, for: session)
                                    // ONLY scan unscanned regions (never trigger ReplayKit/capture for already-scanned recordings!)
                                    if playing && ytAutoScanOnPlay && !isCapturingYouTube && !isTimeAlreadyScanned(time) && !isMostlyScanned {
                                        beginYouTubeScan(from: time, triggerPlay: false)
                                    } else if !playing && isCapturingYouTube && recorder.elapsed > 1.2 {
                                        finishYouTubeScan(pauseVideo: false)
                                    } else if playing && isCapturingYouTube {
                                        let expected = ytCaptureStartOffset + recorder.elapsed
                                        let liveCoverage = min(1.0, max(RecordingStore.scannedCoverageFraction(for: session), (recorder.elapsed) / max(1.0, session.duration)))
                                        store.setProgress(
                                            sessionId: session.id,
                                            label: "Scanning YouTube from \(TimecodeFormatter.format(ytCaptureStartOffset))",
                                            fraction: liveCoverage,
                                            detail: "\(recorder.transcriber.activeEngineLabel) · \(recorder.transcriber.localeIdentifier)"
                                        )
                                        if abs(time - expected) > 3.5 && recorder.elapsed > 1.0 {
                                            finishYouTubeScan(pauseVideo: false)
                                            if !isTimeAlreadyScanned(time) {
                                                beginYouTubeScan(from: time, triggerPlay: false)
                                            }
                                        }
                                    }
                                }
                            )
                            .frame(height: 205)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if isCapturingYouTube {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color(red: 0.22, green: 0.78, blue: 0.72))
                                    .frame(width: 8, height: 8)
                                Text("Scanning \(recorder.activeInputRouteName) from \(TimecodeFormatter.format(ytCaptureStartOffset)) · \(recorder.transcriber.activeEngineLabel) (\(recorder.transcriber.localeIdentifier))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Synchronized CC Subtitle Stage (shows live ASR directly while capturing YouTube, or synced CC during playback)
                if isCapturingYouTube || !session.transcript.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label(isCapturingYouTube ? "ReVox Live ASR" : L("cc.label"), systemImage: "captions.bubble.fill")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button {
                                showCCSubtitles.toggle()
                            } label: {
                                Text(showCCSubtitles ? "CC ON" : "CC OFF")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(showCCSubtitles ? Color.accentColor : Color.secondary.opacity(0.18), in: Capsule())
                                    .foregroundStyle(showCCSubtitles ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }

                        if showCCSubtitles {
                            let activeIdx = activeCaptionIndex
                            let activeSeg = activeIdx.map { session.transcript[$0] }
                            let nextSeg = activeIdx.flatMap { ($0 + 1) < session.transcript.count ? session.transcript[$0 + 1] : nil }
                            let liveCaptionText: String = {
                                if !recorder.transcriber.livePartialText.isEmpty {
                                    return recorder.transcriber.livePartialText
                                }
                                return recorder.liveSegments.last?.text ?? "Listening to YouTube audio..."
                            }()

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    if isCapturingYouTube {
                                        Text("LIVE · \(recorder.transcriber.localeIdentifier)")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color(red: 0.95, green: 0.42, blue: 0.36))
                                        Spacer()
                                        Text(TimecodeFormatter.format(ytCaptureStartOffset + recorder.elapsed, showTenths: true))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(Color.white.opacity(0.65))
                                    } else if let seg = activeSeg {
                                        if let spkId = seg.speakerId {
                                            Text(spkId)
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.white)
                                                .frame(width: 20, height: 20)
                                                .background(speakerColor(for: spkId), in: Circle())
                                        }
                                        Text(seg.speakerLabel)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color.white.opacity(0.85))
                                        if let est = seg.voiceEstimate {
                                            Text(est.shortLabel)
                                                .font(.caption2)
                                                .foregroundStyle(Color.white.opacity(0.62))
                                        }
                                        Spacer()
                                        Text(TimecodeFormatter.format(seg.startTime, showTenths: true))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(Color.white.opacity(0.65))
                                    } else {
                                        Text("CC")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color.white.opacity(0.7))
                                        Spacer()
                                        Text(TimecodeFormatter.format(activePlaybackTime, showTenths: true))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(Color.white.opacity(0.65))
                                    }
                                }

                                Text(isCapturingYouTube ? liveCaptionText : (activeSeg?.text ?? L("cc.waiting")))
                                    .font(.title3.weight(.medium))
                                    .foregroundStyle(.white)
                                    .lineSpacing(4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .animation(.easeInOut(duration: 0.16), value: isCapturingYouTube ? liveCaptionText : (activeSeg?.id ?? ""))

                                if let next = nextSeg {
                                    HStack(spacing: 6) {
                                        Text("Next:")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.white.opacity(0.48))
                                        Text(next.text)
                                            .font(.caption)
                                            .foregroundStyle(Color.white.opacity(0.60))
                                            .lineLimit(1)
                                    }
                                }

                                HStack(spacing: 12) {
                                    Button {
                                        let targetIdx = max(0, (activeIdx ?? 0) - 1)
                                        if targetIdx < session.transcript.count {
                                            recorder.seek(to: session.transcript[targetIdx].startTime, in: session)
                                            ytSeekTrigger += 1
                                        }
                                    } label: {
                                        Label("Prev", systemImage: "chevron.left")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color.white.opacity(0.88))
                                            .frame(minHeight: 36)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()

                                    Button {
                                        let targetIdx = min(session.transcript.count - 1, (activeIdx ?? -1) + 1)
                                        if targetIdx >= 0 && targetIdx < session.transcript.count {
                                            recorder.seek(to: session.transcript[targetIdx].startTime, in: session)
                                            ytSeekTrigger += 1
                                        }
                                    } label: {
                                        Label("Next", systemImage: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color.white.opacity(0.88))
                                            .frame(minHeight: 36)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(14)
                            .background(Color(red: 0.08, green: 0.09, blue: 0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }

                // Visual Speech & Movement Seek Timeline with dedicated Scanned/Scanning Progress Track
                ActivityTimelineView(
                    samples: session.activitySamples,
                    spikes: visibleSpikes,
                    bookmarks: session.bookmarks,
                    duration: session.duration,
                    currentTime: isCapturingYouTube ? max(activePlaybackTime, ytCaptureStartOffset + recorder.elapsed) : activePlaybackTime,
                    isPlaying: isCapturingYouTube || isPlayingThisSession,
                    isLiveRecording: false,
                    filter: $filter,
                    skipSilence: $recorder.skipSilenceEnabled,
                    playbackRate: recorder.playbackRate,
                    scannedRanges: session.youtubeVideoId != nil ? scannedRanges : [],
                    activeScanRange: activeScanRange,
                    onSeek: { t in
                        let wasScanning = isCapturingYouTube
                        if wasScanning && abs(t - (ytCaptureStartOffset + recorder.elapsed)) > 2.5 {
                            finishYouTubeScan(pauseVideo: false)
                        }
                        recorder.seek(to: t, in: session)
                        ytSeekTrigger += 1
                        if wasScanning && ytAutoScanOnPlay && !isTimeAlreadyScanned(t) {
                            beginYouTubeScan(from: t, triggerPlay: true)
                        }
                    },
                    onTogglePlay: {
                        if session.youtubeVideoId != nil {
                            if isCapturingYouTube {
                                finishYouTubeScan(pauseVideo: true)
                                recorder.pausePlayback()
                            } else if isPlayingThisSession {
                                ytPauseTrigger += 1
                                recorder.pausePlayback()
                            } else if ytAutoScanOnPlay && !isTimeAlreadyScanned(activePlaybackTime) && !isMostlyScanned {
                                // Unscanned YouTube region: scan directly from YouTube App Audio starting at seek position
                                beginYouTubeScan(from: activePlaybackTime, triggerPlay: true)
                            } else {
                                // Already scanned / saved recording: JUST PLAY cleanly (zero mic, zero ReplayKit)!
                                ytPlayTrigger += 1
                            }
                        } else {
                            recorder.loadAndTogglePlay(session: session)
                        }
                    },
                    onPrevSpike: {
                        recorder.jumpToPreviousActivity(in: session, kindFilter: filter.activityKind)
                        ytSeekTrigger += 1
                    },
                    onNextSpike: {
                        recorder.jumpToNextActivity(in: session, kindFilter: filter.activityKind)
                        ytSeekTrigger += 1
                    },
                    onCycleRate: {
                        if let idx = rates.firstIndex(of: recorder.playbackRate) {
                            recorder.setPlaybackRate(rates[(idx + 1) % rates.count])
                        } else {
                            recorder.setPlaybackRate(1.0)
                        }
                    },
                    onBookmark: {
                        let t = activePlaybackTime
                        _ = store.addBookmark(
                            sessionId: session.id,
                            time: t,
                            note: "Marked at \(TimecodeFormatter.format(t, showTenths: true))"
                        )
                    }
                )

                // Real-time Playback Enhancement (Voice Focus / Noise Reduction / Spatial 3D HRTF)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(L("detail.playback_dsp"), systemImage: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(recorder.playbackEnhancement.title)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.tint)
                    }

                    Picker("Playback Audio Enhancement", selection: Binding(
                        get: { recorder.playbackEnhancement },
                        set: { recorder.setPlaybackEnhancement($0) }
                    )) {
                        ForEach(PlaybackEnhancementMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                // On-Demand Post-Recording Snoring & Breathing-Pause (Possible Apnea Indicator) Scanner
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(L("sleep.title"), systemImage: "bed.double.fill")
                            .font(.headline)
                        Spacer()
                        Button {
                            runOnDemandSleepScan()
                        } label: {
                            if isScanningSleep {
                                HStack(spacing: 6) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text(L("sleep.scanning"))
                                }
                                .font(.caption.weight(.semibold))
                            } else {
                                Label(
                                    session.sleepReport == nil ? L("sleep.scan") : L("sleep.rescan"),
                                    systemImage: "waveform.path.ecg"
                                )
                                .font(.caption.weight(.semibold))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isScanningSleep)
                    }

                    if let sleep = session.sleepReport {
                        if sleep.hasFindings {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L("sleep.snores"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("\(sleep.snoreCount) (\(Int(sleep.totalSnoreSeconds))s)")
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                }
                                Divider().frame(height: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L("sleep.pauses"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(sleep.pauseCount > 0 ? "\(sleep.pauseCount) (max \(Int(sleep.longestPauseSeconds))s)" : "0")
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(sleep.pauseCount > 0 ? Color.accentColor : Color.primary)
                                }
                            }

                            if !sleep.breathingPauses.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(sleep.breathingPauses) { pause in
                                        Button {
                                            recorder.seek(to: max(0, pause.startTime - 2.0), in: session)
                                        } label: {
                                            HStack {
                                                Image(systemName: pause.followedByRecoveryGasp ? "exclamationmark.triangle.fill" : "pause.circle.fill")
                                                    .foregroundStyle(.tint)
                                                VStack(alignment: .leading, spacing: 1) {
                                                    Text("\(pause.severity.label) · \(Int(pause.durationSeconds))s")
                                                        .font(.caption.weight(.semibold))
                                                    Text("\(TimecodeFormatter.format(pause.startTime)) – \(TimecodeFormatter.format(pause.endTime))")
                                                        .font(.caption2.monospacedDigit())
                                                        .foregroundStyle(.secondary)
                                                }
                                                Spacer()
                                                Image(systemName: "play.circle")
                                                    .foregroundStyle(.secondary)
                                            }
                                            .padding(9)
                                            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            if !sleep.snoreEvents.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(sleep.snoreEvents.prefix(20)) { snore in
                                            Button {
                                                recorder.seek(to: snore.startTime, in: session)
                                            } label: {
                                                HStack(spacing: 5) {
                                                    Text("Snore \(snore.intensity.label)")
                                                    Text(TimecodeFormatter.format(snore.startTime))
                                                        .monospacedDigit()
                                                        .foregroundStyle(.secondary)
                                                }
                                                .font(.caption.weight(.medium))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(Color(.tertiarySystemGroupedBackground), in: Capsule())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        } else {
                            Text(L("sleep.none"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Text(L("sleep.disclaimer"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(hasScannedSleep ? L("sleep.none") : L("sleep.prompt"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                // Speaker Diarization & Participant Summary Strip (A, B, C... + 男/女/中性)
                if !session.speakers.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(session.participantSummary.conciseLabel, systemImage: "person.2.wave.2.fill")
                                .font(.headline)
                            Spacer()
                            if selectedSpeakerId != nil {
                                Button("Show All") {
                                    selectedSpeakerId = nil
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(session.speakers) { spk in
                                    let isSelected = selectedSpeakerId == spk.id
                                    Button {
                                        selectedSpeakerId = isSelected ? nil : spk.id
                                    } label: {
                                        HStack(spacing: 7) {
                                            Text(spk.id)
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                                .frame(width: 22, height: 22)
                                                .background(speakerColor(for: spk.id), in: Circle())

                                            VStack(alignment: .leading, spacing: 1) {
                                                HStack(spacing: 5) {
                                                    Text(spk.displayName)
                                                        .font(.caption.weight(.semibold))
                                                    Text(spk.voiceEstimate.shortLabel)
                                                        .font(.caption2.weight(.medium))
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1)
                                                        .background(speakerColor(for: spk.id).opacity(0.16), in: Capsule())
                                                }
                                                Text("~\(Int(spk.averagePitchHz)) Hz · \(Int(spk.speakingSeconds))s")
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color(.secondarySystemGroupedBackground))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                // Detected Speech & Movement Spikes quick jump chips
                if !visibleSpikes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Detected Activity Peaks")
                            .font(.headline)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(visibleSpikes) { spike in
                                    Button {
                                        recorder.seek(to: spike.startTime, in: session)
                                        ytSeekTrigger += 1
                                    } label: {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(spike.kind == .speech ? Color(red: 0.84, green: 0.23, blue: 0.18) : Color(red: 0.78, green: 0.48, blue: 0.10))
                                                .frame(width: 8, height: 8)
                                            Text(spike.label)
                                            Text(TimecodeFormatter.format(spike.startTime))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                // Synchronized Transcript Ledger
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(L("detail.transcript"))
                            .font(.headline)
                        Spacer()
                        if session.audioFileName != nil || session.youtubeVideoId != nil {
                            Menu {
                                if session.audioFileName != nil {
                                    Button("Auto-Detect Language (Recommended)") {
                                        retranscribe(locale: nil)
                                    }
                                    Divider()
                                    Button("English (en-US)") { retranscribe(locale: "en-US") }
                                    Button("繁體中文 (zh-TW)") { retranscribe(locale: "zh-TW") }
                                    Button("简体中文 (zh-CN)") { retranscribe(locale: "zh-CN") }
                                    Button("日本語 (ja-JP)") { retranscribe(locale: "ja-JP") }
                                    Button("한국어 (ko-KR)") { retranscribe(locale: "ko-KR") }
                                    Divider()
                                }
                                Button(role: .destructive) {
                                    clearAndRescanSession()
                                } label: {
                                    Label("Clear Transcript & Re-Scan", systemImage: "arrow.counterclockwise")
                                }
                            } label: {
                                Label(
                                    (isRetranscribing || store.refiningSessionIds.contains(session.id)) ? "Refining..." : L("detail.retranscribe"),
                                    systemImage: "waveform.and.magnifyingglass"
                                )
                                .font(.caption.weight(.semibold))
                            }
                            .disabled(isRetranscribing || store.refiningSessionIds.contains(session.id))
                        }
                        Text("\(filteredSegments.count) lines")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if store.refiningSessionIds.contains(session.id) {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Refining transcript accuracy with Apple SpeechAnalyzer...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if let msg = retranscribeMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if filteredSegments.isEmpty {
                        ContentUnavailableView(
                            "No Transcript Segments",
                            systemImage: "text.magnifyingglass",
                            description: Text(searchQuery.isEmpty ? "Record with on-device speech recognition enabled to see time-synced transcripts." : "No lines matched \"\(searchQuery)\".")
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(filteredSegments) { segment in
                                transcriptRow(segment)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .searchable(text: $searchQuery, prompt: "Search transcript or speaker")
    }

    /// Starts incremental live scanning from the user's current seek position (`offset`)
    /// by directly tapping in-app YouTube audio output via Apple ReplayKit (`.audioApp`, mic OFF).
    /// Never wipes out previously scanned parts of the video!
    private func beginYouTubeScan(from offset: Double, triggerPlay: Bool) {
        guard !isCapturingYouTube else { return }
        ytCaptureStartOffset = max(0, offset)
        isCapturingYouTube = true
        let baseCoverage = RecordingStore.scannedCoverageFraction(for: session)
        store.setProgress(
            sessionId: session.id,
            label: "Scanning YouTube from \(TimecodeFormatter.format(ytCaptureStartOffset))",
            fraction: baseCoverage,
            detail: "Starting direct YouTube App Audio capture..."
        )

        let candidates = SpeechLocaleChoice.prioritizedLocales(uiLanguage: uiLanguage)
        let primaryLocale = speechChoice.resolvedLocaleIdentifier(uiLanguage: uiLanguage)
        Task {
            // 1. Capture pure digital YouTube app audio output directly via ReplayKit (.audioApp, mic OFF)
            await recorder.startAppAudioCapture(
                title: session.title,
                localeIdentifier: primaryLocale,
                autoDetectLanguage: speechChoice == .auto,
                candidateLocales: candidates
            )
            // 2. Trigger YouTube playVideo() AFTER capture session is active so iOS never interrupts WKWebView
            if triggerPlay {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if isCapturingYouTube {
                    ytPlayTrigger += 1
                }
            }
        }
    }

    /// Finalizes the currently scanned span `[offset, offset + duration]`, marks it on the Scanned Progress Bar,
    /// and runs background iOS 26+ SpeechAnalyzer refinement while preserving all other scanned spans.
    private func finishYouTubeScan(pauseVideo: Bool) {
        guard isCapturingYouTube else { return }
        isCapturingYouTube = false
        if pauseVideo {
            ytPauseTrigger += 1
        }
        let offset = ytCaptureStartOffset
        guard let captured = recorder.stopRecording() else { return }
        let spanEnd = offset + captured.duration
        completedScanRanges.append(offset...max(offset + 0.5, spanEnd))

        let shiftedLiveSegments = captured.transcript.map { seg -> TranscriptSegment in
            var copy = seg
            copy.startTime += offset
            copy.endTime += offset
            return copy
        }
        let shiftedSamples = captured.activitySamples.enumerated().map { idx, s in
            ActivitySample(
                id: idx,
                time: s.time + offset,
                rmsDb: s.rmsDb,
                peakDb: s.peakDb,
                level: s.level,
                kind: s.kind,
                speakerId: s.speakerId
            )
        }

        // Save ONLY transcript + timeline + speakers (never persist downloaded YouTube audio on disk;
        // playback in Details streams the exact seeked segment live from YouTubePlayerView).
        store.mergeTranscriptRange(
            sessionId: session.id,
            audioFileName: nil,
            duration: spanEnd,
            localeIdentifier: captured.localeIdentifier,
            speakers: captured.speakers,
            newSamples: shiftedSamples,
            newSegments: shiftedLiveSegments,
            replaceStart: offset,
            replaceEnd: spanEnd
        )

        guard let scratchPath = captured.audioFileName else {
            store.clearProgress(sessionId: session.id)
            return
        }
        let scratchURL = scratchPath.hasPrefix("/")
            ? URL(fileURLWithPath: scratchPath)
            : recorder.audioDirectoryURL().appendingPathComponent(scratchPath)

        guard captured.duration >= 1.2, FileManager.default.fileExists(atPath: scratchURL.path) else {
            try? FileManager.default.removeItem(at: scratchURL)
            store.clearProgress(sessionId: session.id)
            return
        }

        let shouldAuto = (speechChoice == .auto)
        let preferredLocales = shouldAuto
            ? SpeechLocaleChoice.prioritizedLocales(uiLanguage: uiLanguage)
            : [speechChoice.resolvedLocaleIdentifier(uiLanguage: uiLanguage)]

        store.refiningSessionIds.insert(session.id)
        store.setProgress(
            sessionId: session.id,
            label: "Refining scanned segment (\(TimecodeFormatter.format(offset))–\(TimecodeFormatter.format(spanEnd)))...",
            fraction: nil,
            detail: "Running Apple SpeechAnalyzer accuracy pass"
        )
        Task {
            defer {
                // Always delete temporary YouTube audio scratch file right after ASR finishes!
                try? FileManager.default.removeItem(at: scratchURL)
                store.refiningSessionIds.remove(session.id)
                store.clearProgress(sessionId: session.id)
            }
            let result = await SpeechTranscriber.transcribeFileAutoDetect(
                url: scratchURL,
                preferredLocales: preferredLocales,
                autoDetect: shouldAuto,
                activitySamples: captured.activitySamples,
                speakers: captured.speakers
            )
            if !result.segments.isEmpty {
                let shiftedRefined = result.segments.map { seg -> TranscriptSegment in
                    var copy = seg
                    copy.startTime += offset
                    copy.endTime += offset
                    return copy
                }
                store.mergeTranscriptRange(
                    sessionId: session.id,
                    localeIdentifier: result.detectedLocale,
                    newSegments: shiftedRefined,
                    replaceStart: offset,
                    replaceEnd: spanEnd
                )
            }
        }
    }

    private func clearAndRescanSession() {
        if isCapturingYouTube {
            finishYouTubeScan(pauseVideo: true)
        }
        completedScanRanges = []
        retranscribeMessage = nil
        store.clearTranscriptForRescan(sessionId: session.id)

        if session.audioFileName != nil {
            // Local recording: immediately re-run full-file SpeechAnalyzer with auto language detection
            retranscribe(locale: nil)
        } else if session.youtubeVideoId != nil {
            // YouTube session: cleared to 0% scanned — enable Auto-Scan and start scanning from current seek position!
            ytAutoScanOnPlay = true
            retranscribeMessage = "Cleared transcript. Scanning fresh from \(TimecodeFormatter.format(activePlaybackTime))..."
            beginYouTubeScan(from: activePlaybackTime, triggerPlay: true)
        }
    }

    private func runOnDemandSleepScan() {
        isScanningSleep = true
        Task {
            let report = await recorder.scanSnoringAndBreathingPauses(for: session)
            store.updateSleepReport(sessionId: session.id, report: report)
            hasScannedSleep = true
            isScanningSleep = false
        }
    }

    private func retranscribe(locale: String?) {
        guard let fileName = session.audioFileName else { return }
        let fileURL = recorder.audioDirectoryURL().appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            retranscribeMessage = "Audio file not found on device."
            return
        }
        let autoDetect = (locale == nil)
        let preferredLocales = autoDetect
            ? SpeechLocaleChoice.prioritizedLocales(uiLanguage: uiLanguage)
            : [locale!]

        isRetranscribing = true
        retranscribeMessage = autoDetect
            ? "Auto-detecting spoken language & running full-file Apple SpeechAnalyzer..."
            : "Running full-file Apple SpeechAnalyzer (\(locale!))..."
        store.setProgress(
            sessionId: session.id,
            label: autoDetect ? "Auto-detecting language & transcribing..." : "Transcribing (\(locale!))...",
            fraction: nil
        )

        Task {
            defer { store.clearProgress(sessionId: session.id) }
            _ = await recorder.transcriber.requestAuthorization()
            let result = await SpeechTranscriber.transcribeFileAutoDetect(
                url: fileURL,
                preferredLocales: preferredLocales,
                autoDetect: autoDetect,
                activitySamples: session.activitySamples,
                speakers: session.speakers
            )
            isRetranscribing = false
            if result.segments.isEmpty {
                retranscribeMessage = "No speech recognized. Try choosing another language."
            } else {
                store.replaceTranscript(
                    sessionId: session.id,
                    segments: result.segments,
                    localeIdentifier: result.detectedLocale
                )
                retranscribeMessage = "Updated \(result.segments.count) lines via \(result.engineName) (\(result.detectedLocale))."
            }
        }
    }

    private func speakerColor(for id: String) -> Color {
        switch id {
        case "A": return Color(red: 0.17, green: 0.37, blue: 0.54)
        case "B": return Color(red: 0.72, green: 0.27, blue: 0.36)
        case "C": return Color(red: 0.16, green: 0.50, blue: 0.36)
        case "D": return Color(red: 0.62, green: 0.41, blue: 0.14)
        default: return Color.accentColor
        }
    }

    private func transcriptRow(_ segment: TranscriptSegment) -> some View {
        let isActive = activePlaybackTime >= segment.startTime && activePlaybackTime <= segment.endTime + 0.4
        let seamColor: Color = isActive
            ? .accentColor
            : (segment.kind == .ambientMotion ? Color(red: 0.78, green: 0.48, blue: 0.10) : Color(red: 0.84, green: 0.23, blue: 0.18))

        return HStack(alignment: .top, spacing: 12) {
            Button {
                recorder.seek(to: segment.startTime, in: session)
                ytSeekTrigger += 1
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Text(TimecodeFormatter.format(segment.startTime, showTenths: true))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 56, alignment: .leading)

                    RoundedRectangle(cornerRadius: 2)
                        .fill(seamColor)
                        .frame(width: 4)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            if let spkId = segment.speakerId {
                                Text(spkId)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 18, height: 18)
                                    .background(speakerColor(for: spkId), in: Circle())
                            }
                            Text(segment.speakerLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tint)
                            if let est = segment.voiceEstimate {
                                Text(est.shortLabel)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(segment.kind.label)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(segment.text)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)

            Button {
                store.toggleSegmentBookmark(sessionId: session.id, segmentId: segment.id)
            } label: {
                Image(systemName: segment.isBookmarked ? "bookmark.fill" : "bookmark")
                    .foregroundStyle(segment.isBookmarked ? Color.accentColor : Color.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(segment.isBookmarked ? "Remove bookmark" : "Bookmark segment")
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.10) : Color(.secondarySystemGroupedBackground))
        )
    }
}
