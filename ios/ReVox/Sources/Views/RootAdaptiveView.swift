import SwiftUI
import UIKit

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

    @State private var librarySearchQuery: String = ""
    @State private var selectedAlbumSegment: Int = 0 // 0 = People, 1 = Places
    @State private var showSettingsSheetInSplit: Bool = false
    @State private var showAlbumsSheetInSplit: Bool = false
    @State private var showYouTubeImportSheet: Bool = false
    @State private var showCallSheet: Bool = false
    @State private var pausedByPhoneCall: Bool = false
    @State private var filterPersonId: String? = nil
    @State private var filterPlaceId: String? = nil
    @State private var splitVisibility: NavigationSplitViewVisibility = .all

    public init() {}

    private var uiLanguage: AppUILanguage {
        AppUILanguage(rawValue: uiLanguageRaw) ?? .auto
    }

    private var speechChoice: SpeechLocaleChoice {
        SpeechLocaleChoice(rawValue: speechLocaleRaw) ?? .auto
    }

    private var effectiveSpeechLocale: String {
        speechChoice.resolvedLocaleIdentifier(uiLanguage: uiLanguage)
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
                                "Select a Recording",
                                systemImage: "waveform",
                                description: Text("Tap the red button to start recording or select a saved session.")
                            )
                        }
                    }
                    .sheet(isPresented: $showAlbumsSheetInSplit) {
                        NavigationStack {
                            albumsContainerView
                                .toolbar {
                                    ToolbarItem(placement: .confirmationAction) {
                                        Button("Done") { showAlbumsSheetInSplit = false }
                                    }
                                }
                        }
                    }
                    .sheet(isPresented: $showSettingsSheetInSplit) {
                        NavigationStack {
                            settingsContainerView
                                .toolbar {
                                    ToolbarItem(placement: .confirmationAction) {
                                        Button("Done") { showSettingsSheetInSplit = false }
                                    }
                                }
                        }
                    }
                } else {
                    // iPhone & folded iPhone Duo — clean 3-tab Apple Voice Memos / Google Recorder architecture
                    TabView {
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
                        }
                        .tabItem {
                            Label(L("tab.library"), systemImage: "waveform")
                        }

                        NavigationStack {
                            albumsContainerView
                        }
                        .tabItem {
                            Label(L("tab.albums"), systemImage: "person.2.crop.square.stack")
                        }

                        NavigationStack {
                            settingsContainerView
                        }
                        .tabItem {
                            Label(L("tab.settings"), systemImage: "gearshape")
                        }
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
            bgNotifications.requestPermissionIfNeeded()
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
            Task {
                if let imported = try? await CallAudioAnalyzer.importCallAudioFile(
                    from: incomingURL,
                    destinationDir: recorder.audioDirectoryURL(),
                    title: nil,
                    localeIdentifier: effectiveSpeechLocale,
                    lockWithPasskey: true
                ) {
                    store.add(imported)
                    passkeyManager.lock(sessionId: imported.id)
                }
            }
        }
    }

    // MARK: - Secondary Import Tools Menu (+)

    private var importToolsMenu: some View {
        Menu {
            Button {
                showCallSheet = true
            } label: {
                Label(L("record.call"), systemImage: "phone.badge.waveform.fill")
            }
            Button {
                showYouTubeImportSheet = true
            } label: {
                Label("YouTube URL Test Input", systemImage: "play.rectangle.fill")
            }
        } label: {
            Label("Import", systemImage: "plus.circle")
        }
    }

    // MARK: - Home Screen: Recordings List (Apple Voice Memos / Google Recorder Feel)

    private func recordingsHomeList(isSplitView: Bool) -> some View {
        List(selection: isSplitView ? $store.selectedSessionId : nil) {
            if let dl = store.modelDownload {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("Downloading Speech Model (\(dl.locale))", systemImage: "arrow.down.circle.fill")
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
                        Button("Clear") {
                            filterPersonId = nil
                            filterPlaceId = nil
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }

            if filteredSessions.isEmpty {
                ContentUnavailableView(
                    "No Recordings",
                    systemImage: "waveform",
                    description: Text(librarySearchQuery.isEmpty ? "Tap the red record button below to capture your first recording." : "No recordings matched \"\(librarySearchQuery)\".")
                )
            } else {
                Section {
                    ForEach(filteredSessions) { session in
                        if isSplitView {
                            sessionRow(session)
                                .tag(session.id)
                        } else {
                            NavigationLink {
                                SessionDetailView(session: session, recorder: recorder, store: store, passkeyManager: passkeyManager)
                            } label: {
                                sessionRow(session)
                            }
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            store.delete(id: filteredSessions[idx].id)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $librarySearchQuery, prompt: L("search.library"))
    }

    private func sessionRow(_ session: RecordingSession) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if session.isPasskeyProtected {
                    Image(systemName: passkeyManager.isLocked(session) ? "lock.fill" : "lock.open.fill")
                        .font(.caption)
                        .foregroundStyle(.tint)
                }
                Text(session.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text(TimecodeFormatter.format(session.duration))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            // Subtle Google Recorder-style acoustic activity sparkline
            MiniActivityStripView(samples: session.activitySamples)
                .frame(height: 14)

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
                            Text(coverage == 0 ? "Not scanned yet · Play to transcribe" : "YouTube transcript scanned \(Int((coverage * 100).rounded()))%")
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

            HStack(spacing: 8) {
                Text(session.createdAt, style: .date)
                    .foregroundStyle(.secondary)
                if !session.speakers.isEmpty {
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(session.participantSummary.conciseLabel)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if let loc = session.location {
                    Label(loc.placeName, systemImage: "mappin")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .font(.caption)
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
                                } label: {
                                    let suffix = choice == .auto ? " → \(effectiveSpeechLocale)" : ""
                                    if speechChoice == choice {
                                        Label("\(choice.displayName)\(suffix)", systemImage: "checkmark")
                                    } else {
                                        Text("\(choice.displayName)\(suffix)")
                                    }
                                }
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
                HStack(spacing: 6) {
                    Text(speechChoice == .auto ? "Auto · \(recorder.transcriber.localeIdentifier)" : recorder.transcriber.localeIdentifier)
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(.secondarySystemFill), in: Capsule())
                }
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
                    Text(recorder.currentActivity.label)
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
                            Text("\(spk.id)·\(spk.voiceEstimate.shortLabel)")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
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
                            if recorder.liveSegments.isEmpty && recorder.transcriber.livePartialText.isEmpty {
                                Text("Speak naturally — live captions appear here while audio records safely in the background or dark screen.")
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
                                if !recorder.transcriber.livePartialText.isEmpty {
                                    Text(recorder.transcriber.livePartialText)
                                        .font(.title3.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .id("live-partial")
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: recorder.transcriber.livePartialText) { _, _ in
                        withAnimation { proxy.scrollTo("live-partial", anchor: .bottom) }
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
                        Text("Done")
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
                    Button("Hide") {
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
        let candidates = SpeechLocaleChoice.prioritizedLocales(uiLanguage: uiLanguage)
        await recorder.startRecording(
            title: title,
            localeIdentifier: effectiveSpeechLocale,
            autoDetectLanguage: speechChoice == .auto,
            candidateLocales: candidates,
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

        let shouldAutoDetect = (speechChoice == .auto)
        let preferredLocales = shouldAutoDetect
            ? SpeechLocaleChoice.prioritizedLocales(uiLanguage: uiLanguage)
            : [effectiveSpeechLocale]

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
}

// MARK: - Subtle Google Recorder-Style Row Sparkline & Live Waveform Views

private struct MiniActivityStripView: View {
    let samples: [ActivitySample]

    var body: some View {
        Canvas { ctx, size in
            let count = 48
            guard !samples.isEmpty else { return }
            let barW = max(1.5, (size.width - CGFloat(count - 1) * 1.5) / CGFloat(count))
            for i in 0..<count {
                let sampleIdx = min(samples.count - 1, Int(Double(i) / Double(count) * Double(samples.count)))
                let sample = samples[sampleIdx]
                let h = max(2.5, size.height * CGFloat(sample.level))
                let x = CGFloat(i) * (barW + 1.5)
                let y = (size.height - h) / 2
                let color: Color
                switch sample.kind {
                case .speech: color = Color(red: 0.84, green: 0.23, blue: 0.18).opacity(0.85)
                case .ambientMotion: color = Color(red: 0.78, green: 0.48, blue: 0.10).opacity(0.80)
                case .quiet: color = Color.secondary.opacity(0.28)
                }
                ctx.fill(
                    Path(roundedRect: CGRect(x: x, y: y, width: barW, height: h), cornerRadius: 1),
                    with: .color(color)
                )
            }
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
