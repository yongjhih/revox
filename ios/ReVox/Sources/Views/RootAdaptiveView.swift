import SwiftUI
import UIKit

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
    @State private var stealthFaceMode: StealthFaceMode = .pureBlack
    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue
    @AppStorage("revox.speechLocale") private var speechLocaleRaw: String = SpeechLocaleChoice.auto.rawValue
    @State private var liveFilter: TimelineActivityFilter = .all
    @State private var showRemoteSheetInSplit: Bool = false
    @State private var showPeopleSheetInSplit: Bool = false
    @State private var showPlacesSheetInSplit: Bool = false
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

    public var body: some View {
        GeometryReader { geo in
            let useDualPane = horizontalSizeClass == .regular || geo.size.width >= 680

            Group {
                if useDualPane {
                    // iPad & unfolded iPhone Duo dual-pane studio
                    NavigationSplitView(columnVisibility: $splitVisibility) {
                        libraryListView(isSplitView: true)
                            .navigationTitle("ReVox")
                            .toolbar {
                                ToolbarItemGroup(placement: .topBarTrailing) {
                                    Button {
                                        showCallSheet = true
                                    } label: {
                                        Label("Phone Call", systemImage: "phone.badge.waveform.fill")
                                    }
                                    Button {
                                        showYouTubeImportSheet = true
                                    } label: {
                                        Label("YouTube URL", systemImage: "play.rectangle.fill")
                                    }
                                    Button {
                                        showPeopleSheetInSplit = true
                                    } label: {
                                        Label("People", systemImage: "person.2.fill")
                                    }
                                    Button {
                                        showPlacesSheetInSplit = true
                                    } label: {
                                        Label("Places", systemImage: "map.fill")
                                    }
                                    Button {
                                        showRemoteSheetInSplit = true
                                    } label: {
                                        Label("Remote & MCP", systemImage: server.isRunning ? "dot.radiowaves.left.and.right" : "wifi.slash")
                                    }
                                    Button {
                                        isStealthPresented = true
                                    } label: {
                                        Label("Dark Screen", systemImage: "moon.fill")
                                    }
                                }
                            }
                    } detail: {
                        if recorder.isRecording {
                            liveCaptureStudioView
                        } else if let selected = store.selectedSession {
                            SessionDetailView(session: selected, recorder: recorder, store: store, passkeyManager: passkeyManager)
                        } else {
                            ContentUnavailableView(
                                "Select a Recording",
                                systemImage: "waveform",
                                description: Text("Choose a session from the sidebar or start a discreet capture.")
                            )
                        }
                    }
                    .sheet(isPresented: $showPeopleSheetInSplit) {
                        NavigationStack {
                            PeopleDirectoryView(
                                store: store,
                                recorder: recorder,
                                passkeyManager: passkeyManager
                            )
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { showPeopleSheetInSplit = false }
                                }
                            }
                        }
                    }
                    .sheet(isPresented: $showPlacesSheetInSplit) {
                        NavigationStack {
                            PlacesDirectoryView(
                                store: store,
                                recorder: recorder,
                                passkeyManager: passkeyManager
                            )
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { showPlacesSheetInSplit = false }
                                }
                            }
                        }
                    }
                    .sheet(isPresented: $showRemoteSheetInSplit) {
                        NavigationStack {
                            RemoteBridgeView(
                                server: server,
                                stealthFaceMode: $stealthFaceMode,
                                uiLanguageRaw: $uiLanguageRaw,
                                speechLocaleRaw: $speechLocaleRaw
                            )
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { showRemoteSheetInSplit = false }
                                }
                            }
                        }
                    }
                } else {
                    // iPhone & folded iPhone Duo compact native TabView
                    TabView {
                        NavigationStack {
                            liveCaptureStudioView
                                .navigationTitle("ReVox")
                        }
                        .tabItem {
                            Label(L("tab.record"), systemImage: "mic.fill")
                        }

                        NavigationStack {
                            libraryListView(isSplitView: false)
                                .navigationTitle(L("tab.library"))
                                .toolbar {
                                    ToolbarItemGroup(placement: .topBarTrailing) {
                                        Button {
                                            showCallSheet = true
                                        } label: {
                                            Label("Phone Call", systemImage: "phone.badge.waveform.fill")
                                        }
                                        Button {
                                            showYouTubeImportSheet = true
                                        } label: {
                                            Label("YouTube Test Input", systemImage: "play.rectangle.fill")
                                        }
                                    }
                                }
                        }
                        .tabItem {
                            Label(L("tab.library"), systemImage: "waveform.path.ecg")
                        }

                        NavigationStack {
                            PeopleDirectoryView(
                                store: store,
                                recorder: recorder,
                                passkeyManager: passkeyManager
                            )
                        }
                        .tabItem {
                            Label(L("tab.people"), systemImage: "person.2.fill")
                        }

                        NavigationStack {
                            PlacesDirectoryView(
                                store: store,
                                recorder: recorder,
                                passkeyManager: passkeyManager
                            )
                        }
                        .tabItem {
                            Label(L("tab.places"), systemImage: "map.fill")
                        }

                        NavigationStack {
                            RemoteBridgeView(
                                server: server,
                                stealthFaceMode: $stealthFaceMode,
                                uiLanguageRaw: $uiLanguageRaw,
                                speechLocaleRaw: $speechLocaleRaw
                            )
                        }
                        .tabItem {
                            Label(L("tab.remote"), systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                }
            }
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
            // Supports iOS Share / Open-In directly from Apple Notes / Voice Memos (iOS 18+ Phone Call Recordings)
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

    // MARK: - Live Capture & Discreet Controls View

    private var liveCaptureStudioView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Status & posture header + 1-tap UI & Speech Language switchers (en / zh-TW / zh-CN / ja / ko + Auto)
                HStack {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(recorder.isRecording ? Color(red: 0.84, green: 0.23, blue: 0.18) : (server.isRunning ? Color.green : Color.secondary))
                            .frame(width: 9, height: 9)
                        Text(recorder.isRecording ? (recorder.isPaused ? L("record.paused") : L("record.active")) : L("record.ready"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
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
                        Label(
                            speechChoice == .auto ? "Auto·\(effectiveSpeechLocale.prefix(2).uppercased())" : speechChoice.shortCode,
                            systemImage: "globe"
                        )
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                    }
                    .disabled(recorder.isRecording)
                }

                // Live visual activity track
                ActivityTimelineView(
                    samples: recorder.liveSamples,
                    spikes: [],
                    bookmarks: recorder.liveBookmarks,
                    duration: max(15, recorder.elapsed),
                    currentTime: recorder.elapsed,
                    isPlaying: false,
                    isLiveRecording: true,
                    filter: $liveFilter,
                    skipSilence: .constant(false),
                    playbackRate: 1.0,
                    onSeek: { _ in },
                    onTogglePlay: {},
                    onPrevSpike: {},
                    onNextSpike: {},
                    onCycleRate: {},
                    onBookmark: { _ = recorder.addLiveBookmark() }
                )

                // Large crisp elapsed counter
                HStack(alignment: .firstTextBaseline) {
                    Text(TimecodeFormatter.format(recorder.elapsed, showTenths: true))
                        .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                    Spacer()
                    Text(recorder.currentActivity.label)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            recorder.currentActivity == .speech
                                ? Color(red: 0.84, green: 0.23, blue: 0.18).opacity(0.18)
                                : (recorder.currentActivity == .ambientMotion ? Color(red: 0.78, green: 0.48, blue: 0.10).opacity(0.18) : Color.secondary.opacity(0.12)),
                            in: Capsule()
                        )
                }

                if !recorder.liveSpeakers.isEmpty {
                    HStack(spacing: 8) {
                        Label("\(recorder.liveSpeakers.count) speakers", systemImage: "person.2.wave.2.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(recorder.liveSpeakers) { spk in
                            Text("\(spk.id)·\(spk.voiceEstimate.shortLabel)")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    recorder.currentSpeakerId == spk.id ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.14),
                                    in: Capsule()
                                )
                        }
                    }
                }

                // Live On-Device Transcript Preview
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("record.live_transcript"))
                        .font(.headline)
                    if recorder.transcriber.livePartialText.isEmpty && recorder.liveSegments.isEmpty {
                        Text("Speech segments appear here in real time while audio is recorded safely in the background or dark screen.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(recorder.liveSegments) { seg in
                                Text("\(TimecodeFormatter.format(seg.startTime)) — \(seg.text)")
                                    .font(.subheadline)
                            }
                            if !recorder.transcriber.livePartialText.isEmpty {
                                Text(recorder.transcriber.livePartialText)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                // Capture Audio Profile (Voice Isolation / Standard / Spatial Audio) + AirPods System Mic Mode + Geotagging + Sleep Monitor
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(L("record.audio_mode"), systemImage: "waveform.badge.mic")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button {
                            recorder.openSystemMicrophoneModePicker()
                        } label: {
                            Label("Mic: \(recorder.systemMicrophoneModeLabel)", systemImage: "airpodspro")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Picker("Capture Mode", selection: $recorder.captureMode) {
                        ForEach(AudioCaptureMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(recorder.isRecording)

                    HStack(spacing: 8) {
                        Text(recorder.captureMode.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(recorder.activeInputRouteName)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Divider()

                    Toggle(isOn: $locationService.isGeotaggingEnabled) {
                        HStack(spacing: 6) {
                            Image(systemName: "mappin.and.ellipse")
                                .foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(L("record.tag_location"))
                                    .font(.subheadline.weight(.medium))
                                Text(locationService.isGeotaggingEnabled ? locationService.statusLabel : "Location metadata disabled")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Divider()

                    // Floating PiP & Background Notification Controls (browse web / reply to messages while recording)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label(L("pip.title"), systemImage: "pip.enter")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if recorder.isRecording && pipController.isSupported {
                                Button {
                                    pipController.togglePiP()
                                } label: {
                                    Label(
                                        pipController.isPiPActive ? L("pip.close") : L("pip.float_now"),
                                        systemImage: pipController.isPiPActive ? "pip.exit" : "pip.enter"
                                    )
                                    .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        if pipController.isSupported {
                            Toggle(L("pip.auto"), isOn: $pipController.isAutoPiPEnabled)
                                .font(.caption)
                        }

                        Toggle(L("pip.notif"), isOn: $bgNotifications.isNotificationControlEnabled)
                            .font(.caption)
                            .onChange(of: bgNotifications.isNotificationControlEnabled) { _, enabled in
                                if enabled { bgNotifications.requestPermissionIfNeeded() }
                            }

                        // Inline AVSampleBufferDisplayLayer host (required by iOS AVPictureInPictureController)
                        PiPHostLayerView(controller: pipController)
                            .frame(height: recorder.isRecording ? 86 : 1)
                            .opacity(recorder.isRecording ? 1 : 0.01)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                // Primary capture + stealth dark-screen controls (all >= 44pt targets)
                VStack(spacing: 12) {
                    if recorder.isRecording {
                        HStack(spacing: 12) {
                            Button {
                                if recorder.isPaused {
                                    recorder.resumeRecording()
                                } else {
                                    recorder.pauseRecording()
                                }
                            } label: {
                                Label(recorder.isPaused ? L("record.resume") : L("record.pause"), systemImage: recorder.isPaused ? "play.fill" : "pause.fill")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)

                            Button {
                                _ = recorder.addLiveBookmark()
                            } label: {
                                Label(L("record.bookmark"), systemImage: "bookmark.fill")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                        }

                        Button(role: .destructive) {
                            if let saved = recorder.stopRecording() {
                                store.add(saved)
                            }
                            isStealthPresented = false
                        } label: {
                            Label(L("record.stop"), systemImage: "stop.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 50)
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button {
                            Task {
                                await startRecordingWithLocation()
                            }
                        } label: {
                            Label(L("record.start"), systemImage: "record.circle")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 50)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.84, green: 0.23, blue: 0.18))
                    }

                    Button {
                        Task {
                            if !recorder.isRecording {
                                await startRecordingWithLocation()
                            }
                            isStealthPresented = true
                            server.broadcastSnapshot()
                        }
                    } label: {
                        Label(recorder.isRecording ? L("record.stealth.enter") : L("record.stealth.start"), systemImage: "moon.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    Button {
                        showCallSheet = true
                    } label: {
                        Label(L("record.call"), systemImage: "phone.badge.waveform.fill")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Sessions Library List

    private func startRecordingWithLocation(
        title: String? = nil,
        sourceKind: RecordingSourceKind = .microphone,
        lockWithPasskey: Bool = false
    ) async {
        await recorder.startRecording(
            title: title,
            localeIdentifier: effectiveSpeechLocale,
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

    private func libraryListView(isSplitView: Bool) -> some View {
        let placeSessionIds: Set<String>? = filterPlaceId.flatMap { pid in
            store.places.first(where: { $0.id == pid }).map { Set($0.sessionIds) }
        }
        let visibleSessions = store.sessions.filter { session in
            if let pid = filterPersonId, !session.speakers.contains(where: { $0.personId == pid }) {
                return false
            }
            if let allowedPlaceIds = placeSessionIds, !allowedPlaceIds.contains(session.id) {
                return false
            }
            return true
        }

        return List(selection: isSplitView ? $store.selectedSessionId : nil) {
            if isSplitView {
                Section {
                    Button {
                        Task {
                            if recorder.isRecording {
                                if let saved = recorder.stopRecording() {
                                    store.add(saved)
                                }
                            } else {
                                await startRecordingWithLocation()
                            }
                        }
                    } label: {
                        Label(
                            recorder.isRecording ? "Stop Capture (\(TimecodeFormatter.format(recorder.elapsed)))" : "New Recording",
                            systemImage: recorder.isRecording ? "stop.circle.fill" : "record.circle"
                        )
                        .foregroundStyle(Color(red: 0.84, green: 0.23, blue: 0.18))
                        .font(.headline)
                    }
                }
            }

            if !store.places.isEmpty {
                Section("Filter by Place") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button {
                                filterPlaceId = nil
                            } label: {
                                Text("All Places")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(filterPlaceId == nil ? Color.accentColor : Color.secondary.opacity(0.16), in: Capsule())
                                    .foregroundStyle(filterPlaceId == nil ? .white : .primary)
                            }
                            .buttonStyle(.plain)

                            ForEach(store.places) { place in
                                let active = filterPlaceId == place.id
                                Button {
                                    filterPlaceId = active ? nil : place.id
                                } label: {
                                    Label("\(place.placeName) (\(place.sessionCount))", systemImage: "mappin")
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(active ? Color.accentColor : Color.secondary.opacity(0.16), in: Capsule())
                                        .foregroundStyle(active ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if !store.voicePeople.isEmpty {
                Section("Filter by Person") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button {
                                filterPersonId = nil
                            } label: {
                                Text("All (\(store.sessions.count))")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(filterPersonId == nil ? Color.accentColor : Color.secondary.opacity(0.16), in: Capsule())
                                    .foregroundStyle(filterPersonId == nil ? .white : .primary)
                            }
                            .buttonStyle(.plain)

                            ForEach(store.voicePeople) { person in
                                let active = filterPersonId == person.id
                                Button {
                                    filterPersonId = active ? nil : person.id
                                } label: {
                                    Text("\(person.name) · \(person.voiceEstimate.shortLabel) (\(person.sessionCount))")
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(active ? Color.accentColor : Color.secondary.opacity(0.16), in: Capsule())
                                        .foregroundStyle(active ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Section("Recordings") {
                ForEach(visibleSessions) { session in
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
                        store.delete(id: visibleSessions[idx].id)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func sessionRow(_ session: RecordingSession) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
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
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text("\(Int(session.speechRatio * 100))% speech")
                    .foregroundStyle(Color(red: 0.84, green: 0.23, blue: 0.18))
                if !session.speakers.isEmpty {
                    Text(session.participantSummary.conciseLabel)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if let loc = session.location {
                    Label(loc.placeName, systemImage: "mappin")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(session.deviceName)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .font(.caption)
        }
        .padding(.vertical, 3)
    }

    // MARK: - Wire LAN Bridge Callbacks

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
            if let saved = recorder.stopRecording() {
                store.add(saved)
            }
            isStealthPresented = false
            pipController.stopPiP()
            bgNotifications.clearActiveRecordingNotification()
            bgNotifications.clearNowPlaying()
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

        server.sessionsProvider = {
            store.sessions
        }

        server.peopleProvider = {
            store.voicePeople
        }

        server.placesProvider = {
            store.places
        }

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
            }
            isStealthPresented = false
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
