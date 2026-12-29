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
    @State private var showRescanLanguageSheet: Bool = false
    @State private var languagePickerSegment: TranscriptSegment? = nil
    @State private var rescanningSegmentId: String? = nil
    @State private var editingSpeaker: SpeakerProfile? = nil
    @State private var isSelectionMode: Bool = false
    @State private var selectedSegmentIds: Set<String> = []
    @State private var showBatchLanguageSheet: Bool = false
    @State private var customScanLocales: [String]? = nil
    @State private var customBilingualMode: Bool = false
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
                                Label(L("detail.lock_now"), systemImage: "lock.fill")
                            }
                        }
                        Button(role: .destructive) {
                            Task {
                                let ok = await passkeyManager.authorize(
                                    reason: "\(L("detail.remove_passkey")) — \(session.title)"
                                )
                                if ok {
                                    store.setPasskeyProtection(sessionId: session.id, enabled: false)
                                }
                            }
                        } label: {
                            Label(L("detail.remove_passkey"), systemImage: "lock.slash")
                        }
                    } else {
                        Button {
                            Task {
                                let ok = await passkeyManager.authorize(
                                    reason: "\(L("detail.require_passkey")) — \(session.title)"
                                )
                                if ok {
                                    recorder.pausePlayback()
                                    store.setPasskeyProtection(sessionId: session.id, enabled: true)
                                    passkeyManager.lock(sessionId: session.id)
                                }
                            }
                        } label: {
                            Label(L("detail.require_passkey"), systemImage: "person.badge.key.fill")
                        }
                    }
                } label: {
                    Label(
                        L("detail.passkey_required"),
                        systemImage: session.isPasskeyProtected ? (isLocked ? "lock.fill" : "lock.open.fill") : "lock.open"
                    )
                }

                if !isLocked {
                    Menu {
                        Button {
                            showRescanLanguageSheet = true
                        } label: {
                            Label(L("rescan.pick_languages"), systemImage: "globe")
                        }
                        Button {
                            clearAndRescanSession()
                        } label: {
                            Label(L("list.clear_rescan"), systemImage: "arrow.counterclockwise")
                        }
                        Button {
                            showExportSheet = true
                        } label: {
                            Label(L("detail.export_md"), systemImage: "square.and.arrow.up")
                        }
                        Divider()
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label(L("list.delete_recording"), systemImage: "trash")
                        }
                    } label: {
                        Label(L("common.more"), systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .sheet(isPresented: $showRescanLanguageSheet) {
            RescanLanguageSheetView(
                initialLocales: customScanLocales ?? [
                    uiLanguage.inferredSpeechLocale().rawValue,
                    "en-US"
                ],
                onStartRescan: { selectedLocales, bilingualMode, clearFirst in
                    runMultiLanguageRescan(
                        locales: selectedLocales,
                        bilingualChunkScan: bilingualMode,
                        clearFirst: clearFirst
                    )
                }
            )
        }
        .sheet(item: $languagePickerSegment) { targetSeg in
            RescanLanguageSheetView(
                initialLocales: [targetSeg.localeIdentifier ?? session.localeIdentifier],
                singleSelectMode: true,
                onStartRescan: { selectedLocales, _, _ in
                    if let chosen = selectedLocales.first {
                        retranscribeSingleSegment(targetSeg, locale: chosen)
                    }
                }
            )
        }
        .sheet(isPresented: $showBatchLanguageSheet) {
            RescanLanguageSheetView(
                initialLocales: [session.localeIdentifier],
                singleSelectMode: true,
                onStartRescan: { selectedLocales, _, _ in
                    if let chosen = selectedLocales.first {
                        batchRetranscribeSelected(locale: chosen)
                    }
                }
            )
        }
        .sheet(item: $editingSpeaker) { spk in
            let linkedPerson = spk.personId.flatMap { pid in store.voicePeople.first(where: { $0.id == pid }) }
            SpeakerEditorSheetView(
                initialName: spk.displayName,
                fallbackCode: spk.id,
                voiceEstimate: spk.voiceEstimate,
                avatarSymbol: spk.avatarSymbol ?? linkedPerson?.avatarSymbol,
                avatarImageFileName: spk.avatarImageFileName ?? linkedPerson?.avatarImageFileName,
                preferredLocales: spk.preferredLocales ?? linkedPerson?.habitualLocales ?? [],
                learnedUsageCounts: linkedPerson?.languageUsageCounts ?? [:],
                tintColor: speakerColor(for: spk.id),
                store: store
            ) { name, voice, symbol, imageFileName, preferredLocales, clearPhoto in
                store.updateSpeakerProfile(
                    sessionId: session.id,
                    speakerId: spk.id,
                    name: name,
                    voiceEstimate: voice,
                    avatarSymbol: symbol,
                    avatarImageFileName: imageFileName,
                    preferredLocales: preferredLocales,
                    clearPhoto: clearPhoto
                )
            }
        }
        .confirmationDialog(
            "\(L("list.delete_recording")) \"\(session.title)\"?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(L("list.delete_recording"), role: .destructive) {
                if isCapturingYouTube {
                    finishYouTubeScan(pauseVideo: true)
                }
                if recorder.playingSessionId == session.id {
                    recorder.stopPlayback()
                }
                store.delete(id: session.id)
                dismiss()
            }
            Button(L("common.cancel"), role: .cancel) {}
        } message: {
            Text(L("detail.delete_confirm_msg"))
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
                .navigationTitle(L("detail.export_title"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("common.done")) { showExportSheet = false }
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
                Text(L("detail.passkey_required"))
                    .font(.title3.weight(.semibold))
                Text(L("detail.passkey_desc"))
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
                        reason: "\(L("detail.unlock")) — \(session.title)",
                        sessionId: session.id
                    )
                }
            } label: {
                Label(L("detail.unlock"), systemImage: "faceid")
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

    private func speakerProfile(for segment: TranscriptSegment) -> SpeakerProfile? {
        if let sid = segment.speakerId, let match = session.speakers.first(where: { $0.id == sid }) {
            return match
        }
        if let pid = segment.personId, let match = session.speakers.first(where: { $0.personId == pid }) {
            return match
        }
        return nil
    }

    private var unlockedContentView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20, pinnedViews: [.sectionHeaders]) {
                // Header metadata
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        if session.isSample {
                            Text(L("common.sample"))
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.secondary.opacity(0.16), in: Capsule())
                        }
                        let modeLabel = ReVoxL10n.audioModeLabel(session.audioCaptureMode, language: uiLanguage)
                        Label(
                            session.channelCount >= 2 ? "\(modeLabel) · \(session.channelCount)ch" : modeLabel,
                            systemImage: session.audioCaptureMode == .spatialAudio ? "airpodspro" : "waveform"
                        )
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())

                        Button {
                            showRescanLanguageSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "globe")
                                    .font(.caption2)
                                Text(session.localeIdentifier)
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                            .foregroundStyle(.tint)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("segment.edit_lang_tap"))

                        if session.isPasskeyProtected {
                            Label(L("detail.passkey_unlocked"), systemImage: "lock.open.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tint)
                        }
                        Spacer()
                        Text("\(Int(session.speechRatio * 100))% \(L("detail.speech_ratio"))")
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
                            Button(L("common.edit")) {
                                draftPlaceName = loc.placeName
                                showEditPlaceAlert = true
                            }
                            .font(.caption.weight(.semibold))
                        } else {
                            Text(L("detail.no_location"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(L("detail.add_place")) {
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
                .alert(L("detail.tag_place_title"), isPresented: $showEditPlaceAlert) {
                    TextField(L("places.location"), text: $draftPlaceName)
                    Button(L("common.cancel"), role: .cancel) {}
                    Button(L("common.save")) {
                        let trimmed = draftPlaceName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        let base = session.location
                        store.updateLocation(
                            sessionId: session.id,
                            location: RecordingLocation(
                                latitude: base?.latitude ?? 0,
                                longitude: base?.longitude ?? 0,
                                placeName: trimmed,
                                locality: base?.locality ?? "",
                                administrativeArea: base?.administrativeArea,
                                country: base?.country
                            )
                        )
                    }
                } message: {
                    Text(L("detail.tag_place_msg"))
                }

                // Live Model Download / Transcription / YouTube Scan Progress Banner on Details Page
                if let dl = store.modelDownload {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(.tint)
                            Text("\(L("list.downloading_model")) (\(dl.locale))")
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
                                Text(coverage == 0 ? L("detail.not_scanned_title") : L("detail.yt_scan_progress"))
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Text("\(Int((coverage * 100).rounded()))%")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: coverage)
                                .tint(Color(red: 0.16, green: 0.62, blue: 0.56))
                            Text(L("detail.yt_scan_hint"))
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
                            Label(L("detail.yt_input"), systemImage: "play.rectangle.fill")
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
                                        ? L("timeline.scanning")
                                        : (isMostlyScanned ? L("timeline.scanned") : (ytAutoScanOnPlay ? L("detail.scan_unscanned") : L("detail.scan_off"))),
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

                            Button(showYouTubeVideo ? L("detail.hide_video") : L("detail.show_video")) {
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
                                if !recorder.livePartialTranscript.isEmpty {
                                    return "\(recorder.livePartialTranscript) ▍"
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
                                        if let spk = speakerProfile(for: seg) {
                                            SpeakerAvatarView(speaker: spk, size: 22)
                                        } else if let spkId = seg.speakerId {
                                            SpeakerAvatarView(fallbackText: spkId, tintColor: speakerColor(for: spkId), size: 22)
                                        }
                                        Text(seg.speakerLabel)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color.white.opacity(0.85))
                                        if let est = seg.voiceEstimate {
                                            Text(ReVoxL10n.voiceLabel(est, language: uiLanguage))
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
                                        Text("\(L("common.next")):")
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
                                        Label(L("common.prev"), systemImage: "chevron.left")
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
                                        Label(L("common.next"), systemImage: "chevron.right")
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
                        Text(ReVoxL10n.playbackDSPTitle(recorder.playbackEnhancement, language: uiLanguage))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.tint)
                    }

                    Picker(L("detail.playback_dsp"), selection: Binding(
                        get: { recorder.playbackEnhancement },
                        set: { recorder.setPlaybackEnhancement($0) }
                    )) {
                        ForEach(PlaybackEnhancementMode.allCases, id: \.self) { mode in
                            Text(ReVoxL10n.playbackDSPTitle(mode, language: uiLanguage)).tag(mode)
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
                                            SpeakerAvatarView(speaker: spk, size: 28)

                                            VStack(alignment: .leading, spacing: 1) {
                                                HStack(spacing: 5) {
                                                    Text(spk.displayName)
                                                        .font(.caption.weight(.semibold))
                                                    Text(ReVoxL10n.voiceLabel(spk.voiceEstimate, language: uiLanguage))
                                                        .font(.caption2.weight(.medium))
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1)
                                                        .background(speakerColor(for: spk.id).opacity(0.16), in: Capsule())
                                                }
                                                Text("~\(Int(spk.averagePitchHz)) Hz · \(Int(spk.speakingSeconds))s")
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                            }

                                            Button {
                                                editingSpeaker = spk
                                            } label: {
                                                Image(systemName: "pencil.circle.fill")
                                                    .font(.subheadline)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel(L("speaker.edit_profile"))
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
                                    .contextMenu {
                                        Button {
                                            editingSpeaker = spk
                                        } label: {
                                            Label(L("speaker.edit_profile"), systemImage: "person.crop.circle.badge.checkmark")
                                        }
                                        Button {
                                            selectedSpeakerId = isSelected ? nil : spk.id
                                        } label: {
                                            Label(isSelected ? L("speaker.filter_all") : "\(L("filter.people")): \(spk.displayName)", systemImage: "line.3.horizontal.decrease.circle")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Detected Speech & Movement Spikes quick jump chips
                if !visibleSpikes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("detail.peaks"))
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

                // Synchronized Transcript Ledger with Sticky Search + Speaker Filter Chips + Multi-Select
                Section {
                    if store.refiningSessionIds.contains(session.id) {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text(L("detail.refining"))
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
                            L("detail.no_segments_title"),
                            systemImage: "text.magnifyingglass",
                            description: Text(L("detail.no_segments_desc"))
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else {
                        ForEach(filteredSegments) { segment in
                            transcriptRow(segment)
                        }
                    }
                } header: {
                    stickyTranscriptHeaderView
                }
            }
            .padding(.horizontal)
            .padding(.top)
            .padding(.bottom, isSelectionMode ? 88 : 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isSelectionMode {
                batchSelectionToolbar
            }
        }
    }

    /// Sticky header pinned during transcript scroll: shared Search/Filter input + Speaker Filter Chips + Multi-Select toggle.
    private var stickyTranscriptHeaderView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(L("detail.transcript"))
                    .font(.headline)

                Text(
                    filteredSegments.count == session.transcript.count
                        ? "\(session.transcript.count) \(L("common.lines"))"
                        : "\(filteredSegments.count)/\(session.transcript.count) \(L("common.lines"))"
                )
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

                Spacer()

                if !session.transcript.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isSelectionMode.toggle()
                            if !isSelectionMode {
                                selectedSegmentIds.removeAll()
                            }
                        }
                    } label: {
                        Label(
                            isSelectionMode ? L("common.done") : L("multiselect.select"),
                            systemImage: isSelectionMode ? "checkmark.circle.fill" : "checklist"
                        )
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            isSelectionMode ? Color.accentColor.opacity(0.20) : Color(.secondarySystemFill),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }

                if session.audioFileName != nil || session.youtubeVideoId != nil {
                    Menu {
                        Button {
                            showRescanLanguageSheet = true
                        } label: {
                            Label(L("rescan.pick_languages"), systemImage: "globe")
                        }
                        if session.audioFileName != nil {
                            Button {
                                runContextAndSpeakerAutoRefine()
                            } label: {
                                Label(L("context.auto_refine"), systemImage: "sparkles")
                            }
                        }
                        Divider()
                        if session.audioFileName != nil {
                            Button(L("detail.auto_detect_rec")) {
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
                            Label(L("list.clear_rescan"), systemImage: "arrow.counterclockwise")
                        }
                    } label: {
                        Label(
                            (isRetranscribing || store.refiningSessionIds.contains(session.id)) ? "..." : L("detail.retranscribe"),
                            systemImage: "waveform.and.magnifyingglass"
                        )
                        .font(.caption.weight(.semibold))
                    }
                    .disabled(isRetranscribing || store.refiningSessionIds.contains(session.id))
                }
            }

            // Shared Sticky Search / Filter Field
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextField(L("detail.search_transcript"), text: $searchQuery)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            // Horizontal Sticky Speaker Filter Chips (Tap to filter; Long-press to edit name & avatar!)
            if !session.speakers.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        Button {
                            selectedSpeakerId = nil
                        } label: {
                            Text("\(L("speaker.filter_all")) (\(session.transcript.count))")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    selectedSpeakerId == nil ? Color.accentColor : Color(.secondarySystemFill),
                                    in: Capsule()
                                )
                                .foregroundStyle(selectedSpeakerId == nil ? .white : .primary)
                        }
                        .buttonStyle(.plain)

                        ForEach(session.speakers) { spk in
                            let isChosen = selectedSpeakerId == spk.id
                            Button {
                                selectedSpeakerId = isChosen ? nil : spk.id
                            } label: {
                                HStack(spacing: 5) {
                                    SpeakerAvatarView(speaker: spk, size: 18)
                                    Text(spk.displayName)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Text("\(spk.segmentCount)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(isChosen ? Color.white.opacity(0.8) : .secondary)
                                }
                                .padding(.leading, 5)
                                .padding(.trailing, 9)
                                .padding(.vertical, 5)
                                .background(
                                    isChosen ? speakerColor(for: spk.id) : Color(.secondarySystemFill),
                                    in: Capsule()
                                )
                                .foregroundStyle(isChosen ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    editingSpeaker = spk
                                } label: {
                                    Label(L("speaker.edit_profile"), systemImage: "person.crop.circle.badge.checkmark")
                                }
                            }
                        }
                    }
                }
            }

            // Quick Select-All-Filtered / Clear strip when in Multi-Select Mode
            if isSelectionMode {
                let filteredIds = Set(filteredSegments.map(\.id))
                let allFilteredSelected = !filteredIds.isEmpty && filteredIds.isSubset(of: selectedSegmentIds)
                HStack(spacing: 10) {
                    Button {
                        if allFilteredSelected {
                            selectedSegmentIds.subtract(filteredIds)
                        } else {
                            selectedSegmentIds.formUnion(filteredIds)
                        }
                    } label: {
                        Label(
                            allFilteredSelected ? L("multiselect.clear") : "\(L("multiselect.select_all")) (\(filteredSegments.count))",
                            systemImage: allFilteredSelected ? "minus.circle" : "checkmark.circle"
                        )
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Text("\(selectedSegmentIds.count) \(L("multiselect.selected_count"))")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 2)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    /// Sticky bottom batch action bar for multi-selected transcript segments (Re-Scan/Language & Assign Speaker).
    private var batchSelectionToolbar: some View {
        let count = selectedSegmentIds.count
        let nextLetter = RecordingStore.nextSpeakerLetter(for: session)
        return VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Text("\(count) \(L("multiselect.selected_count"))")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 56, alignment: .leading)

                Spacer(minLength: 4)

                // Batch Re-Scan / Change Language Menu
                Menu {
                    Section(L("segment.change_lang")) {
                        ForEach(SpeechLanguageOption.primaryOptions) { opt in
                            Button {
                                batchRetranscribeSelected(locale: opt.id)
                            } label: {
                                Text("\(opt.nativeName) (\(opt.id))")
                            }
                        }
                        Divider()
                        Button {
                            showBatchLanguageSheet = true
                        } label: {
                            Label(L("rescan.more_langs") + "...", systemImage: "globe")
                        }
                    }
                } label: {
                    Label(L("multiselect.batch_rescan"), systemImage: "globe")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color.accentColor.opacity(count > 0 ? 0.16 : 0.08), in: Capsule())
                }
                .disabled(count == 0 || isRetranscribing)

                // Batch Assign Speaker Menu
                Menu {
                    if !session.speakers.isEmpty {
                        Section(L("tab.people")) {
                            ForEach(session.speakers) { spk in
                                Button {
                                    store.reassignSegmentsSpeaker(
                                        sessionId: session.id,
                                        segmentIds: selectedSegmentIds,
                                        speakerId: spk.id,
                                        displayName: spk.displayName,
                                        personId: spk.personId,
                                        voiceEstimate: spk.voiceEstimate,
                                        pitchHz: spk.averagePitchHz,
                                        avatarSymbol: spk.avatarSymbol,
                                        avatarImageFileName: spk.avatarImageFileName
                                    )
                                } label: {
                                    Text("\(spk.id) · \(spk.displayName) (\(ReVoxL10n.voiceLabel(spk.voiceEstimate, language: uiLanguage)))")
                                }
                            }
                        }
                    }

                    let extraPeople = store.voicePeople.filter { p in
                        !session.speakers.contains(where: { $0.personId == p.id })
                    }
                    if !extraPeople.isEmpty {
                        Section(L("people.section")) {
                            ForEach(extraPeople) { person in
                                Button {
                                    store.reassignSegmentsSpeaker(
                                        sessionId: session.id,
                                        segmentIds: selectedSegmentIds,
                                        speakerId: nextLetter,
                                        displayName: person.name,
                                        personId: person.id,
                                        voiceEstimate: person.voiceEstimate,
                                        pitchHz: person.meanPitchHz,
                                        avatarSymbol: person.avatarSymbol,
                                        avatarImageFileName: person.avatarImageFileName
                                    )
                                } label: {
                                    Text("\(person.name) (\(ReVoxL10n.voiceLabel(person.voiceEstimate, language: uiLanguage)))")
                                }
                            }
                        }
                    }

                    Section(L("segment.new_speaker")) {
                        ForEach([VoiceGenderEstimate.male, .female, .neutral], id: \.self) { est in
                            Button {
                                store.reassignSegmentsSpeaker(
                                    sessionId: session.id,
                                    segmentIds: selectedSegmentIds,
                                    speakerId: nextLetter,
                                    displayName: "Speaker \(nextLetter)",
                                    personId: nil,
                                    voiceEstimate: est,
                                    pitchHz: est == .male ? 125 : (est == .female ? 215 : 170)
                                )
                            } label: {
                                Label("Speaker \(nextLetter) (\(ReVoxL10n.voiceLabel(est, language: uiLanguage)))", systemImage: "person.badge.plus")
                            }
                        }
                    }
                } label: {
                    Label(L("multiselect.batch_speaker"), systemImage: "person.2.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(count > 0 ? Color.accentColor : Color.secondary.opacity(0.25), in: Capsule())
                        .foregroundStyle(count > 0 ? .white : .secondary)
                }
                .disabled(count == 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(.ultraThinMaterial)
    }

    private func batchRetranscribeSelected(locale: String) {
        let targets = session.transcript.filter { selectedSegmentIds.contains($0.id) }
        guard !targets.isEmpty else { return }

        if let fileName = session.audioFileName {
            let fileURL = recorder.audioDirectoryURL().appendingPathComponent(fileName)
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                for seg in targets {
                    store.updateSegment(sessionId: session.id, segmentId: seg.id, localeIdentifier: locale)
                }
                return
            }
            isRetranscribing = true
            store.setProgress(
                sessionId: session.id,
                label: "\(L("segment.rescanning")) (0/\(targets.count) · \(locale))",
                fraction: 0.02
            )
            Task {
                defer {
                    isRetranscribing = false
                    rescanningSegmentId = nil
                    store.clearProgress(sessionId: session.id)
                }
                _ = await recorder.transcriber.requestAuthorization()
                for (idx, seg) in targets.enumerated() {
                    rescanningSegmentId = seg.id
                    store.setProgress(
                        sessionId: session.id,
                        label: "\(L("segment.rescanning")) (\(idx + 1)/\(targets.count) · \(locale))",
                        fraction: Double(idx) / Double(max(1, targets.count))
                    )
                    if let newText = await SpeechTranscriber.transcribeSegmentSlice(
                        url: fileURL,
                        startTime: seg.startTime,
                        endTime: seg.endTime,
                        localeIdentifier: locale
                    ) {
                        store.updateSegment(sessionId: session.id, segmentId: seg.id, text: newText, localeIdentifier: locale)
                    } else {
                        store.updateSegment(sessionId: session.id, segmentId: seg.id, localeIdentifier: locale)
                    }
                }
                retranscribeMessage = "Updated \(targets.count) segment(s) in \(locale)"
            }
        } else {
            for seg in targets {
                store.updateSegment(sessionId: session.id, segmentId: seg.id, localeIdentifier: locale)
            }
            if session.youtubeVideoId != nil, let first = targets.first {
                customScanLocales = [locale]
                customBilingualMode = false
                recorder.seek(to: first.startTime, in: session)
                ytSeekTrigger += 1
            }
            retranscribeMessage = "Tagged \(targets.count) segment(s) as \(locale)"
        }
    }

    /// Inspects every segment against its speaker's habitual languages + overall conversation context,
    /// retroactively re-transcribing any low-confidence or language-mismatched segments and keeping strictly higher-scoring text.
    private func runContextAndSpeakerAutoRefine() {
        guard let fileName = session.audioFileName else { return }
        let fileURL = recorder.audioDirectoryURL().appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }

        var speakerHabits: [String: [String]] = [:]
        for spk in session.speakers {
            let personHabits = spk.personId.flatMap { pid in store.voicePeople.first(where: { $0.id == pid })?.habitualLocales } ?? []
            let merged = (spk.preferredLocales ?? []) + personHabits.filter { !(spk.preferredLocales ?? []).contains($0) }
            if !merged.isEmpty {
                speakerHabits[spk.id] = merged
            }
        }

        let fallbacks = SpeechLocaleChoice.prioritizedLocales(uiLanguage: uiLanguage)
        let candidates = SpeakerLanguageContextEngine.retroactiveCorrectionCandidates(
            segments: session.transcript,
            sessionLocale: session.localeIdentifier,
            speakerHabitualLocales: speakerHabits,
            fallbackPriorities: fallbacks,
            maxCandidates: max(6, session.transcript.count)
        )
        guard !candidates.isEmpty else {
            retranscribeMessage = L("context.refined_badge") + " (0 needed)"
            return
        }

        isRetranscribing = true
        store.setProgress(
            sessionId: session.id,
            label: "\(L("context.auto_refine")) (0/\(candidates.count))",
            fraction: 0.02
        )
        Task {
            defer {
                isRetranscribing = false
                rescanningSegmentId = nil
                store.clearProgress(sessionId: session.id)
            }
            _ = await recorder.transcriber.requestAuthorization()
            var upgraded = 0
            for (idx, item) in candidates.enumerated() {
                let seg = item.segment
                rescanningSegmentId = seg.id
                store.setProgress(
                    sessionId: session.id,
                    label: "\(L("context.auto_refine")) (\(idx + 1)/\(candidates.count))",
                    fraction: Double(idx) / Double(max(1, candidates.count))
                )
                let oldLoc = seg.localeIdentifier ?? session.localeIdentifier
                let oldScore = SpeechTranscriptScorer.scoreQuality(
                    text: seg.text,
                    avgConfidence: seg.confidence,
                    localeIdentifier: oldLoc
                )
                var bestText: String?
                var bestLoc: String?
                var bestScore = oldScore

                for loc in item.candidateLocales {
                    if let rescanned = await SpeechTranscriber.transcribeSegmentSlice(
                        url: fileURL,
                        startTime: seg.startTime,
                        endTime: seg.endTime,
                        localeIdentifier: loc
                    ) {
                        let score = SpeechTranscriptScorer.scoreQuality(
                            text: rescanned,
                            avgConfidence: 0.90,
                            localeIdentifier: loc
                        )
                        if score > bestScore + 0.06 {
                            bestScore = score
                            bestText = rescanned
                            bestLoc = loc
                        }
                    }
                }
                if let newText = bestText, let newLoc = bestLoc {
                    store.updateSegment(sessionId: session.id, segmentId: seg.id, text: newText, localeIdentifier: newLoc)
                    upgraded += 1
                }
            }
            retranscribeMessage = "\(L("context.refined_badge")): \(upgraded)/\(candidates.count)"
        }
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

        let candidates = customScanLocales ?? SpeechLocaleChoice.prioritizedLocales(uiLanguage: uiLanguage)
        let primaryLocale = customScanLocales?.first ?? speechChoice.resolvedLocaleIdentifier(uiLanguage: uiLanguage)
        let enableAuto = (customScanLocales?.count ?? 0) > 1 || (customScanLocales == nil && speechChoice == .auto)
        Task {
            // 1. Capture pure digital YouTube app audio output directly via ReplayKit (.audioApp, mic OFF)
            await recorder.startAppAudioCapture(
                title: session.title,
                localeIdentifier: primaryLocale,
                autoDetectLanguage: enableAuto,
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

        let selectedList = customScanLocales
        let bilingual = customBilingualMode
        let shouldAuto = (speechChoice == .auto)
        let preferredLocales = selectedList ?? (shouldAuto
            ? SpeechLocaleChoice.prioritizedLocales(uiLanguage: uiLanguage)
            : [speechChoice.resolvedLocaleIdentifier(uiLanguage: uiLanguage)])

        store.refiningSessionIds.insert(session.id)
        store.setProgress(
            sessionId: session.id,
            label: "Refining scanned segment (\(TimecodeFormatter.format(offset))–\(TimecodeFormatter.format(spanEnd)))...",
            fraction: nil,
            detail: "Running Apple SpeechAnalyzer (\(preferredLocales.joined(separator: ", ")))"
        )
        Task {
            defer {
                // Always delete temporary YouTube audio scratch file right after ASR finishes!
                try? FileManager.default.removeItem(at: scratchURL)
                store.refiningSessionIds.remove(session.id)
                store.clearProgress(sessionId: session.id)
            }
            let result: SpeechTranscriber.FileTranscriptionResult
            if let explicitList = selectedList, !explicitList.isEmpty {
                result = await SpeechTranscriber.transcribeFileMultiLanguage(
                    url: scratchURL,
                    selectedLocales: explicitList,
                    bilingualChunkScan: bilingual,
                    activitySamples: captured.activitySamples,
                    speakers: captured.speakers,
                    onStageProgress: { [weak store] label, frac in
                        store?.setProgress(sessionId: session.id, label: label, fraction: frac)
                    }
                )
            } else {
                result = await SpeechTranscriber.transcribeFileAutoDetect(
                    url: scratchURL,
                    preferredLocales: preferredLocales,
                    autoDetect: shouldAuto,
                    activitySamples: captured.activitySamples,
                    speakers: captured.speakers
                )
            }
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

    private func runMultiLanguageRescan(locales: [String], bilingualChunkScan: Bool, clearFirst: Bool) {
        let cleaned = locales.isEmpty ? [uiLanguage.inferredSpeechLocale().rawValue] : locales
        customScanLocales = cleaned
        customBilingualMode = bilingualChunkScan

        if isCapturingYouTube {
            finishYouTubeScan(pauseVideo: true)
        }
        if clearFirst {
            completedScanRanges = []
            store.clearTranscriptForRescan(sessionId: session.id)
        }

        if let fileName = session.audioFileName {
            let fileURL = recorder.audioDirectoryURL().appendingPathComponent(fileName)
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                retranscribeMessage = "Audio file not found on device."
                return
            }
            isRetranscribing = true
            store.refiningSessionIds.insert(session.id)
            store.setProgress(
                sessionId: session.id,
                label: "\(L("detail.retranscribe")) (\(cleaned.joined(separator: ", ")))",
                fraction: 0.05
            )
            Task {
                defer {
                    isRetranscribing = false
                    store.refiningSessionIds.remove(session.id)
                    store.clearProgress(sessionId: session.id)
                }
                _ = await recorder.transcriber.requestAuthorization()
                let result = await SpeechTranscriber.transcribeFileMultiLanguage(
                    url: fileURL,
                    selectedLocales: cleaned,
                    bilingualChunkScan: bilingualChunkScan,
                    activitySamples: session.activitySamples,
                    speakers: session.speakers,
                    onStageProgress: { [weak store] label, frac in
                        store?.setProgress(sessionId: session.id, label: label, fraction: frac)
                    }
                )
                if result.segments.isEmpty {
                    retranscribeMessage = "No speech recognized for \(cleaned.joined(separator: ", "))."
                } else {
                    store.replaceTranscript(
                        sessionId: session.id,
                        segments: result.segments,
                        localeIdentifier: result.detectedLocale
                    )
                    retranscribeMessage = "Updated \(result.segments.count) \(L("common.lines")) · \(result.engineName) (\(result.detectedLocale))."
                }
            }
        } else if session.youtubeVideoId != nil {
            ytAutoScanOnPlay = true
            retranscribeMessage = "\(L("timeline.scanning")) (\(cleaned.joined(separator: ", ")))..."
            beginYouTubeScan(from: activePlaybackTime, triggerPlay: true)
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

    private func retranscribeSingleSegment(_ segment: TranscriptSegment, locale: String) {
        if let fileName = session.audioFileName {
            let fileURL = recorder.audioDirectoryURL().appendingPathComponent(fileName)
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                store.updateSegment(sessionId: session.id, segmentId: segment.id, localeIdentifier: locale)
                return
            }
            rescanningSegmentId = segment.id
            store.setProgress(
                sessionId: session.id,
                label: "\(L("segment.rescanning")) (\(locale))",
                fraction: nil
            )
            Task {
                defer {
                    rescanningSegmentId = nil
                    store.clearProgress(sessionId: session.id)
                }
                _ = await recorder.transcriber.requestAuthorization()
                if let newText = await SpeechTranscriber.transcribeSegmentSlice(
                    url: fileURL,
                    startTime: segment.startTime,
                    endTime: segment.endTime,
                    localeIdentifier: locale
                ) {
                    store.updateSegment(sessionId: session.id, segmentId: segment.id, text: newText, localeIdentifier: locale)
                } else {
                    store.updateSegment(sessionId: session.id, segmentId: segment.id, localeIdentifier: locale)
                }
            }
        } else if session.youtubeVideoId != nil {
            // Tag segment locale & offer fresh scan from this segment's timestamp in chosen language
            store.updateSegment(sessionId: session.id, segmentId: segment.id, localeIdentifier: locale)
            customScanLocales = [locale]
            customBilingualMode = false
            recorder.seek(to: segment.startTime, in: session)
            ytSeekTrigger += 1
        } else {
            store.updateSegment(sessionId: session.id, segmentId: segment.id, localeIdentifier: locale)
        }
    }

    private func speakerPickerMenu(for segment: TranscriptSegment) -> some View {
        let nextLetter = RecordingStore.nextSpeakerLetter(for: session)
        return Menu {
            if !session.speakers.isEmpty {
                Section(L("tab.people")) {
                    ForEach(session.speakers) { spk in
                        Button {
                            store.reassignSegmentSpeaker(
                                sessionId: session.id,
                                segmentId: segment.id,
                                speakerId: spk.id,
                                displayName: spk.displayName,
                                personId: spk.personId,
                                voiceEstimate: spk.voiceEstimate,
                                pitchHz: spk.averagePitchHz
                            )
                        } label: {
                            let label = "\(spk.id) · \(spk.displayName) (\(ReVoxL10n.voiceLabel(spk.voiceEstimate, language: uiLanguage)))"
                            if segment.speakerId == spk.id {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                }
            }

            let extraPeople = store.voicePeople.filter { p in
                !session.speakers.contains(where: { $0.personId == p.id })
            }
            if !extraPeople.isEmpty {
                Section(L("people.section")) {
                    ForEach(extraPeople) { person in
                        Button {
                            store.reassignSegmentSpeaker(
                                sessionId: session.id,
                                segmentId: segment.id,
                                speakerId: nextLetter,
                                displayName: person.name,
                                personId: person.id,
                                voiceEstimate: person.voiceEstimate,
                                pitchHz: person.meanPitchHz
                            )
                        } label: {
                            Text("\(person.name) (\(ReVoxL10n.voiceLabel(person.voiceEstimate, language: uiLanguage)))")
                        }
                    }
                }
            }

            Section(L("segment.new_speaker")) {
                ForEach([VoiceGenderEstimate.male, .female, .neutral], id: \.self) { est in
                    Button {
                        store.reassignSegmentSpeaker(
                            sessionId: session.id,
                            segmentId: segment.id,
                            speakerId: nextLetter,
                            displayName: "Speaker \(nextLetter)",
                            personId: nil,
                            voiceEstimate: est,
                            pitchHz: est == .male ? 125 : (est == .female ? 215 : 170)
                        )
                    } label: {
                        Label("Speaker \(nextLetter) (\(ReVoxL10n.voiceLabel(est, language: uiLanguage)))", systemImage: "person.badge.plus")
                    }
                }
            }

            if let currentSpeaker = speakerProfile(for: segment) {
                Section {
                    Button {
                        editingSpeaker = currentSpeaker
                    } label: {
                        Label(L("speaker.edit_profile"), systemImage: "person.crop.circle.badge.checkmark")
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                if let spk = speakerProfile(for: segment) {
                    SpeakerAvatarView(speaker: spk, size: 18)
                } else if let spkId = segment.speakerId {
                    SpeakerAvatarView(fallbackText: spkId, tintColor: speakerColor(for: spkId), size: 18)
                }
                Text(segment.speakerLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                if let est = segment.voiceEstimate {
                    Text(ReVoxL10n.voiceLabel(est, language: uiLanguage))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.accentColor.opacity(0.10), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func segmentLanguageMenu(for segment: TranscriptSegment) -> some View {
        let activeLocale = segment.localeIdentifier ?? session.localeIdentifier
        return Menu {
            Section(L("segment.change_lang")) {
                ForEach(SpeechLanguageOption.primaryOptions) { opt in
                    Button {
                        retranscribeSingleSegment(segment, locale: opt.id)
                    } label: {
                        if activeLocale == opt.id {
                            Label("\(opt.nativeName) (\(opt.id))", systemImage: "checkmark")
                        } else {
                            Text("\(opt.nativeName) (\(opt.id))")
                        }
                    }
                }
                Divider()
                Button {
                    languagePickerSegment = segment
                } label: {
                    Label(L("rescan.more_langs") + "...", systemImage: "globe")
                }
            }
        } label: {
            HStack(spacing: 3) {
                if rescanningSegmentId == segment.id {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: "globe")
                        .font(.system(size: 9))
                }
                Text(activeLocale)
                    .font(.caption2.monospacedDigit().weight(.medium))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.secondary.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func transcriptRow(_ segment: TranscriptSegment) -> some View {
        let isActive = activePlaybackTime >= segment.startTime && activePlaybackTime <= segment.endTime + 0.4
        let isSelected = selectedSegmentIds.contains(segment.id)
        let seamColor: Color = isActive
            ? .accentColor
            : (segment.kind == .ambientMotion ? Color(red: 0.78, green: 0.48, blue: 0.10) : Color(red: 0.84, green: 0.23, blue: 0.18))

        return HStack(alignment: .top, spacing: 10) {
            if isSelectionMode {
                Button {
                    if isSelected {
                        selectedSegmentIds.remove(segment.id)
                    } else {
                        selectedSegmentIds.insert(segment.id)
                    }
                } label: {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }

            HStack(alignment: .top, spacing: 10) {
                Button {
                    if isSelectionMode {
                        if isSelected { selectedSegmentIds.remove(segment.id) } else { selectedSegmentIds.insert(segment.id) }
                    } else {
                        recorder.seek(to: segment.startTime, in: session)
                        ytSeekTrigger += 1
                    }
                } label: {
                    Text(TimecodeFormatter.format(segment.startTime, showTenths: true))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 54, alignment: .leading)
                }
                .buttonStyle(.plain)

                RoundedRectangle(cornerRadius: 2)
                    .fill(seamColor)
                    .frame(width: 4)

                VStack(alignment: .leading, spacing: 6) {
                    // Tappable Speaker Re-Selector + Tappable Per-Segment Language Picker
                    HStack(spacing: 6) {
                        speakerPickerMenu(for: segment)
                        segmentLanguageMenu(for: segment)
                        Spacer(minLength: 0)
                    }

                    Button {
                        if isSelectionMode {
                            if isSelected { selectedSegmentIds.remove(segment.id) } else { selectedSegmentIds.insert(segment.id) }
                        } else {
                            recorder.seek(to: segment.startTime, in: session)
                            ytSeekTrigger += 1
                        }
                    } label: {
                        Text(segment.text)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !isSelectionMode {
                Button {
                    store.toggleSegmentBookmark(sessionId: session.id, segmentId: segment.id)
                } label: {
                    Image(systemName: segment.isBookmarked ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(segment.isBookmarked ? Color.accentColor : Color.secondary)
                        .frame(minWidth: 40, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(segment.isBookmarked ? "Remove bookmark" : "Bookmark segment")
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    isSelected
                        ? Color.accentColor.opacity(0.16)
                        : (isActive ? Color.accentColor.opacity(0.10) : Color(.secondarySystemGroupedBackground))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 1.2)
        )
        .contextMenu {
            Button {
                isSelectionMode = true
                selectedSegmentIds.insert(segment.id)
            } label: {
                Label(L("multiselect.select"), systemImage: "checklist")
            }
            Button {
                languagePickerSegment = segment
            } label: {
                Label(L("segment.change_lang"), systemImage: "globe")
            }
            if let currentSpeaker = speakerProfile(for: segment) {
                Button {
                    editingSpeaker = currentSpeaker
                } label: {
                    Label(L("speaker.edit_profile"), systemImage: "person.crop.circle.badge.checkmark")
                }
            }
            ForEach(session.speakers) { spk in
                Button {
                    store.reassignSegmentSpeaker(
                        sessionId: session.id,
                        segmentId: segment.id,
                        speakerId: spk.id,
                        displayName: spk.displayName,
                        personId: spk.personId,
                        voiceEstimate: spk.voiceEstimate,
                        pitchHz: spk.averagePitchHz,
                        avatarSymbol: spk.avatarSymbol,
                        avatarImageFileName: spk.avatarImageFileName
                    )
                } label: {
                    Label("\(L("segment.change_speaker")): \(spk.id) · \(spk.displayName)", systemImage: "person.fill")
                }
            }
        }
    }
}

// MARK: - Multi-Language & Drag-to-Reorder Priority Picker Sheet

/// Allows picking one or multiple speech recognition languages (5 primary + 11 world languages + custom BCP-47),
/// long-pressing & dragging selected languages to set priority order, and choosing bilingual per-segment scanning.
public struct RescanLanguageSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue

    let singleSelectMode: Bool
    let priorityConfigMode: Bool
    let onStartRescan: ([String], Bool, Bool) -> Void

    @State private var selectedLocales: [String]
    @State private var customLocales: [String]
    @State private var customInput: String = ""
    @State private var customError: String? = nil
    @State private var bilingualChunkScan: Bool = false
    @State private var clearExistingFirst: Bool = true

    public init(
        initialLocales: [String],
        singleSelectMode: Bool = false,
        priorityConfigMode: Bool = false,
        onStartRescan: @escaping ([String], Bool, Bool) -> Void
    ) {
        self.singleSelectMode = singleSelectMode
        self.priorityConfigMode = priorityConfigMode
        self.onStartRescan = onStartRescan
        var deduped: [String] = []
        for l in initialLocales where !l.isEmpty && !deduped.contains(l) {
            deduped.append(l)
        }
        if deduped.isEmpty { deduped = ["en-US"] }
        if singleSelectMode { deduped = [deduped[0]] }
        let knownIds = Set(SpeechLanguageOption.allOptions.map(\.id))
        let initialCustom = deduped.filter { !knownIds.contains($0) }
        self._selectedLocales = State(initialValue: deduped)
        self._customLocales = State(initialValue: initialCustom)
        self._bilingualChunkScan = State(initialValue: !singleSelectMode && !priorityConfigMode && deduped.count > 1)
    }

    private var uiLanguage: AppUILanguage { AppUILanguage(rawValue: uiLanguageRaw) ?? .auto }
    private func L(_ key: String) -> String { ReVoxL10n.text(key, language: uiLanguage) }

    private func displayName(for code: String) -> String {
        SpeechLanguageOption.allOptions.first(where: { $0.id == code })?.nativeName ?? code
    }

    public var body: some View {
        NavigationStack {
            List {
                // Dedicated Priority Order Section: long-press & drag any row to reorder priority!
                if !singleSelectMode && !selectedLocales.isEmpty {
                    Section {
                        ForEach(Array(selectedLocales.enumerated()), id: \.element) { index, code in
                            HStack(spacing: 10) {
                                Text("\(index + 1)")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .frame(width: 22, height: 22)
                                    .background(index == 0 ? Color.accentColor : Color.secondary.opacity(0.65), in: Circle())

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(displayName(for: code))
                                        .font(.subheadline.weight(.medium))
                                    Text(code)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selectedLocales.count > 1 {
                                    Button {
                                        selectedLocales.removeAll { $0 == code }
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.borderless)
                                }
                                Image(systemName: "line.3.horizontal")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .onMove { from, to in
                            selectedLocales.move(fromOffsets: from, toOffset: to)
                        }
                    } header: {
                        Text(L("rescan.priority_header"))
                    } footer: {
                        Text(L("rescan.priority_hint"))
                    }
                }

                Section(L("rescan.primary_langs")) {
                    ForEach(SpeechLanguageOption.primaryOptions) { opt in
                        languageRow(id: opt.id, title: opt.nativeName)
                    }
                }

                Section(L("rescan.more_langs")) {
                    ForEach(SpeechLanguageOption.additionalOptions) { opt in
                        languageRow(id: opt.id, title: opt.nativeName)
                    }
                    ForEach(customLocales, id: \.self) { code in
                        languageRow(id: code, title: code)
                    }
                }

                Section(L("rescan.custom_section")) {
                    HStack(spacing: 8) {
                        TextField(L("rescan.custom_placeholder"), text: $customInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button(L("rescan.custom_add")) {
                            addCustomLocale()
                        }
                        .buttonStyle(.bordered)
                        .disabled(customInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let customError {
                        Text(customError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                if !singleSelectMode && !priorityConfigMode {
                    Section(L("rescan.mode_section")) {
                        if selectedLocales.count >= 2 {
                            Toggle(L("rescan.mode_bilingual"), isOn: $bilingualChunkScan)
                            Text(bilingualChunkScan ? L("rescan.mode_bilingual_desc") : L("rescan.mode_auto_best"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Toggle(L("rescan.clear_first"), isOn: $clearExistingFirst)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(
                singleSelectMode
                    ? L("segment.change_lang")
                    : (priorityConfigMode ? L("rescan.priority_header") : L("rescan.title"))
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(
                        (singleSelectMode || priorityConfigMode)
                            ? L("common.done")
                            : "\(L("rescan.start_btn")) (\(selectedLocales.count))"
                    ) {
                        onStartRescan(selectedLocales, bilingualChunkScan && selectedLocales.count >= 2, clearExistingFirst)
                        dismiss()
                    }
                    .disabled(selectedLocales.isEmpty)
                }
            }
        }
    }

    private func languageRow(id: String, title: String) -> some View {
        let isSelected = selectedLocales.contains(id)
        return Button {
            if singleSelectMode {
                selectedLocales = [id]
                onStartRescan([id], false, false)
                dismiss()
                return
            }
            if isSelected {
                if selectedLocales.count > 1 {
                    selectedLocales.removeAll { $0 == id }
                }
            } else {
                selectedLocales.append(id)
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                    Text(id)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.tint)
                } else {
                    Image(systemName: "circle")
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func addCustomLocale() {
        customError = nil
        guard let normalized = SpeechLanguageOption.normalizedCustomLocale(customInput) else {
            customError = "Invalid BCP-47 locale (e.g. es-MX, fr-FR, hi-IN)."
            return
        }
        let allKnown = Set(SpeechLanguageOption.allOptions.map(\.id))
        if !allKnown.contains(normalized) && !customLocales.contains(normalized) {
            customLocales.append(normalized)
        }
        if singleSelectMode {
            selectedLocales = [normalized]
            onStartRescan([normalized], false, false)
            dismiss()
            return
        }
        if !selectedLocales.contains(normalized) {
            selectedLocales.append(normalized)
        }
        customInput = ""
    }
}
