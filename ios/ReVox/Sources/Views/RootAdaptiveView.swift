import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Root adaptive experience modeled after Apple Voice Memos & Google Recorder:
/// - Opens immediately to your searchable Recordings library with a permanently pinned
///   bottom Red Record Dock (one thumb tap starts recording, zero settings clutter!).
/// - Tapping Record opens a focused Live Recording Studio (timer + live waveform + live CC transcript + thumb controls).
/// - Clean 3-tab structure on iPhone/folded Duo: Recordings | Albums (People & Places) | Settings (Audio, PiP, i18n, LAN & MCP).
/// - Dual-pane NavigationSplitView on iPad & unfolded iPhone Duo.
public struct RootAdaptiveView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var store = RecordingStore()
    @StateObject private var recorder = AudioRecorderEngine()
    @StateObject private var server = LANRemoteServer()
    @StateObject private var passkeyManager = PasskeyAccessManager()
    @StateObject private var callMonitor = CallMonitorService()
    @StateObject private var locationService = LocationCaptureService()
    @StateObject private var pipController = RecordingPiPController()
    @StateObject private var bgNotifications = BackgroundNotificationController()

    @State private var isStealthPresented: Bool = false
    @State private var isLiveStudioSheetPresented: Bool = false
    @State private var stealthFaceMode: StealthFaceMode = .pureBlack
    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue
    @AppStorage("revox.speechLocale") private var speechLocaleRaw: String = SpeechLocaleChoice.auto.rawValue
    @AppStorage("revox.customPriorityLocales") private var customPriorityLocalesRaw: String = ""

    @State private var librarySearchQuery: String = ""
    @State private var activeTabIndex: Int = 0
    @State private var selectedAlbumSegment: Int = 0 // 0 = People, 1 = Places
    @State private var showSettingsSheetInSplit: Bool = false
    @State private var showAlbumsSheetInSplit: Bool = false
    @State private var showYouTubeImportSheet: Bool = false
    @State private var showAudioFileImporter: Bool = false
    @State private var showVoiceMemosGuideSheet: Bool = false
    @State private var importErrorMessage: String? = nil
    @State private var showGlobalPriorityLanguagesSheet: Bool = false
    @State private var showCallSheet: Bool = false
    @State private var pausedByPhoneCall: Bool = false
    @State private var filterPersonId: String? = nil
    @State private var filterPlaceId: String? = nil
    @State private var splitVisibility: NavigationSplitViewVisibility = .all
    @State private var pushedDetailSessionId: String? = nil
    @State private var rescanTargetSession: RecordingSession? = nil
    @State private var listYtSeekTrigger: Int = 0
    @State private var listYtPlayTrigger: Int = 0
    @State private var listYtPauseTrigger: Int = 0

    public init() {}

    private var uiLanguage: AppUILanguage {
        AppUILanguage(rawValue: uiLanguageRaw) ?? .auto
    }

    private var speechChoice: SpeechLocaleChoice {
        SpeechLocaleChoice(rawValue: speechLocaleRaw) ?? .auto
    }

    private var customPriorityLocales: [String] {
        customPriorityLocalesRaw
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var activePrioritizedLocales: [String] {
        if speechChoice != .auto {
            var list = [speechChoice.resolvedLocaleIdentifier(uiLanguage: uiLanguage)]
            for loc in customPriorityLocales where !list.contains(loc) {
                list.append(loc)
            }
            return list
        }
        if !customPriorityLocales.isEmpty {
            return customPriorityLocales
        }
        return SpeechLocaleChoice.prioritizedLocales(uiLanguage: uiLanguage)
    }

    private var effectiveSpeechLocale: String {
        if speechChoice == .auto, let firstCustom = customPriorityLocales.first {
            return firstCustom
        }
        return speechChoice.resolvedLocaleIdentifier(uiLanguage: uiLanguage)
    }

    private func L(_ key: String) -> String {
        ReVoxL10n.text(key, language: uiLanguage)
    }

    private var filteredSessions: [RecordingSession] {
        let placeSessionIds: Set<String>? = filterPlaceId.flatMap { pid in
            store.places.first(where: { $0.id == pid }).map { Set($0.sessionIds) }
        }
        let q = librarySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return store.sessions.filter { session in
            if let pid = filterPersonId, !session.speakers.contains(where: { $0.personId == pid }) {
                return false
            }
            if let allowedPlaceIds = placeSessionIds, !allowedPlaceIds.contains(session.id) {
                return false
            }
            guard !q.isEmpty else { return true }
            if session.title.lowercased().contains(q) { return true }
            if session.location?.shortDisplayName.lowercased().contains(q) == true { return true }
            if session.speakers.contains(where: { $0.displayName.lowercased().contains(q) }) { return true }
            if !passkeyManager.isLocked(session) {
                if session.transcript.contains(where: { $0.text.lowercased().contains(q) }) { return true }
            }
            return false
        }
    }

    public var body: some View {
        GeometryReader { geo in
            let useDualPane = horizontalSizeClass == .regular || geo.size.width >= 680

            ZStack {
                // Always-mounted invisible PiP sample-buffer layer so auto-PiP works seamlessly from anywhere
                PiPHostLayerView(controller: pipController)
                    .frame(width: 2, height: 2)
                    .opacity(0.01)
                    .allowsHitTesting(false)

                if useDualPane {
                    // iPad & unfolded iPhone Duo dual-pane studio
                    NavigationSplitView(columnVisibility: $splitVisibility) {
                        recordingsHomeList(isSplitView: true)
                            .navigationTitle("ReVox")
                            .toolbar {
                                ToolbarItemGroup(placement: .topBarTrailing) {
                                    importToolsMenu
                                    Button {
                                        showAlbumsSheetInSplit = true
                                    } label: {
                                        Label(L("tab.albums"), systemImage: "person.2.crop.square.stack")
                                    }
                                    Button {
                                        showSettingsSheetInSplit = true
                                    } label: {
                                        Label(L("tab.settings"), systemImage: "gearshape")
                                    }
                                }
                            }
                            .safeAreaInset(edge: .bottom) {
                                bottomRecordDock(isSplitView: true)
                            }
                    } detail: {
                        if recorder.isRecording {
                            focusedLiveRecordingStudio(isModalSheet: false)
                        } else if let selected = store.selectedSession {
                            SessionDetailView(session: selected, recorder: recorder, store: store, passkeyManager: passkeyManager)
                        } else {
                            ContentUnavailableView(
                                L("list.select_title"),
                                systemImage: "waveform",
                                description: Text(L("list.select_desc"))
                            )
                        }
                    }
                    .sheet(isPresented: $showAlbumsSheetInSplit) {
                        NavigationStack {
                            albumsContainerView
                                .toolbar {
                                    ToolbarItem(placement: .confirmationAction) {
                                        Button(L("common.done")) { showAlbumsSheetInSplit = false }
                                    }
                                }
                        }
                    }
                    .sheet(isPresented: $showSettingsSheetInSplit) {
                        NavigationStack {
                            settingsContainerView
                                .toolbar {
                                    ToolbarItem(placement: .confirmationAction) {
                                        Button(L("common.done")) { showSettingsSheetInSplit = false }
                                    }
                                }
                        }
                    }
                } else {
                    // iPhone & folded iPhone Duo — clean 3-tab Apple Voice Memos / Google Recorder architecture
                    TabView(selection: $activeTabIndex) {
                        NavigationStack {
                            recordingsHomeList(isSplitView: false)
                                .navigationTitle("ReVox")
                                .toolbar {
                                    ToolbarItem(placement: .topBarTrailing) {
                                        importToolsMenu
                                    }
                                }
                                .safeAreaInset(edge: .bottom) {
                                    bottomRecordDock(isSplitView: false)
                                }
                                .navigationDestination(item: $pushedDetailSessionId) { sessionId in
                                    if let liveSession = store.sessions.first(where: { $0.id == sessionId }) {
                                        SessionDetailView(
                                            session: liveSession,
                                            recorder: recorder,
                                            store: store,
                                            passkeyManager: passkeyManager
                                        )
                                    }
                                }
                        }
                        .tabItem {
                            Label(L("tab.library"), systemImage: "waveform")
                        }
                        .tag(0)

                        NavigationStack {
                            albumsContainerView
                        }
                        .tabItem {
                            Label(L("tab.albums"), systemImage: "person.2.crop.square.stack")
                        }
                        .tag(1)

                        NavigationStack {
                            settingsContainerView
                        }
                        .tabItem {
                            Label(L("tab.settings"), systemImage: "gearshape")
                        }
                        .tag(2)
                    }
                }
            }
        }
        // Focused Live Recording Studio modal sheet on iPhone when recording begins
        .sheet(isPresented: $isLiveStudioSheetPresented) {
            NavigationStack {
                focusedLiveRecordingStudio(isModalSheet: true)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showCallSheet) {
            CallRecordingSheetView(
                callMonitor: callMonitor,
                recorder: recorder,
                localeIdentifier: effectiveSpeechLocale,
                onImportedSession: { session in
                    store.add(session)
                    if session.isPasskeyProtected {
                        passkeyManager.lock(sessionId: session.id)
                    }
                },
                onStartSpeakerphoneCallCapture: { title, lockWithPasskey in
                    Task {
                        await startRecordingWithLocation(
                            title: title,
                            sourceKind: .phoneCall,
                            lockWithPasskey: lockWithPasskey
                        )
                        isStealthPresented = true
                        server.broadcastSnapshot()
                    }
                }
            )
        }
        .sheet(isPresented: $showYouTubeImportSheet) {
            YouTubeImportSheetView { session, startSeconds in
                store.add(session)
                if !session.isPasskeyProtected {
                    recorder.seek(to: startSeconds, in: session)
                }
            }
        }
        .sheet(item: $rescanTargetSession) { target in
            RescanLanguageSheetView(
                initialLocales: activePrioritizedLocales,
                onStartRescan: { selectedLocales, bilingualMode, clearFirst in
                    customPriorityLocalesRaw = selectedLocales.joined(separator: ",")
                    runMultiLanguageRescanFromList(
                        session: target,
                        locales: selectedLocales,
                        bilingualChunkScan: bilingualMode,
                        clearFirst: clearFirst
                    )
                }
            )
        }
        .sheet(isPresented: $showGlobalPriorityLanguagesSheet) {
            RescanLanguageSheetView(
                initialLocales: activePrioritizedLocales,
                priorityConfigMode: true,
                onStartRescan: { selectedLocales, _, _ in
                    customPriorityLocalesRaw = selectedLocales.joined(separator: ",")
                    if selectedLocales.count == 1, let exact = SpeechLocaleChoice(rawValue: selectedLocales[0]) {
                        speechLocaleRaw = exact.rawValue
                    } else {
                        speechLocaleRaw = SpeechLocaleChoice.auto.rawValue
                    }
                    if let primary = selectedLocales.first, recorder.isRecording {
                        recorder.transcriber.configureRecognizer(
                            localeIdentifier: primary,
                            autoDetect: selectedLocales.count > 1,
                            candidateLocales: selectedLocales
                        )
                        recorder.transcriber.start(startTime: recorder.elapsed)
                    }
                }
            )
        }
        .fullScreenCover(isPresented: $isStealthPresented) {
            StealthBlackoutView(
                elapsed: recorder.elapsed,
                isRecording: recorder.isRecording,
                isPaused: recorder.isPaused,
                currentActivity: recorder.currentActivity,
                bookmarkCount: recorder.liveBookmarks.count,
                faceMode: $stealthFaceMode,
                onDoubleTapBookmark: {
                    _ = recorder.addLiveBookmark(note: "Stealth double-tap mark")
                },
                onUnlock: {
                    isStealthPresented = false
                    server.broadcastSnapshot()
                }
            )
        }
        .onAppear {
            wireBridge()
            let isDemoLaunch = ProcessInfo.processInfo.arguments.contains("-revoxDemoScreen")
            if !isDemoLaunch {
                bgNotifications.requestPermissionIfNeeded()
            }
            if !server.isRunning {
                server.start(port: 8421)
            }
            SpeechTranscriber.onModelDownloadProgress = { [weak store] locale, fraction in
                guard let store else { return }
                if let fraction {
                    store.modelDownload = RecordingStore.ModelDownloadState(locale: locale, fraction: fraction)
                } else {
                    store.modelDownload = nil
                }
            }
            let priorityLocales = SpeechLocaleChoice.prioritizedLocales(uiLanguage: uiLanguage)
            Task {
                await SpeechTranscriber.prepareAssets(for: priorityLocales)
            }
        }
        .task {
            #if DEBUG
            await runDemoLaunchModeIfRequested()
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                passkeyManager.lockAll()
                if recorder.isRecording {
                    bgNotifications.postActiveRecordingNotification(
                        elapsed: recorder.elapsed,
                        isPaused: recorder.isPaused,
                        bookmarkCount: recorder.liveBookmarks.count
                    )
                    bgNotifications.updateNowPlaying(
                        title: recorder.isPaused ? "ReVox · Paused" : "ReVox · Recording",
                        subtitle: "Background Audio Active",
                        elapsed: recorder.elapsed,
                        duration: 0,
                        isPlaying: !recorder.isPaused
                    )
                }
            case .active:
                bgNotifications.clearActiveRecordingNotification()
            default:
                break
            }
        }
        .onOpenURL { incomingURL in
            guard incomingURL.isFileURL else { return }
            activeTabIndex = 0
            importAndScanAudioFile(url: incomingURL, sourceKind: .importedAudio, lockWithPasskey: false)
        }
        .sheet(isPresented: $showVoiceMemosGuideSheet) {
            NavigationStack {
                List {
                    Section {
                        Text(L("import.vm_why"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Section {
                        Label(L("import.vm_step1"), systemImage: "waveform.circle.fill")
                        Label(L("import.vm_step2"), systemImage: "square.and.arrow.up")
                        Label(L("import.vm_step3"), systemImage: "sparkles")
                    }
                    Section {
                        Button {
                            showVoiceMemosGuideSheet = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                showAudioFileImporter = true
                            }
                        } label: {
                            Label(L("import.browse_files"), systemImage: "folder.badge.plus")
                        }

                        Button {
                            showVoiceMemosGuideSheet = false
                            scanDocumentsInboxForAudioFiles()
                        } label: {
                            Label(L("import.inbox_btn"), systemImage: "tray.and.arrow.down.fill")
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle(L("import.vm_sheet_title"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("common.done")) { showVoiceMemosGuideSheet = false }
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showAudioFileImporter,
            allowedContentTypes: [.audio, .mpeg4Audio, .mp3, .wav, .aiff, .movie],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    importAndScanAudioFile(url: url, sourceKind: .importedAudio, lockWithPasskey: false)
                }
            case .failure(let error):
                importErrorMessage = error.localizedDescription
            }
        }
        .alert(L("import.failed"), isPresented: Binding(
            get: { importErrorMessage != nil },
            set: { if !$0 { importErrorMessage = nil } }
        )) {
            Button(L("common.done"), role: .cancel) { importErrorMessage = nil }
        } message: {
            Text(importErrorMessage ?? "")
        }
    }

    /// Imports a picked/shared audio or video file, builds its 3-band acoustic waveform & speaker profiles,
    /// adds it immediately to the library, and scans/transcribes it with Apple SpeechAnalyzer showing live progress.
    private func importAndScanAudioFile(
        url: URL,
        sourceKind: RecordingSourceKind,
        lockWithPasskey: Bool
    ) {
        let preferredLocales = activePrioritizedLocales
        let autoDetect = (speechChoice == .auto || preferredLocales.count > 1)
        let primaryLocale = effectiveSpeechLocale
        let audioDir = recorder.audioDirectoryURL()

        Task {
            do {
                let prepared = try await CallAudioAnalyzer.prepareImportedAudioSession(
                    from: url,
                    destinationDir: audioDir,
                    sourceKind: sourceKind,
                    preferredLocale: primaryLocale,
                    lockWithPasskey: lockWithPasskey
                )
                let session = prepared.session
                let fileURL = prepared.localFileURL
                store.add(session)
                if lockWithPasskey {
                    passkeyManager.lock(sessionId: session.id)
                }

                store.refiningSessionIds.insert(session.id)
                store.setProgress(
                    sessionId: session.id,
                    label: L("import.scanning_audio"),
                    fraction: 0.08
                )
                defer {
                    store.refiningSessionIds.remove(session.id)
                    store.clearProgress(sessionId: session.id)
                }

                _ = await recorder.transcriber.requestAuthorization()
                let result = await SpeechTranscriber.transcribeFileAutoDetect(
                    url: fileURL,
                    preferredLocales: preferredLocales,
                    autoDetect: autoDetect,
                    activitySamples: session.activitySamples,
                    speakers: session.speakers
                )
                if !result.segments.isEmpty {
                    store.replaceTranscript(
                        sessionId: session.id,
                        segments: result.segments,
                        localeIdentifier: result.detectedLocale
                    )
                    server.broadcastSnapshot()
                }
            } catch {
                importErrorMessage = error.localizedDescription
            }
        }
    }

    /// Scans the app's visible Files folder (`On My iPhone → ReVox`) for any audio/video files dropped there
    /// (for example saved from Apple Voice Memos via Share → Save to Files → On My iPhone → ReVox).
    private func scanDocumentsInboxForAudioFiles() {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let supported: Set<String> = ["m4a", "mp3", "wav", "caf", "aiff", "aif", "flac", "mp4", "mov", "m4v"]
        guard let entries = try? FileManager.default.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil) else { return }
        let audioFiles = entries.filter { supported.contains($0.pathExtension.lowercased()) }
        guard !audioFiles.isEmpty else {
            importErrorMessage = L("import.vm_why")
            return
        }
        for fileURL in audioFiles {
            importAndScanAudioFile(url: fileURL, sourceKind: .importedAudio, lockWithPasskey: false)
        }
    }

    // MARK: - Secondary Import Tools Menu (+)

    private var importToolsMenu: some View {
        Menu {
            Button {
                showAudioFileImporter = true
            } label: {
                Label(L("import.audio_file"), systemImage: "doc.badge.plus")
            }
            Button {
                showVoiceMemosGuideSheet = true
            } label: {
                Label(L("import.voice_memos"), systemImage: "waveform.badge.plus")
            }
            Button {
                showCallSheet = true
            } label: {
                Label(L("record.call"), systemImage: "phone.badge.waveform.fill")
            }
            Button {
                showYouTubeImportSheet = true
            } label: {
                Label(L("yt.title"), systemImage: "play.rectangle.fill")
            }
        } label: {
            Label(L("common.import"), systemImage: "plus.circle")
        }
    }

    // MARK: - Home Screen: Recordings List (Apple Voice Memos / Google Recorder Feel)

    private func recordingsHomeList(isSplitView: Bool) -> some View {
        List(selection: isSplitView ? $store.selectedSessionId : nil) {
            if let dl = store.modelDownload {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("\(L("list.downloading_model")) (\(dl.locale))", systemImage: "arrow.down.circle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tint)
                            Spacer()
                            Text("\(Int((dl.fraction * 100).rounded()))%")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: dl.fraction)
                            .tint(.accentColor)
                    }
                    .padding(.vertical, 2)
                }
            }

            if filterPersonId != nil || filterPlaceId != nil {
                Section {
                    HStack(spacing: 8) {
                        if let pid = filterPersonId, let person = store.voicePeople.first(where: { $0.id == pid }) {
                            Label(person.name, systemImage: "person.fill")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.opacity(0.16), in: Capsule())
                        }
                        if let plId = filterPlaceId, let place = store.places.first(where: { $0.id == plId }) {
                            Label(place.placeName, systemImage: "mappin")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.opacity(0.16), in: Capsule())
                        }
                        Spacer()
                        Button(L("common.clear")) {
                            filterPersonId = nil
                            filterPlaceId = nil
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }

            if filteredSessions.isEmpty {
                ContentUnavailableView(
                    L("list.empty_title"),
                    systemImage: "waveform",
                    description: Text(L("list.empty_desc"))
                )
            } else {
                Section {
                    ForEach(filteredSessions) { session in
                        sessionRow(session, isSplitView: isSplitView)
                            .tag(session.id)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    if recorder.playingSessionId == session.id {
                                        if session.youtubeVideoId != nil { listYtPauseTrigger += 1 }
                                        recorder.stopPlayback()
                                    }
                                    store.delete(id: session.id)
                                } label: {
                                    Label(L("common.delete"), systemImage: "trash")
                                }

                                Button {
                                    clearAndRescanFromList(session)
                                } label: {
                                    Label(L("list.rescan"), systemImage: "arrow.counterclockwise")
                                }
                                .tint(Color(red: 0.16, green: 0.62, blue: 0.56))
                            }
                            .contextMenu {
                                Button {
                                    clearAndRescanFromList(session)
                                } label: {
                                    Label(L("list.clear_rescan"), systemImage: "arrow.counterclockwise")
                                }
                                Button(role: .destructive) {
                                    if recorder.playingSessionId == session.id {
                                        if session.youtubeVideoId != nil { listYtPauseTrigger += 1 }
                                        recorder.stopPlayback()
                                    }
                                    store.delete(id: session.id)
                                } label: {
                                    Label(L("list.delete_recording"), systemImage: "trash")
                                }
                            }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $librarySearchQuery, prompt: L("search.library"))
    }

    private func activeSegment(for session: RecordingSession, at time: Double) -> TranscriptSegment? {
        if let exact = session.transcript.first(where: { time >= $0.startTime && time <= $0.endTime + 0.35 }) {
            return exact
        }
        return session.transcript.last(where: { $0.startTime <= time }) ?? session.transcript.first
    }

    private func inlineSpeakerColor(for id: String) -> Color {
        switch id {
        case "A": return Color(red: 0.17, green: 0.37, blue: 0.54)
        case "B": return Color(red: 0.72, green: 0.27, blue: 0.36)
        case "C": return Color(red: 0.16, green: 0.50, blue: 0.36)
        case "D": return Color(red: 0.62, green: 0.41, blue: 0.14)
        default: return Color.accentColor
        }
    }

    private func toggleInlineListPlayback(for session: RecordingSession) {
        if passkeyManager.isLocked(session) {
            Task {
                let ok = await passkeyManager.authorize(
                    reason: "Unlock \"\(session.title)\" to listen",
                    sessionId: session.id
                )
                if ok {
                    startOrToggleInlineUnlockedPlayback(for: session)
                }
            }
            return
        }
        startOrToggleInlineUnlockedPlayback(for: session)
    }

    private func startOrToggleInlineUnlockedPlayback(for session: RecordingSession) {
        let isSame = recorder.playingSessionId == session.id
        if session.youtubeVideoId != nil && session.audioFileName == nil {
            if isSame && recorder.isPlaying {
                listYtPauseTrigger += 1
                recorder.pausePlayback()
            } else {
                if !isSame {
                    let initial = session.transcript.first?.startTime ?? 0
                    recorder.loadSessionForPlayback(session)
                    recorder.seek(to: initial, in: session)
                    listYtSeekTrigger += 1
                }
                listYtPlayTrigger += 1
                recorder.syncExternalPlaybackTime(recorder.playbackTime, isPlaying: true, for: session)
            }
        } else {
            recorder.loadAndTogglePlay(session: session)
        }
    }

    private func openSessionDetails(_ session: RecordingSession, isSplitView: Bool) {
        if isSplitView {
            store.selectedSessionId = session.id
        } else {
            // Pause inline YouTube embed before navigating so Details takes over playback cleanly
            if session.youtubeVideoId != nil && recorder.playingSessionId == session.id {
                listYtPauseTrigger += 1
            }
            pushedDetailSessionId = session.id
        }
    }

    private func clearAndRescanFromList(_ session: RecordingSession) {
        if recorder.playingSessionId == session.id {
            if session.youtubeVideoId != nil { listYtPauseTrigger += 1 }
            recorder.stopPlayback()
        }
        rescanTargetSession = session
    }

    private func runMultiLanguageRescanFromList(
        session: RecordingSession,
        locales: [String],
        bilingualChunkScan: Bool,
        clearFirst: Bool
    ) {
        if clearFirst {
            store.clearTranscriptForRescan(sessionId: session.id)
        }
        if let fileName = session.audioFileName {
            let fileURL = recorder.audioDirectoryURL().appendingPathComponent(fileName)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
            store.refiningSessionIds.insert(session.id)
            store.setProgress(
                sessionId: session.id,
                label: "\(L("detail.retranscribe")) (\(locales.joined(separator: ", ")))",
                fraction: 0.05
            )
            Task {
                defer {
                    store.refiningSessionIds.remove(session.id)
                    store.clearProgress(sessionId: session.id)
                }
                _ = await recorder.transcriber.requestAuthorization()
                let result = await SpeechTranscriber.transcribeFileMultiLanguage(
                    url: fileURL,
                    selectedLocales: locales,
                    bilingualChunkScan: bilingualChunkScan,
                    activitySamples: session.activitySamples,
                    speakers: session.speakers,
                    onStageProgress: { label, frac in
                        store.setProgress(sessionId: session.id, label: label, fraction: frac)
                    }
                )
                if !result.segments.isEmpty {
                    store.replaceTranscript(
                        sessionId: session.id,
                        segments: result.segments,
                        localeIdentifier: result.detectedLocale
                    )
                    server.broadcastSnapshot()
                }
            }
        } else if session.youtubeVideoId != nil {
            // Open Details so user can seek & play with ReplayKit .audioApp
            pushedDetailSessionId = session.id
        }
    }

    private func sessionRow(_ session: RecordingSession, isSplitView: Bool) -> some View {
        let isActiveRow = recorder.playingSessionId == session.id
        let isPlayingRow = isActiveRow && recorder.isPlaying
        let isLocked = passkeyManager.isLocked(session)
        let currentTime = isActiveRow ? recorder.playbackTime : 0
        let activeSeg = isLocked ? nil : activeSegment(for: session, at: currentTime)

        return VStack(alignment: .leading, spacing: 8) {
            // Top Row: [Inline 44pt Play/Pause Button] — [Title + Metadata] — [Details Chevron]
            HStack(alignment: .center, spacing: 10) {
                Button {
                    toggleInlineListPlayback(for: session)
                } label: {
                    Image(systemName: isLocked ? "lock.fill" : (isPlayingRow ? "pause.fill" : "play.fill"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isPlayingRow ? .white : Color.accentColor)
                        .frame(width: 40, height: 40)
                        .background(
                            isPlayingRow ? Color.accentColor : Color.accentColor.opacity(0.14),
                            in: Circle()
                        )
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isPlayingRow ? "Pause \(session.title)" : "Play \(session.title)")

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if session.isPasskeyProtected {
                            Image(systemName: isLocked ? "lock.fill" : "lock.open.fill")
                                .font(.caption2)
                                .foregroundStyle(.tint)
                        }
                        Text(session.title)
                            .font(.headline)
                            .lineLimit(1)
                        Spacer()
                        Text(isActiveRow
                             ? "\(TimecodeFormatter.formatCompactDuration(currentTime)) / \(TimecodeFormatter.formatCompactDuration(session.duration))"
                             : TimecodeFormatter.formatCompactDuration(session.duration))
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(isActiveRow ? Color.accentColor : .secondary)
                    }

                    // Clear Relative + Exact Date & Time line (never truncated by speaker/location pills)
                    Text(TimecodeFormatter.formatRelativeAndExactDate(session.createdAt, locale: uiLanguage.locale))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if !session.speakers.isEmpty || session.location != nil {
                        HStack(spacing: 6) {
                            if !session.speakers.isEmpty {
                                HStack(spacing: -5) {
                                    ForEach(session.speakers.prefix(3)) { spk in
                                        SpeakerAvatarView(speaker: spk, size: 16)
                                            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1))
                                    }
                                }
                                Text(session.participantSummary.conciseLabel)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if let loc = session.location {
                                Label(loc.placeName, systemImage: "mappin")
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .font(.caption2)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    openSessionDetails(session, isSplitView: isSplitView)
                }

                if !isSplitView {
                    Button {
                        openSessionDetails(session, isSplitView: isSplitView)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .frame(minWidth: 28, minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Open details for \(session.title)")
                }
            }

            // Voice-print Waveform Strip (interactive scrubbable player when active!)
            MiniActivityStripView(
                samples: session.activitySamples,
                duration: session.duration,
                currentTime: isActiveRow ? currentTime : nil,
                onSeek: isLocked ? nil : { target in
                    recorder.seek(to: target, in: session)
                    if session.youtubeVideoId != nil {
                        listYtSeekTrigger += 1
                    }
                }
            )
            .frame(height: isActiveRow ? 34 : 16)

            // Expanded Inline Player: Live CC Subtitle + Who Is Speaking (+ compact YouTube preview if YouTube session)
            if isActiveRow && !isLocked {
                if let vid = session.youtubeVideoId, session.audioFileName == nil {
                    YouTubePlayerView(
                        videoId: vid,
                        seekTrigger: listYtSeekTrigger,
                        seekSeconds: currentTime,
                        playTrigger: listYtPlayTrigger,
                        pauseTrigger: listYtPauseTrigger,
                        onTimeUpdate: { time, playing in
                            if recorder.syncExternalPlaybackTime(time, isPlaying: playing, for: session) != nil {
                                listYtSeekTrigger += 1
                            }
                        }
                    )
                    .frame(height: 124)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                // Inline CC Subtitle + Speaker Identification Pill
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if let seg = activeSeg {
                            if let spk = session.speakers.first(where: { $0.id == seg.speakerId }) {
                                SpeakerAvatarView(speaker: spk, size: 20)
                            } else if let spkId = seg.speakerId {
                                SpeakerAvatarView(fallbackText: spkId, tintColor: inlineSpeakerColor(for: spkId), size: 20)
                            }
                            Text(seg.speakerLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                            if let est = seg.voiceEstimate {
                                Text(ReVoxL10n.voiceLabel(est, language: uiLanguage))
                                    .font(.caption2)
                                    .foregroundStyle(Color.white.opacity(0.68))
                            }
                            Spacer()
                            Text(TimecodeFormatter.format(seg.startTime, showTenths: true))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.65))
                        } else {
                            Label("CC", systemImage: "captions.bubble.fill")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.white.opacity(0.75))
                            Spacer()
                            Text(TimecodeFormatter.format(currentTime, showTenths: true))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.65))
                        }
                    }

                    Text(activeSeg?.text ?? L("list.no_transcript_yet"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 0.08, green: 0.09, blue: 0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                // Quick inline transport: -15s, +15s, Playback Skip Mode (Off / Skip Silence / Speech Only), Details
                HStack(spacing: 8) {
                    Button {
                        let t = max(0, currentTime - 15)
                        recorder.seek(to: t, in: session)
                        if session.youtubeVideoId != nil { listYtSeekTrigger += 1 }
                    } label: {
                        Image(systemName: "gobackward.15")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        let t = min(session.duration, currentTime + 15)
                        recorder.seek(to: t, in: session)
                        if session.youtubeVideoId != nil { listYtSeekTrigger += 1 }
                    } label: {
                        Image(systemName: "goforward.15")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Menu {
                        ForEach(PlaybackSkipMode.allCases) { mode in
                            Button {
                                recorder.playbackSkipMode = mode
                            } label: {
                                let label = ReVoxL10n.playbackSkipLabel(mode, language: uiLanguage)
                                if recorder.playbackSkipMode == mode {
                                    Label(label, systemImage: "checkmark")
                                } else {
                                    Text(label)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: recorder.playbackSkipMode == .off ? "forward.end.alt" : "forward.end.alt.fill")
                                .font(.caption2)
                            Text(ReVoxL10n.playbackSkipLabel(recorder.playbackSkipMode, language: uiLanguage))
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            recorder.playbackSkipMode == .off ? Color(.secondarySystemFill) : Color.accentColor.opacity(0.18),
                            in: Capsule()
                        )
                        .foregroundStyle(recorder.playbackSkipMode == .off ? .secondary : Color.accentColor)
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)

                    Button {
                        openSessionDetails(session, isSplitView: isSplitView)
                    } label: {
                        Label(L("common.details"), systemImage: "arrow.up.right.square")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if !isLocked, let previewSeg = session.transcript.first(where: { $0.kind == .speech }) ?? session.transcript.first {
                // Collapsed row: crisp 1-line speaker avatar + subtitle preview so you know who spoke at a glance
                HStack(spacing: 6) {
                    if let spk = session.speakers.first(where: { $0.id == previewSeg.speakerId }) {
                        SpeakerAvatarView(speaker: spk, size: 16)
                    } else if let spkId = previewSeg.speakerId {
                        SpeakerAvatarView(fallbackText: spkId, tintColor: inlineSpeakerColor(for: spkId), size: 16)
                    }
                    Text("\(previewSeg.speakerLabel):")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(previewSeg.text)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    openSessionDetails(session, isSplitView: isSplitView)
                }
            }

            // Live Transcription / YouTube Scan / Model Download Progress Indicator in Recordings List
            if let prog = store.sessionProgress[session.id] {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text(prog.label)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color(red: 0.16, green: 0.62, blue: 0.56))
                            .lineLimit(1)
                        Spacer()
                        if let frac = prog.fraction {
                            Text("\(Int((frac * 100).rounded()))%")
                                .font(.caption2.monospacedDigit().weight(.semibold))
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
                }
            } else if session.sourceKind == .youtube {
                let coverage = RecordingStore.scannedCoverageFraction(for: session)
                if coverage < 0.85 {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Image(systemName: coverage == 0 ? "waveform.badge.magnifyingglass" : "waveform")
                                .font(.caption2)
                                .foregroundStyle(Color(red: 0.16, green: 0.62, blue: 0.56))
                            Text(coverage == 0 ? L("list.not_scanned") : "\(L("list.yt_scanned")) \(Int((coverage * 100).rounded()))%")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int((coverage * 100).rounded()))%")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: coverage)
                            .tint(Color(red: 0.16, green: 0.62, blue: 0.56))
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Permanently Pinned Bottom Record Dock (Apple Voice Memos / Google Recorder Signature)

    private func bottomRecordDock(isSplitView: Bool) -> some View {
        VStack(spacing: 0) {
            Divider()
            if recorder.isRecording {
                // Live recording banner when user minimizes the recording sheet to check Library
                HStack(spacing: 12) {
                    Button {
                        if !isSplitView {
                            isLiveStudioSheetPresented = true
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(recorder.isPaused ? Color(red: 0.78, green: 0.48, blue: 0.10) : Color(red: 0.84, green: 0.23, blue: 0.18))
                                .frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(TimecodeFormatter.format(recorder.elapsed, showTenths: true))
                                    .font(.headline.monospacedDigit())
                                Text(L("dock.recording_banner"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        if recorder.isPaused {
                            recorder.resumeRecording()
                        } else {
                            recorder.pauseRecording()
                        }
                    } label: {
                        Image(systemName: recorder.isPaused ? "play.fill" : "pause.fill")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .background(Color(.secondarySystemFill), in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        stopAndSaveActiveRecording()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Color(red: 0.84, green: 0.23, blue: 0.18), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            } else {
                // Iconic 3-slot thumb dock: [Language Pill] — [68pt Red Record Button] — [Stealth Dark Screen]
                HStack {
                    // Left: 1-tap Speech Language selector (44pt hit target)
                    Menu {
                        Section(L("record.speech_lang")) {
                            ForEach(SpeechLocaleChoice.allCases) { choice in
                                Button {
                                    speechLocaleRaw = choice.rawValue
                                    if choice != .auto {
                                        customPriorityLocalesRaw = choice.rawValue
                                    }
                                } label: {
                                    let suffix = choice == .auto ? " → \(effectiveSpeechLocale)" : ""
                                    if speechChoice == choice {
                                        Label("\(choice.displayName)\(suffix)", systemImage: "checkmark")
                                    } else {
                                        Text("\(choice.displayName)\(suffix)")
                                    }
                                }
                            }
                            Button {
                                showGlobalPriorityLanguagesSheet = true
                            } label: {
                                Label(L("rescan.add_or_reorder"), systemImage: "line.3.horizontal.decrease.circle")
                            }
                        }
                        Section(L("record.ui_lang")) {
                            ForEach(AppUILanguage.allCases) { lang in
                                Button {
                                    uiLanguageRaw = lang.rawValue
                                } label: {
                                    if uiLanguage == lang {
                                        Label(lang.displayName, systemImage: "checkmark")
                                    } else {
                                        Text(lang.displayName)
                                    }
                                }
                            }
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "globe")
                                .font(.body.weight(.semibold))
                            Text(speechChoice == .auto ? String(effectiveSpeechLocale.prefix(2)).uppercased() : speechChoice.shortCode)
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(.primary)
                        .frame(width: 56, height: 48)
                        .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Spacer()

                    // Center: Iconic 68pt Apple Voice Memos / Google Recorder Red Record Circle
                    Button {
                        Task {
                            await startRecordingWithLocation()
                            if !isSplitView {
                                isLiveStudioSheetPresented = true
                            }
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.22), lineWidth: 3.5)
                                .frame(width: 68, height: 68)
                            Circle()
                                .fill(Color(red: 0.84, green: 0.23, blue: 0.18))
                                .frame(width: 54, height: 54)
                                .shadow(color: Color(red: 0.84, green: 0.23, blue: 0.18).opacity(0.35), radius: 6, y: 2)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("record.start"))

                    Spacer()

                    // Right: 1-tap Dark-Screen Stealth Recording (44pt+ hit target)
                    Button {
                        Task {
                            await startRecordingWithLocation()
                            isStealthPresented = true
                            server.broadcastSnapshot()
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "moon.fill")
                                .font(.body.weight(.semibold))
                            Text(L("dock.stealth"))
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.primary)
                        .frame(width: 56, height: 48)
                        .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("record.stealth.start"))
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            }
        }
        .background(.ultraThinMaterial)
    }

    // MARK: - Focused Full-Height Live Recording Studio (Zero Clutter, Pure Capture)

    private func focusedLiveRecordingStudio(isModalSheet: Bool) -> some View {
        VStack(spacing: 0) {
            // Live Header Status Strip
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(recorder.isPaused ? Color(red: 0.78, green: 0.48, blue: 0.10) : Color(red: 0.84, green: 0.23, blue: 0.18))
                        .frame(width: 9, height: 9)
                    Text(recorder.isPaused ? L("record.paused") : L("record.active"))
                        .font(.subheadline.weight(.semibold))
                }
                Spacer()
                Button {
                    showGlobalPriorityLanguagesSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                            .font(.caption2)
                        Text(speechChoice == .auto ? "Auto · \(recorder.transcriber.localeIdentifier)" : recorder.transcriber.localeIdentifier)
                            .font(.caption.monospacedDigit())
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color(.secondarySystemFill), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)

            // Large Crisp Monospaced Timer + Real-Time Acoustic Activity Pill
            VStack(spacing: 8) {
                Text(TimecodeFormatter.format(recorder.elapsed, showTenths: true))
                    .font(.system(size: 52, weight: .semibold, design: .monospaced))
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text(ReVoxL10n.activityLabel(recorder.currentActivity, language: uiLanguage))
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            recorder.currentActivity == .speech
                                ? Color(red: 0.84, green: 0.23, blue: 0.18).opacity(0.18)
                                : (recorder.currentActivity == .ambientMotion ? Color(red: 0.78, green: 0.48, blue: 0.10).opacity(0.18) : Color.secondary.opacity(0.12)),
                            in: Capsule()
                        )

                    if !recorder.liveSpeakers.isEmpty {
                        ForEach(recorder.liveSpeakers.prefix(4)) { spk in
                            HStack(spacing: 4) {
                                SpeakerAvatarView(speaker: spk, size: 16)
                                Text(spk.displayName == "Speaker \(spk.id)" ? "\(spk.id)·\(ReVoxL10n.voiceLabel(spk.voiceEstimate, language: uiLanguage))" : spk.displayName)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .padding(.leading, 4)
                            .padding(.trailing, 8)
                            .padding(.vertical, 3)
                            .background(
                                recorder.currentSpeakerId == spk.id ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.14),
                                in: Capsule()
                            )
                        }
                    }
                }
            }
            .padding(.top, 18)
            .padding(.bottom, 16)

            // Clean Real-Time Acoustic Waveform Visualizer (Speech = Vermilion, Motion = Amber, Quiet = Dim)
            LiveWaveformBarsView(samples: recorder.liveSamples)
                .frame(height: 92)
                .padding(.horizontal, 16)

            // Google Recorder-style Live CC Transcript Feed
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(L("record.live_transcript"), systemImage: "captions.bubble.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let note = recorder.liveContextRefinementNote {
                        Label("\(L("context.refined_badge")) \(note)", systemImage: "sparkles")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                    }
                    Spacer()
                    if !recorder.liveBookmarks.isEmpty {
                        Label("\(recorder.liveBookmarks.count)", systemImage: "bookmark.fill")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tint)
                    }
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if recorder.liveSegments.isEmpty && recorder.livePartialTranscript.isEmpty {
                                Text(L("list.live_placeholder"))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 8)
                            } else {
                                ForEach(recorder.liveSegments) { seg in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(TimecodeFormatter.format(seg.startTime)) · \(seg.speakerLabel)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                        Text(seg.text)
                                            .font(.body)
                                    }
                                    .id(seg.id)
                                }
                                if !recorder.livePartialTranscript.isEmpty {
                                    Text("\(recorder.livePartialTranscript) ▍")
                                        .font(.title3.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .id("live-partial")
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: recorder.livePartialTranscript) { _, _ in
                        proxy.scrollTo("live-partial", anchor: .bottom)
                    }
                    .onChange(of: recorder.liveSegments.count) { _, _ in
                        if let lastId = recorder.liveSegments.last?.id {
                            proxy.scrollTo(recorder.livePartialTranscript.isEmpty ? AnyHashable(lastId) : AnyHashable("live-partial"), anchor: .bottom)
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.top, 14)

            // Bottom Thumb Controls: [Bookmark] — [Pause / Resume] — [Stop & Save]
            HStack(spacing: 28) {
                Button {
                    _ = recorder.addLiveBookmark()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "bookmark.fill")
                            .font(.title3)
                            .frame(width: 52, height: 52)
                            .background(Color(.secondarySystemFill), in: Circle())
                        Text(L("record.bookmark"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)

                Button {
                    if recorder.isPaused {
                        recorder.resumeRecording()
                    } else {
                        recorder.pauseRecording()
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: recorder.isPaused ? "play.fill" : "pause.fill")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 68, height: 68)
                            .background(Color(.tertiarySystemFill), in: Circle())
                        Text(recorder.isPaused ? L("record.resume") : L("record.pause"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)

                Button {
                    stopAndSaveActiveRecording()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "stop.fill")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(Color(red: 0.84, green: 0.23, blue: 0.18), in: Circle())
                        Text(L("common.done"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 20)
        }
        .background(Color(.systemGroupedBackground))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Button {
                        recorder.openSystemMicrophoneModePicker()
                    } label: {
                        Label("AirPods / Mic: \(recorder.systemMicrophoneModeLabel)", systemImage: "airpodspro")
                    }
                } label: {
                    Label("Mic", systemImage: "waveform.badge.mic")
                }

                if pipController.isSupported {
                    Button {
                        pipController.togglePiP()
                    } label: {
                        Label("PiP", systemImage: pipController.isPiPActive ? "pip.exit" : "pip.enter")
                    }
                }

                Button {
                    isLiveStudioSheetPresented = false
                    isStealthPresented = true
                    server.broadcastSnapshot()
                } label: {
                    Label(L("dock.stealth"), systemImage: "moon.fill")
                }
            }
            if isModalSheet {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("common.hide")) {
                        isLiveStudioSheetPresented = false
                    }
                }
            }
        }
    }

    // MARK: - Tab 2: Albums (People & Places Map — Google Photos for Audio)

    private var albumsContainerView: some View {
        VStack(spacing: 0) {
            Picker("Album Mode", selection: $selectedAlbumSegment) {
                Text(L("tab.people")).tag(0)
                Text(L("tab.places")).tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            if selectedAlbumSegment == 0 {
                PeopleDirectoryView(
                    store: store,
                    recorder: recorder,
                    passkeyManager: passkeyManager
                )
            } else {
                PlacesDirectoryView(
                    store: store,
                    recorder: recorder,
                    passkeyManager: passkeyManager
                )
            }
        }
        .navigationTitle(L("tab.albums"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Tab 3: Consolidated Settings & Remote

    private var settingsContainerView: some View {
        RemoteBridgeView(
            server: server,
            recorder: recorder,
            locationService: locationService,
            pipController: pipController,
            bgNotifications: bgNotifications,
            stealthFaceMode: $stealthFaceMode,
            uiLanguageRaw: $uiLanguageRaw,
            speechLocaleRaw: $speechLocaleRaw
        )
    }

    // MARK: - Recording Actions & LAN / PiP / Notification Bridge Wiring

    private func startRecordingWithLocation(
        title: String? = nil,
        sourceKind: RecordingSourceKind = .microphone,
        lockWithPasskey: Bool = false
    ) async {
        let candidates = activePrioritizedLocales
        await recorder.startRecording(
            title: title,
            localeIdentifier: effectiveSpeechLocale,
            autoDetectLanguage: speechChoice == .auto || candidates.count > 1,
            candidateLocales: candidates,
            knownPeople: store.voicePeople,
            sourceKind: sourceKind,
            lockWithPasskey: lockWithPasskey,
            location: locationService.isGeotaggingEnabled ? locationService.latestLocation : nil
        )
        if locationService.isGeotaggingEnabled {
            Task {
                let resolved = await locationService.captureCurrentLocation()
                recorder.attachLocationToActiveRecording(resolved)
            }
        }
    }

    private func stopAndSaveActiveRecording() {
        if let saved = recorder.stopRecording() {
            store.add(saved)
            schedulePostRecordingRefinement(for: saved)
        }
        isLiveStudioSheetPresented = false
        isStealthPresented = false
        pipController.stopPiP()
        bgNotifications.clearActiveRecordingNotification()
        bgNotifications.clearNowPlaying()
    }

    /// Runs an automatic high-accuracy background full-file transcription pass (iOS 26+ SpeechAnalyzer
    /// + true auto-language detection) immediately after recording stops so live partial noise or
    /// mismatched UI/audio languages (e.g. English Keynote on a zh-TW iPhone) are refined cleanly.
    private func schedulePostRecordingRefinement(for session: RecordingSession) {
        guard let fileName = session.audioFileName else { return }
        let fileURL = recorder.audioDirectoryURL().appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }

        let shouldAutoDetect = (speechChoice == .auto || activePrioritizedLocales.count > 1)
        let preferredLocales = activePrioritizedLocales

        store.refiningSessionIds.insert(session.id)
        store.setProgress(
            sessionId: session.id,
            label: shouldAutoDetect ? "Detecting language & refining transcript..." : "Refining transcript (\(effectiveSpeechLocale))...",
            fraction: nil
        )
        Task {
            defer {
                store.refiningSessionIds.remove(session.id)
                store.clearProgress(sessionId: session.id)
            }
            let result = await SpeechTranscriber.transcribeFileAutoDetect(
                url: fileURL,
                preferredLocales: preferredLocales,
                autoDetect: shouldAutoDetect,
                activitySamples: session.activitySamples,
                speakers: session.speakers
            )
            if !result.segments.isEmpty {
                store.replaceTranscript(
                    sessionId: session.id,
                    segments: result.segments,
                    localeIdentifier: result.detectedLocale
                )
                server.broadcastSnapshot()
            }
        }
    }

    private func wireBridge() {
        callMonitor.onCallStateChanged = { isOnCall in
            if isOnCall && recorder.isRecording && !recorder.isPaused {
                recorder.pauseRecording()
                pausedByPhoneCall = true
            } else if !isOnCall && pausedByPhoneCall && recorder.isRecording && recorder.isPaused {
                pausedByPhoneCall = false
                recorder.resumeRecording()
            }
        }

        recorder.onTelemetryTick = {
            server.broadcastSnapshot()
            let caption = recorder.transcriber.livePartialText.isEmpty
                ? (recorder.liveSegments.last?.text ?? "")
                : recorder.transcriber.livePartialText
            pipController.updateRecordingState(
                isRecording: recorder.isRecording,
                isPaused: recorder.isPaused,
                elapsed: recorder.elapsed,
                activity: recorder.currentActivity,
                recentSamples: recorder.liveSamples,
                liveCaption: caption,
                speakerCount: recorder.liveSpeakers.count
            )
            if !recorder.isRecording {
                bgNotifications.clearActiveRecordingNotification()
                if !recorder.isPlaying {
                    bgNotifications.clearNowPlaying()
                }
            }
        }

        pipController.onTogglePauseFromPiP = { shouldPlay in
            if shouldPlay {
                if recorder.isRecording && recorder.isPaused {
                    recorder.resumeRecording()
                }
            } else {
                if recorder.isRecording && !recorder.isPaused {
                    recorder.pauseRecording()
                }
            }
            server.broadcastSnapshot()
        }

        bgNotifications.onTogglePause = {
            if recorder.isRecording {
                if recorder.isPaused {
                    recorder.resumeRecording()
                } else {
                    recorder.pauseRecording()
                }
                bgNotifications.postActiveRecordingNotification(
                    elapsed: recorder.elapsed,
                    isPaused: recorder.isPaused,
                    bookmarkCount: recorder.liveBookmarks.count
                )
            }
        }

        bgNotifications.onBookmark = {
            if recorder.isRecording {
                _ = recorder.addLiveBookmark(note: "Notification mark")
                bgNotifications.postActiveRecordingNotification(
                    elapsed: recorder.elapsed,
                    isPaused: recorder.isPaused,
                    bookmarkCount: recorder.liveBookmarks.count
                )
            }
        }

        bgNotifications.onStopAndSave = {
            stopAndSaveActiveRecording()
        }

        bgNotifications.onRemotePlayToggle = {
            if recorder.isRecording {
                if recorder.isPaused {
                    recorder.resumeRecording()
                } else {
                    recorder.pauseRecording()
                }
            } else if let selected = store.selectedSession, !passkeyManager.isLocked(selected) {
                recorder.loadAndTogglePlay(session: selected)
            }
        }

        bgNotifications.onRemoteSkipForward = {
            if let selected = store.selectedSession, !passkeyManager.isLocked(selected) {
                recorder.seek(to: recorder.playbackTime + 15, in: selected)
            }
        }

        bgNotifications.onRemoteSkipBackward = {
            if let selected = store.selectedSession, !passkeyManager.isLocked(selected) {
                recorder.seek(to: recorder.playbackTime - 15, in: selected)
            }
        }

        server.snapshotProvider = {
            RecorderStateSnapshot(
                deviceName: UIDevice.current.name,
                deviceClass: UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone",
                isRecording: recorder.isRecording,
                isPaused: recorder.isPaused,
                isStealthActive: isStealthPresented,
                elapsed: recorder.elapsed,
                currentLevel: recorder.currentLevel,
                currentActivity: recorder.currentActivity,
                currentSpeakerId: recorder.currentSpeakerId,
                detectedSpeakerCount: recorder.liveSpeakers.count,
                activeSessionId: store.selectedSessionId,
                playbackTime: recorder.playbackTime,
                isPlaying: recorder.isPlaying,
                livePartialTranscript: recorder.transcriber.livePartialText,
                localeIdentifier: effectiveSpeechLocale,
                audioCaptureMode: recorder.captureMode,
                lanAddress: server.lanAddress,
                lanPort: Int(server.port),
                connectedClients: server.connectedWebSocketCount
            )
        }

        server.isSessionLockedProvider = { session in
            passkeyManager.isLocked(session)
        }

        server.onAuthorizePasskeyPairing = { clientLabel in
            await passkeyManager.authorize(
                reason: "Approve Webapp Remote (\(clientLabel)) to connect to ReVox"
            )
        }

        server.onSetPasskeyProtection = { sessionId, enabled in
            store.setPasskeyProtection(sessionId: sessionId, enabled: enabled)
            if enabled {
                passkeyManager.lock(sessionId: sessionId)
            }
        }

        server.sessionsProvider = { store.sessions }
        server.peopleProvider = { store.voicePeople }
        server.placesProvider = { store.places }
        server.onRenamePerson = { personId, name in
            store.renamePerson(personId: personId, newName: name)
        }

        server.searchProvider = { query in
            store.searchTranscripts(query: query, excludeLocked: true).map { pair in
                [
                    "sessionId": pair.session.id,
                    "sessionTitle": pair.session.title,
                    "startTime": pair.segment.startTime,
                    "speakerLabel": pair.segment.speakerLabel,
                    "kind": pair.segment.kind.rawValue,
                    "text": pair.segment.text
                ]
            }
        }

        server.onStartRecording = { title, locale, stealth in
            if let loc = locale, !loc.isEmpty, SpeechLocaleChoice(rawValue: loc) != nil {
                speechLocaleRaw = loc
            }
            await startRecordingWithLocation(title: title)
            if stealth == true {
                isStealthPresented = true
            }
            server.broadcastSnapshot()
        }

        server.onStopRecording = {
            let saved = recorder.stopRecording()
            if let saved {
                store.add(saved)
                schedulePostRecordingRefinement(for: saved)
            }
            isLiveStudioSheetPresented = false
            isStealthPresented = false
            pipController.stopPiP()
            bgNotifications.clearActiveRecordingNotification()
            server.broadcastSnapshot()
            return saved
        }

        server.onPauseRecording = {
            recorder.pauseRecording()
            server.broadcastSnapshot()
        }

        server.onResumeRecording = {
            recorder.resumeRecording()
            server.broadcastSnapshot()
        }

        server.onSetStealth = { enabled in
            isStealthPresented = enabled
            server.broadcastSnapshot()
        }

        server.onSeek = { sessionId, time in
            if let sid = sessionId, let found = store.sessions.first(where: { $0.id == sid }) {
                store.selectedSessionId = sid
                recorder.seek(to: time, in: found)
            } else if let selected = store.selectedSession {
                recorder.seek(to: time, in: selected)
            }
            server.broadcastSnapshot()
        }

        server.onAddBookmark = { sessionId, time, note in
            if recorder.isRecording {
                return recorder.addLiveBookmark(note: note)
            }
            let sid = sessionId ?? store.selectedSessionId ?? store.sessions.first?.id ?? ""
            return store.addBookmark(sessionId: sid, time: time, note: note)
        }
    }

    #if DEBUG
    @MainActor
    private func runDemoLaunchModeIfRequested() async {
        let args = ProcessInfo.processInfo.arguments
        if let langIdx = args.firstIndex(of: "-revoxDemoLang"), langIdx + 1 < args.count {
            uiLanguageRaw = args[langIdx + 1]
        }
        guard let modeIdx = args.firstIndex(of: "-revoxDemoScreen"), modeIdx + 1 < args.count else {
            return
        }
        let mode = args[modeIdx + 1]
        try? await Task.sleep(nanoseconds: 700_000_000)

        let richSession = store.sessions.first(where: { !$0.isPasskeyProtected && !$0.transcript.isEmpty && !$0.speakers.isEmpty }) ?? store.sessions.first
        switch mode {
        case "library":
            activeTabIndex = 0
            if let s = richSession {
                recorder.playbackSkipMode = .speechOnly
                recorder.seek(to: 14.5, in: s)
            }
        case "details":
            activeTabIndex = 0
            if let s = richSession {
                store.selectedSessionId = s.id
                recorder.playbackSkipMode = .speechOnly
                recorder.seek(to: 24.0, in: s)
                pushedDetailSessionId = s.id
            }
        case "live":
            await startRecordingWithLocation(title: "Product Review")
            isLiveStudioSheetPresented = true
        case "stealth":
            await startRecordingWithLocation(title: "Stealth Note")
            stealthFaceMode = .standbyClock
            isStealthPresented = true
        case "people":
            activeTabIndex = 1
            selectedAlbumSegment = 0
        case "tour":
            // Real live in-app walkthrough for Simulator screen recording (~15s)
            activeTabIndex = 0
            if let s = richSession {
                recorder.playbackSkipMode = .speechOnly
                recorder.seek(to: 12.0, in: s)
                recorder.loadAndTogglePlay(session: s)
            }
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            if let s = richSession {
                store.selectedSessionId = s.id
                pushedDetailSessionId = s.id
            }
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            recorder.pausePlayback()
            pushedDetailSessionId = nil
            try? await Task.sleep(nanoseconds: 700_000_000)
            await startRecordingWithLocation(title: "Live Studio Demo")
            isLiveStudioSheetPresented = true
            try? await Task.sleep(nanoseconds: 3_600_000_000)
            stealthFaceMode = .standbyClock
            isStealthPresented = true
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            isStealthPresented = false
            isLiveStudioSheetPresented = false
            _ = recorder.stopRecording()
        default:
            break
        }
    }
    #endif
}

// MARK: - Subtle Google Recorder-Style Row Sparkline & Live Waveform Views

private struct MiniActivityStripView: View {
    let samples: [ActivitySample]
    var duration: Double = 1
    var currentTime: Double? = nil
    var onSeek: ((Double) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                let count = 52
                guard !samples.isEmpty else { return }
                let barW = max(1.5, (size.width - CGFloat(count - 1) * 1.5) / CGFloat(count))
                let safeDur = max(duration, 0.1)
                let playFrac = currentTime.map { min(1.0, max(0.0, $0 / safeDur)) }

                for i in 0..<count {
                    let frac = Double(i) / Double(count)
                    let sampleIdx = min(samples.count - 1, Int(frac * Double(samples.count)))
                    let sample = samples[sampleIdx]
                    let h = max(3.0, size.height * CGFloat(sample.level))
                    let x = CGFloat(i) * (barW + 1.5)
                    let y = (size.height - h) / 2
                    let isPast = playFrac.map { frac <= $0 } ?? true
                    let color: Color
                    switch sample.kind {
                    case .speech: color = Color(red: 0.84, green: 0.23, blue: 0.18).opacity(isPast ? 0.92 : 0.36)
                    case .ambientMotion: color = Color(red: 0.78, green: 0.48, blue: 0.10).opacity(isPast ? 0.86 : 0.32)
                    case .quiet: color = Color.secondary.opacity(isPast ? 0.35 : 0.18)
                    }
                    ctx.fill(
                        Path(roundedRect: CGRect(x: x, y: y, width: barW, height: h), cornerRadius: 1),
                        with: .color(color)
                    )
                }

                if let playFrac {
                    let px = CGFloat(playFrac) * max(1, size.width - 2)
                    ctx.fill(
                        Path(roundedRect: CGRect(x: px, y: 0, width: 2, height: size.height), cornerRadius: 1),
                        with: .color(Color.accentColor)
                    )
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard let onSeek, currentTime != nil else { return }
                        let ratio = min(1.0, max(0.0, value.location.x / max(1, geo.size.width)))
                        onSeek(ratio * max(duration, 0.1))
                    }
            )
        }
    }
}

private struct LiveWaveformBarsView: View {
    let samples: [ActivitySample]

    var body: some View {
        Canvas { ctx, size in
            let barCount = 56
            let recent = Array(samples.suffix(barCount))
            let gap: CGFloat = 3
            let barW = max(2, (size.width - gap * CGFloat(barCount - 1)) / CGFloat(barCount))

            for i in 0..<barCount {
                let offset = barCount - recent.count
                let sample: ActivitySample? = i >= offset ? recent[i - offset] : nil
                let lvl = CGFloat(sample?.level ?? 0.06)
                let h = max(5, size.height * min(1.0, lvl))
                let x = CGFloat(i) * (barW + gap)
                let y = (size.height - h) / 2

                let color: Color
                switch sample?.kind {
                case .speech: color = Color(red: 0.84, green: 0.23, blue: 0.18)
                case .ambientMotion: color = Color(red: 0.78, green: 0.48, blue: 0.10)
                default: color = Color.secondary.opacity(0.32)
                }
                ctx.fill(
                    Path(roundedRect: CGRect(x: x, y: y, width: barW, height: h), cornerRadius: 2),
                    with: .color(color)
                )
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
