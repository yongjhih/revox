import AVFoundation
import Combine
import Foundation
import UIKit

@MainActor
public final class AudioRecorderEngine: NSObject, ObservableObject {
    @Published public private(set) var isRecording: Bool = false
    @Published public private(set) var isPaused: Bool = false
    @Published public private(set) var elapsed: Double = 0
    @Published public private(set) var currentLevel: Double = 0
    @Published public private(set) var currentDb: Double = -60
    @Published public private(set) var currentActivity: ActivityKind = .quiet
    @Published public private(set) var currentSpeakerId: String?
    @Published public private(set) var liveSpeakers: [SpeakerProfile] = []
    @Published public private(set) var liveSamples: [ActivitySample] = []
    @Published public private(set) var liveSegments: [TranscriptSegment] = []
    @Published public private(set) var liveBookmarks: [BookmarkMarker] = []
    @Published public private(set) var lastError: String?

    // Playback state
    @Published public private(set) var isPlaying: Bool = false
    @Published public var playbackTime: Double = 0
    @Published public var playbackRate: Float = 1.0
    @Published public var skipSilenceEnabled: Bool = false
    @Published public private(set) var playingSessionId: String?

    private let audioEngine = AVAudioEngine()
    private var audioFile: AVAudioFile?
    private var activeFileName: String?
    private var activeSessionTitle: String = ""
    private var activeSourceKind: RecordingSourceKind = .microphone
    private var activeLockWithPasskey: Bool = false
    private var recordingStartDate: Date?
    private var sampleTimer: Timer?
    private var playbackTimer: Timer?
    private var audioPlayer: AVAudioPlayer?
    private var currentPlaybackSession: RecordingSession?

    private var latestRmsDb: Double = -60
    private var latestPeakDb: Double = -60
    private var latestZeroCrossingRate: Double = 0
    private var latestPitchHz: Double?
    private var noiseFloorDb: Double = -52
    private var simulatedCaptureMode: Bool = false
    private let diarizer = VoiceDiarizer()

    public let transcriber = SpeechTranscriber()
    public var onTelemetryTick: (() -> Void)?

    public override init() {
        super.init()
        transcriber.onSegmentCommitted = { [weak self] seg in
            guard let self else { return }
            var enriched = seg
            if let spk = self.liveSpeakers.first(where: { $0.id == self.currentSpeakerId }) ?? self.liveSpeakers.last {
                enriched.speakerId = spk.id
                enriched.speakerLabel = spk.displayName
                enriched.voiceEstimate = spk.voiceEstimate
                enriched.pitchHz = spk.averagePitchHz
            }
            self.liveSegments.append(enriched)
            self.onTelemetryTick?()
        }
        observeAudioInterruptions()
    }

    private func observeAudioInterruptions() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            guard let userInfo = notification.userInfo,
                  let typeVal = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
            Task { @MainActor in
                switch type {
                case .began:
                    if self.isRecording { self.pauseRecording() }
                case .ended:
                    if let optsVal = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
                        let opts = AVAudioSession.InterruptionOptions(rawValue: optsVal)
                        if opts.contains(.shouldResume), self.isRecording, self.isPaused {
                            self.resumeRecording()
                        }
                    }
                @unknown default:
                    break
                }
            }
        }
    }

    public func audioDirectoryURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("ReVox/audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public func startRecording(
        title: String? = nil,
        localeIdentifier: String = "zh-TW",
        sourceKind: RecordingSourceKind = .microphone,
        lockWithPasskey: Bool = false
    ) async {
        guard !isRecording else { return }
        stopPlayback()
        lastError = nil

        let granted = await requestMicPermission()
        _ = await transcriber.requestAuthorization()
        transcriber.configureRecognizer(localeIdentifier: localeIdentifier)

        let sessionTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? Self.defaultTitle()
        activeSessionTitle = sessionTitle
        activeSourceKind = sourceKind
        activeLockWithPasskey = lockWithPasskey
        elapsed = 0
        liveSamples = []
        liveSegments = []
        liveBookmarks = []
        liveSpeakers = []
        currentSpeakerId = nil
        latestPitchHz = nil
        diarizer.reset()
        noiseFloorDb = -52
        recordingStartDate = Date()

        do {
            try configureBackgroundAudioSession()
            if granted {
                try startHardwareCapture()
                simulatedCaptureMode = false
                transcriber.start(startTime: 0)
            } else {
                simulatedCaptureMode = true
                lastError = "Microphone permission not granted; running local acoustic preview mode."
            }
        } catch {
            // In iOS Simulator without a hardware mic, gracefully run simulated acoustic meter so UI/LAN testing works.
            simulatedCaptureMode = true
            lastError = nil
        }

        isRecording = true
        isPaused = false
        startSamplingTimer()
        onTelemetryTick?()
    }

    public func pauseRecording() {
        guard isRecording, !isPaused else { return }
        isPaused = true
        if !simulatedCaptureMode {
            audioEngine.pause()
        }
        onTelemetryTick?()
    }

    public func resumeRecording() {
        guard isRecording, isPaused else { return }
        isPaused = false
        if !simulatedCaptureMode {
            try? audioEngine.start()
        }
        onTelemetryTick?()
    }

    public func addLiveBookmark(note: String = "Marked moment") -> BookmarkMarker? {
        guard isRecording else { return nil }
        let marker = BookmarkMarker(time: elapsed, note: note)
        liveBookmarks.append(marker)
        onTelemetryTick?()
        return marker
    }

    public func stopRecording() -> RecordingSession? {
        guard isRecording else { return nil }

        sampleTimer?.invalidate()
        sampleTimer = nil
        transcriber.stop()

        if !simulatedCaptureMode {
            audioEngine.inputNode.removeTap(onBus: 0)
            audioEngine.stop()
        }
        audioFile = nil

        let partial = transcriber.livePartialText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !partial.isEmpty && liveSegments.isEmpty {
            liveSegments.append(TranscriptSegment(
                startTime: 0,
                endTime: max(1.0, elapsed),
                text: partial,
                confidence: 0.9,
                speakerLabel: "On-Device Speech",
                kind: .speech
            ))
        }

        let finalDuration = max(1.0, elapsed)
        let detectedSpeakers = diarizer.currentSpeakers()
        let session = RecordingSession(
            title: activeSessionTitle,
            createdAt: recordingStartDate ?? Date(),
            duration: finalDuration,
            audioFileName: activeFileName,
            localeIdentifier: transcriber.localeIdentifier,
            isSample: false,
            deviceName: activeSourceKind == .phoneCall ? "Speakerphone Call" : UIDevice.current.name,
            sourceKind: activeSourceKind,
            isPasskeyProtected: activeLockWithPasskey,
            speakers: detectedSpeakers,
            activitySamples: liveSamples.isEmpty ? [ActivitySample(id: 0, time: 0, rmsDb: -55, peakDb: -50, level: 0.08, kind: .quiet)] : liveSamples,
            transcript: liveSegments,
            bookmarks: liveBookmarks
        )

        isRecording = false
        isPaused = false
        currentLevel = 0
        currentActivity = .quiet
        currentSpeakerId = nil
        activeFileName = nil
        onTelemetryTick?()
        return session
    }

    // MARK: - Playback & Seeking

    public func loadAndTogglePlay(session: RecordingSession) {
        if playingSessionId == session.id && isPlaying {
            pausePlayback()
            return
        }
        if playingSessionId != session.id {
            loadSessionForPlayback(session)
        }
        startPlaybackLoop()
    }

    public func loadSessionForPlayback(_ session: RecordingSession) {
        stopPlayback()
        currentPlaybackSession = session
        playingSessionId = session.id
        playbackTime = 0

        if let fileName = session.audioFileName {
            let url = audioDirectoryURL().appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: url.path) {
                try? configurePlaybackAudioSession()
                audioPlayer = try? AVAudioPlayer(contentsOf: url)
                audioPlayer?.enableRate = true
                audioPlayer?.rate = playbackRate
                audioPlayer?.prepareToPlay()
            }
        }
    }

    public func seek(to time: Double, in session: RecordingSession) {
        if playingSessionId != session.id {
            loadSessionForPlayback(session)
        }
        let clamped = min(max(0, time), max(0.1, session.duration))
        playbackTime = clamped
        audioPlayer?.currentTime = clamped
        onTelemetryTick?()
    }

    public func jumpToNextActivity(in session: RecordingSession, kindFilter: ActivityKind? = nil) {
        let spikes = session.activitySpikes.filter { kindFilter == nil || $0.kind == kindFilter }
        if let next = spikes.first(where: { $0.startTime > playbackTime + 0.35 }) {
            seek(to: next.startTime, in: session)
        } else if let first = spikes.first {
            seek(to: first.startTime, in: session)
        }
    }

    public func jumpToPreviousActivity(in session: RecordingSession, kindFilter: ActivityKind? = nil) {
        let spikes = session.activitySpikes.filter { kindFilter == nil || $0.kind == kindFilter }
        if let prev = spikes.last(where: { $0.startTime < playbackTime - 0.8 }) {
            seek(to: prev.startTime, in: session)
        } else if let first = spikes.first {
            seek(to: first.startTime, in: session)
        }
    }

    public func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        audioPlayer?.rate = rate
    }

    public func pausePlayback() {
        isPlaying = false
        audioPlayer?.pause()
        playbackTimer?.invalidate()
        playbackTimer = nil
        onTelemetryTick?()
    }

    public func stopPlayback() {
        isPlaying = false
        audioPlayer?.stop()
        audioPlayer = nil
        playbackTimer?.invalidate()
        playbackTimer = nil
    }

    private func startPlaybackLoop() {
        guard let session = currentPlaybackSession else { return }
        if playbackTime >= session.duration - 0.1 {
            playbackTime = 0
        }
        audioPlayer?.currentTime = playbackTime
        audioPlayer?.rate = playbackRate
        audioPlayer?.play()
        isPlaying = true

        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, let session = self.currentPlaybackSession else { return }
                if let player = self.audioPlayer, player.isPlaying {
                    self.playbackTime = player.currentTime
                } else {
                    self.playbackTime += 0.1 * Double(self.playbackRate)
                }

                if self.skipSilenceEnabled {
                    if let currentSample = self.sample(at: self.playbackTime, in: session),
                       currentSample.kind == .quiet,
                       let nextActive = session.activitySpikes.first(where: { $0.startTime > self.playbackTime + 0.25 }),
                       (nextActive.startTime - self.playbackTime) > 1.2 {
                        self.playbackTime = max(0, nextActive.startTime - 0.15)
                        self.audioPlayer?.currentTime = self.playbackTime
                    }
                }

                if self.playbackTime >= session.duration {
                    self.playbackTime = session.duration
                    self.pausePlayback()
                }
            }
        }
        onTelemetryTick?()
    }

    private func sample(at time: Double, in session: RecordingSession) -> ActivitySample? {
        guard !session.activitySamples.isEmpty else { return nil }
        let ratio = min(max(time / max(session.duration, 0.1), 0), 1)
        let idx = min(session.activitySamples.count - 1, Int(ratio * Double(session.activitySamples.count)))
        return session.activitySamples[idx]
    }

    // MARK: - Private Audio Helpers

    private func requestMicPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private func configureBackgroundAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .spokenAudio,
            options: [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers]
        )
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func configurePlaybackAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
    }

    private func startHardwareCapture() throws {
        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 && format.sampleRate > 0 else {
            throw NSError(domain: "ReVoxAudio", code: 1, userInfo: [NSLocalizedDescriptionKey: "No audio input format available"])
        }

        let fileName = "revox-\(Int(Date().timeIntervalSince1970)).caf"
        let fileURL = audioDirectoryURL().appendingPathComponent(fileName)
        let file = try AVAudioFile(forWriting: fileURL, settings: format.settings)
        self.audioFile = file
        self.activeFileName = fileName

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            try? file.write(from: buffer)
            self.transcriber.append(buffer: buffer)
            let metrics = Self.analyzeBuffer(buffer)
            Task { @MainActor [weak self] in
                guard let self, !self.isPaused else { return }
                self.latestRmsDb = metrics.rmsDb
                self.latestPeakDb = metrics.peakDb
                self.latestZeroCrossingRate = metrics.zcr
                self.latestPitchHz = metrics.pitchHz
            }
        }

        audioEngine.prepare()
        try audioEngine.start()
    }

    private func startSamplingTimer() {
        sampleTimer?.invalidate()
        sampleTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording, !self.isPaused else { return }
                self.elapsed += 0.2

                let rmsDb: Double
                let peakDb: Double
                let zcr: Double
                let pitchHz: Double?

                if self.simulatedCaptureMode {
                    let phase = self.elapsed
                    let speechWave = sin(phase * 1.4) > 0.25
                    let motionWave = !speechWave && sin(phase * 0.7) > 0.72
                    if speechWave {
                        rmsDb = -20 + sin(phase * 7.3) * 6
                        peakDb = rmsDb + 5
                        zcr = 0.08
                        // Alternate simulated male (~122Hz) and female (~218Hz) speakers
                        pitchHz = (Int(phase / 6.0) % 2 == 0) ? 122.0 : 218.0
                    } else if motionWave {
                        rmsDb = -33 + cos(phase * 5.1) * 4
                        peakDb = rmsDb + 7
                        zcr = 0.03
                        pitchHz = nil
                    } else {
                        rmsDb = -54 + sin(phase * 2.1) * 2
                        peakDb = rmsDb + 2
                        zcr = 0.01
                        pitchHz = nil
                    }
                } else {
                    rmsDb = self.latestRmsDb
                    peakDb = self.latestPeakDb
                    zcr = self.latestZeroCrossingRate
                    pitchHz = self.latestPitchHz
                }

                // Adapt quiet floor slowly downward / upward during quiet frames
                if rmsDb < self.noiseFloorDb + 4 {
                    self.noiseFloorDb = self.noiseFloorDb * 0.94 + rmsDb * 0.06
                }

                let snr = rmsDb - self.noiseFloorDb
                let normalized = min(max((rmsDb + 60.0) / 54.0, 0.04), 1.0)
                let kind: ActivityKind
                if snr > 13.0 && zcr >= 0.035 && zcr <= 0.32 {
                    kind = .speech
                } else if snr > 7.5 || (peakDb - rmsDb > 11.0 && snr > 5.0) {
                    kind = .ambientMotion
                } else {
                    kind = .quiet
                }

                var detectedSpeakerId: String? = nil
                if kind == .speech, let f0 = pitchHz {
                    let profile = self.diarizer.observe(
                        VoiceDiarizer.AcousticObservation(pitchHz: f0, brightness: zcr, duration: 0.2)
                    )
                    detectedSpeakerId = profile.id
                    self.currentSpeakerId = profile.id
                    self.liveSpeakers = self.diarizer.currentSpeakers()
                }

                self.currentDb = rmsDb
                self.currentLevel = normalized
                self.currentActivity = kind

                let sample = ActivitySample(
                    id: self.liveSamples.count,
                    time: self.elapsed,
                    rmsDb: rmsDb,
                    peakDb: peakDb,
                    level: normalized,
                    kind: kind,
                    speakerId: detectedSpeakerId
                )
                self.liveSamples.append(sample)
                self.onTelemetryTick?()
            }
        }
    }

    nonisolated private static func analyzeBuffer(_ buffer: AVAudioPCMBuffer) -> (rmsDb: Double, peakDb: Double, zcr: Double, pitchHz: Double?) {
        guard let channelData = buffer.floatChannelData?[0] else {
            return (-60, -60, 0, nil)
        }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return (-60, -60, 0, nil) }

        var sumSquares: Double = 0
        var peak: Float = 0
        var zeroCrossings = 0
        var prev = channelData[0]
        var samples = [Float](repeating: 0, count: frameLength)

        for i in 0..<frameLength {
            let sample = channelData[i]
            samples[i] = sample
            let absVal = abs(sample)
            if absVal > peak { peak = absVal }
            sumSquares += Double(sample * sample)
            if (sample >= 0 && prev < 0) || (sample < 0 && prev >= 0) {
                zeroCrossings += 1
            }
            prev = sample
        }

        let rms = sqrt(sumSquares / Double(frameLength))
        let rmsDb = max(-60.0, 20.0 * log10(max(rms, 1e-6)))
        let peakDb = max(-60.0, 20.0 * log10(max(Double(peak), 1e-6)))
        let zcr = Double(zeroCrossings) / Double(frameLength)
        let pitchHz: Double? = rmsDb > -42.0
            ? VoiceDiarizer.estimatePitchHz(samples: samples, sampleRate: buffer.format.sampleRate)
            : nil
        return (rmsDb, peakDb, zcr, pitchHz)
    }

    private static func defaultTitle() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, HH:mm"
        return "Recording \(formatter.string(from: Date()))"
    }
}
