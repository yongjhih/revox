import AVFoundation
import Combine
import CoreMedia
import Foundation
import os
import ReplayKit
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
    /// Directly published on AudioRecorderEngine so every single interim word from SpeechAnalyzer
    /// triggers an instant SwiftUI render (eliminating the 200ms timer lag from nested ObservableObject!).
    @Published public private(set) var livePartialTranscript: String = ""
    @Published public private(set) var liveContextRefinementNote: String? = nil
    @Published public private(set) var liveBookmarks: [BookmarkMarker] = []
    @Published public var sleepMonitorEnabled: Bool = false
    @Published public private(set) var liveSnoreCount: Int = 0
    @Published public private(set) var liveBreathingPauseCount: Int = 0
    @Published public private(set) var lastError: String?

    // Spatial Audio, Voice Focus & System Microphone Mode (AirPods / iPhone)
    // Default to `.standard` so room & external speaker audio (e.g. keynotes) aren't cancelled by VoiceChat AEC.
    @Published public var captureMode: AudioCaptureMode = .standard
    @Published public var compressionPreset: RecordingCompressionPreset = {
        let raw = UserDefaults.standard.string(forKey: "revox.compressionPreset") ?? ""
        return RecordingCompressionPreset(rawValue: raw) ?? .voiceEfficient
    }() {
        didSet {
            UserDefaults.standard.set(compressionPreset.rawValue, forKey: "revox.compressionPreset")
        }
    }
    @Published public private(set) var activeChannelCount: Int = 1
    @Published public private(set) var activeInputRouteName: String = "Built-in Mic"
    @Published public private(set) var systemMicrophoneModeLabel: String = "Standard"
    @Published public private(set) var isSpatialRouteAvailable: Bool = false

    // Playback + Real-time DSP state (Voice Focus / Denoise / Spatial 3D HRTF)
    @Published public private(set) var isPlaying: Bool = false
    @Published public var playbackTime: Double = 0
    @Published public var playbackRate: Float = 1.0
    @Published public var playbackSkipMode: PlaybackSkipMode = .off {
        didSet {
            let enabled = playbackSkipMode != .off
            if skipSilenceEnabled != enabled {
                skipSilenceEnabled = enabled
            }
        }
    }
    @Published public var skipSilenceEnabled: Bool = false {
        didSet {
            if skipSilenceEnabled && playbackSkipMode == .off {
                playbackSkipMode = .skipSilence
            } else if !skipSilenceEnabled && playbackSkipMode != .off {
                playbackSkipMode = .off
            }
        }
    }
    @Published public var playbackEnhancement: PlaybackEnhancementMode = .original
    @Published public private(set) var playingSessionId: String?
    private var lastExternalSkipAt: Date = .distantPast

    private let audioEngine = AVAudioEngine()
    private var audioFile: AVAudioFile?
    private var activeFileName: String?
    private var activeSessionTitle: String = ""
    private var activeSourceKind: RecordingSourceKind = .microphone
    private var activeLockWithPasskey: Bool = false
    private var activeLocation: RecordingLocation?
    private var recordingStartDate: Date?
    private var sampleTimer: Timer?
    private var playbackTimer: Timer?
    private var currentPlaybackSession: RecordingSession?

    // Real-time Playback DSP Graph (AVAudioEngine + EQ + TimePitch + Spatial AVAudioEnvironmentNode)
    private var playbackEngine: AVAudioEngine?
    private var playbackNode: AVAudioPlayerNode?
    private var playbackEQ: AVAudioUnitEQ?
    private var playbackTimePitch: AVAudioUnitTimePitch?
    private var playbackEnvironment: AVAudioEnvironmentNode?
    private var playbackAudioFile: AVAudioFile?
    private var playbackStartOffset: Double = 0
    private var audioPlayerFallback: AVAudioPlayer?

    /// Tracks exact hardware PCM frames written so `elapsed` and `session.duration` never drift from real audio time.
    private let writtenFramesLock = OSAllocatedUnfairLock<(frames: Int64, sampleRate: Double)>(
        initialState: (0, 48000)
    )
    /// Accumulates EVERY CoreAudio tap PCM sample between 200ms analysis windows (zero dropped audio).
    private let pcmAccumulatorLock = OSAllocatedUnfairLock<(samples: [Float], sampleRate: Double)>(
        initialState: ([], 48000)
    )
    private let activityClassifier = AcousticActivityClassifier()
    private let sleepAnalyzer = SleepBreathingAnalyzer()
    private final class AudioFileBox: @unchecked Sendable {
        var file: AVAudioFile?
    }

    private var simulatedCaptureMode: Bool = false
    private var appAudioCaptureMode: Bool = false
    private let appAudioFileLock = OSAllocatedUnfairLock<AudioFileBox>(initialState: AudioFileBox())
    private let diarizer = VoiceDiarizer()
    private var knownPeopleSnapshot: [VoicePerson] = []
    private var activeCandidateLocales: [String] = ["en-US", "zh-TW"]
    private var backfilledLiveSegmentIds: Set<String> = []
    private var isBackfillingLiveContext: Bool = false

    /// 30-second rolling 16 kHz mono ring buffer enabling lock-free real-time retroactive
    /// contextual re-transcription of earlier segments while recording continues uninterrupted.
    private struct RollingContextBuffer {
        var samples: [Float] = []
        var endTimeSeconds: Double = 0
        let sampleRate: Double = 16_000
        let maxSeconds: Double = 30.0
    }
    private let rollingContextLock = OSAllocatedUnfairLock<RollingContextBuffer>(
        initialState: RollingContextBuffer()
    )
    private var micModeTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []

    public let transcriber = SpeechTranscriber()
    public var onTelemetryTick: (() -> Void)?

    public override init() {
        super.init()
        transcriber.$livePartialText
            .removeDuplicates()
            .sink { [weak self] text in
                guard let self else { return }
                self.livePartialTranscript = text
                if self.isRecording {
                    self.onTelemetryTick?()
                }
            }
            .store(in: &cancellables)
        transcriber.currentElapsedProvider = { [weak self] in
            self?.elapsed ?? 0
        }
        transcriber.onLanguageHotSwapped = { [weak self] newLocale in
            guard let self else { return }
            // Keep earlier segments and retroactively re-transcribe weak/mismatched ones from our 30s rolling buffer!
            self.scheduleLiveContextualBackfill(forcedContextLocale: newLocale)
            self.onTelemetryTick?()
        }
        transcriber.onSegmentCommitted = { [weak self] seg in
            guard let self else { return }
            var enriched = seg
            enriched.localeIdentifier = seg.localeIdentifier ?? self.transcriber.localeIdentifier
            if let spk = self.liveSpeakers.first(where: { $0.id == self.currentSpeakerId }) ?? self.liveSpeakers.last {
                enriched.speakerId = spk.id
                enriched.personId = spk.personId
                enriched.speakerLabel = spk.displayName
                enriched.voiceEstimate = spk.voiceEstimate
                enriched.pitchHz = spk.averagePitchHz
            }
            self.liveSegments.append(enriched)
            self.scheduleLiveContextualBackfill(forcedContextLocale: nil)
            self.onTelemetryTick?()
        }
        refreshAudioRouteInfo()
        observeAudioNotifications()
    }

    // MARK: - System Microphone Mode (AirPods / iOS Voice Isolation / Wide Spectrum)

    /// Opens iOS's native Control Center Microphone Mode picker (Standard / Voice Isolation / Wide Spectrum)
    /// directly inside ReVox — the same Apple SDK control AirPods and FaceTime expose.
    public func openSystemMicrophoneModePicker() {
        AVCaptureDevice.showSystemUserInterface(.microphoneModes)
        refreshAudioRouteInfo()
        // Poll briefly while user interacts with the system microphone mode popover so the badge updates live
        micModeTimer?.invalidate()
        var ticks = 0
        micModeTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] timer in
            Task { @MainActor [weak self] in
                ticks += 1
                self?.refreshAudioRouteInfo()
                if ticks >= 12 {
                    timer.invalidate()
                }
            }
        }
    }

    public func refreshAudioRouteInfo() {
        let session = AVAudioSession.sharedInstance()
        let currentRoute = session.currentRoute
        if let input = currentRoute.inputs.first {
            activeInputRouteName = input.portName
            let supportsStereo = input.dataSources?.contains(where: {
                $0.supportedPolarPatterns?.contains(.stereo) == true
            }) ?? false
            isSpatialRouteAvailable = supportsStereo || session.maximumInputNumberOfChannels >= 2
        } else {
            activeInputRouteName = "Built-in Mic"
            isSpatialRouteAvailable = session.maximumInputNumberOfChannels >= 2
        }

        switch AVCaptureDevice.activeMicrophoneMode {
        case .standard:
            systemMicrophoneModeLabel = "Standard"
        case .wideSpectrum:
            systemMicrophoneModeLabel = "Wide Spectrum"
        case .voiceIsolation:
            systemMicrophoneModeLabel = "Voice Isolation"
        @unknown default:
            systemMicrophoneModeLabel = "Auto"
        }
    }

    private func observeAudioNotifications() {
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

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAudioRouteInfo()
            }
        }

        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAudioRouteInfo()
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

    /// On-demand post-recording Snoring & Breathing-Pause scanner for any saved recording.
    /// Decodes the real PCM audio file on disk when present, or falls back to analyzing the activity timeline.
    public func scanSnoringAndBreathingPauses(for session: RecordingSession) async -> SleepBreathingSummary {
        if let fileName = session.audioFileName {
            let fileURL = audioDirectoryURL().appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let result = await Task.detached(priority: .userInitiated) { () -> SleepBreathingSummary? in
                    guard let audioFile = try? AVAudioFile(forReading: fileURL) else { return nil }
                    let format = audioFile.processingFormat
                    let maxFrames = AVAudioFramePosition(format.sampleRate * 3600 * 4) // up to 4 hours
                    let totalFrames = min(audioFile.length, maxFrames)
                    guard totalFrames > 0 else { return nil }

                    let analyzer = SleepBreathingAnalyzer()
                    let chunkFrames = AVAudioFrameCount(max(1024, Int(format.sampleRate * 0.2)))
                    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkFrames) else { return nil }

                    var processed: AVAudioFramePosition = 0
                    while processed < totalFrames {
                        let toRead = AVAudioFrameCount(min(AVAudioFramePosition(chunkFrames), totalFrames - processed))
                        buffer.frameLength = 0
                        do {
                            try audioFile.read(into: buffer, frameCount: toRead)
                        } catch {
                            break
                        }
                        let n = Int(buffer.frameLength)
                        guard n > 0, let ch0 = buffer.floatChannelData?[0] else { break }
                        var mono = [Float](repeating: 0, count: n)
                        for i in 0..<n { mono[i] = ch0[i] }
                        analyzer.observe(
                            samples: mono,
                            sampleRate: format.sampleRate,
                            timestamp: Double(processed) / format.sampleRate
                        )
                        processed += AVAudioFramePosition(n)
                    }
                    return analyzer.buildSummary(totalDuration: Double(totalFrames) / format.sampleRate)
                }.value
                if let result {
                    return result
                }
            }
        }
        return SleepBreathingAnalyzer.analyzeActivityTimeline(
            samples: session.activitySamples,
            duration: session.duration
        )
    }

    public func startRecording(
        title: String? = nil,
        localeIdentifier: String = "zh-TW",
        autoDetectLanguage: Bool = false,
        candidateLocales: [String] = [],
        knownPeople: [VoicePerson] = [],
        sourceKind: RecordingSourceKind = .microphone,
        lockWithPasskey: Bool = false,
        location: RecordingLocation? = nil
    ) async {
        guard !isRecording else { return }
        stopPlayback()
        lastError = nil
        knownPeopleSnapshot = knownPeople
        activeCandidateLocales = candidateLocales.isEmpty ? [localeIdentifier, "en-US"] : candidateLocales
        backfilledLiveSegmentIds.removeAll()
        isBackfillingLiveContext = false
        liveContextRefinementNote = nil
        rollingContextLock.withLock { buf in
            buf.samples.removeAll(keepingCapacity: true)
            buf.endTimeSeconds = 0
        }

        let isSimulatorDemo: Bool
        #if targetEnvironment(simulator) && DEBUG
        isSimulatorDemo = ProcessInfo.processInfo.arguments.contains("-revoxDemoScreen")
        #else
        isSimulatorDemo = false
        #endif

        let granted: Bool
        if isSimulatorDemo {
            granted = false
        } else {
            granted = await requestMicPermission()
            _ = await transcriber.requestAuthorization()
            transcriber.configureRecognizer(
                localeIdentifier: localeIdentifier,
                autoDetect: autoDetectLanguage,
                candidateLocales: candidateLocales
            )
        }

        let sessionTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? Self.defaultTitle()
        activeSessionTitle = sessionTitle
        activeSourceKind = sourceKind
        activeLockWithPasskey = lockWithPasskey
        activeLocation = location
        elapsed = 0
        liveSamples = []
        liveSegments = []
        liveBookmarks = []
        liveSpeakers = []
        currentSpeakerId = nil
        liveSnoreCount = 0
        liveBreathingPauseCount = 0
        diarizer.reset()
        activityClassifier.reset()
        sleepAnalyzer.reset()
        writtenFramesLock.withLock { $0 = (0, 48000) }
        pcmAccumulatorLock.withLock { $0.samples.removeAll(keepingCapacity: true) }
        recordingStartDate = Date()

        do {
            try configureBackgroundAudioSession(for: captureMode)
            if granted {
                try startHardwareCapture(mode: captureMode)
                simulatedCaptureMode = false
                transcriber.start(startTime: 0)
            } else {
                simulatedCaptureMode = true
                lastError = "Microphone permission not granted; running local acoustic preview mode."
            }
        } catch {
            // In iOS Simulator without a hardware mic, gracefully run simulated acoustic meter so UI/LAN testing works.
            simulatedCaptureMode = true
            activeChannelCount = captureMode == .spatialAudio ? 2 : 1
            lastError = nil
        }

        refreshAudioRouteInfo()
        isRecording = true
        isPaused = false
        startSamplingTimer()
        onTelemetryTick?()
    }

    /// Captures pure digital in-app audio output (e.g. embedded YouTube playback) directly via Apple's
    /// official `ReplayKit` (`RPSampleBufferType.audioApp`) with the physical microphone disabled.
    /// Falls back to standard mic capture only if ReplayKit is unavailable or declined.
    public func startAppAudioCapture(
        title: String? = nil,
        localeIdentifier: String = "zh-TW",
        autoDetectLanguage: Bool = false,
        candidateLocales: [String] = []
    ) async {
        guard !isRecording else { return }
        stopPlayback()
        lastError = nil

        _ = await transcriber.requestAuthorization()
        transcriber.configureRecognizer(
            localeIdentifier: localeIdentifier,
            autoDetect: autoDetectLanguage,
            candidateLocales: candidateLocales
        )

        let sessionTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? Self.defaultTitle()
        activeSessionTitle = sessionTitle
        activeSourceKind = .youtube
        activeLockWithPasskey = false
        activeLocation = nil
        elapsed = 0
        liveSamples = []
        liveSegments = []
        liveBookmarks = []
        liveSpeakers = []
        currentSpeakerId = nil
        liveSnoreCount = 0
        liveBreathingPauseCount = 0
        diarizer.reset()
        activityClassifier.reset()
        sleepAnalyzer.reset()
        writtenFramesLock.withLock { $0 = (0, 48000) }
        pcmAccumulatorLock.withLock { $0.samples.removeAll(keepingCapacity: true) }
        recordingStartDate = Date()

        // Use pure `.playback` with `.mixWithOthers` so WKWebView YouTube plays at full fidelity
        // through speaker OR AirPods while ReplayKit taps digital `.audioApp` directly!
        do {
            let avSession = AVAudioSession.sharedInstance()
            try avSession.setCategory(.playback, mode: .default, options: [.mixWithOthers, .allowBluetoothA2DP, .allowAirPlay])
            try avSession.setActive(true)
        } catch {}

        let rp = RPScreenRecorder.shared()
        guard rp.isAvailable else {
            self.lastError = "Direct YouTube App Audio capture (ReplayKit) is not available on this device."
            return
        }

        rp.isMicrophoneEnabled = false
        // Store YouTube App Audio capture only in a temporary scratch buffer for SpeechAnalyzer refinement;
        // never permanently hoard downloaded YouTube audio on disk (Details streams live from YouTubePlayerView).
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("revox-yt-scratch-\(UUID().uuidString).caf")
        self.activeFileName = tempURL.path
        self.appAudioFileLock.withLock { $0.file = nil }

        let startedError: Error? = await withCheckedContinuation { continuation in
            var resumed = false
            rp.startCapture { [weak self] sampleBuffer, bufferType, _ in
                guard let self, bufferType == .audioApp else { return }
                self.handleReplayKitAppAudio(sampleBuffer: sampleBuffer, destinationURL: tempURL)
            } completionHandler: { error in
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: error)
            }
        }

        if let startedError {
            // Never silently turn on the physical microphone for YouTube playback if ReplayKit was declined.
            self.activeFileName = nil
            self.lastError = "App Audio scan paused (\(startedError.localizedDescription))."
            return
        }

        appAudioCaptureMode = true
        simulatedCaptureMode = false
        activeChannelCount = 1
        activeInputRouteName = "YouTube App Audio (Direct)"
        transcriber.start(startTime: 0)
        isRecording = true
        isPaused = false
        startSamplingTimer()
        onTelemetryTick?()
    }

    /// Converts ReplayKit `.audioApp` CMSampleBuffer (often Big-Endian Int16 stereo interleaved!)
    /// into clean Little-Endian Float32 mono AVAudioPCMBuffer for SpeechAnalyzer, CAF writing, and VAD.
    nonisolated private func handleReplayKitAppAudio(sampleBuffer: CMSampleBuffer, destinationURL: URL) {
        guard let pcm = Self.convertCMSampleBufferToMonoFloatPCM(sampleBuffer) else { return }
        let frames = Int(pcm.frameLength)
        guard frames > 0 else { return }

        // Lazily open CAF output file matching the exact sample rate delivered by ReplayKit
        appAudioFileLock.withLock { box in
            if box.file == nil {
                box.file = try? AVAudioFile(forWriting: destinationURL, settings: pcm.format.settings)
            }
            try? box.file?.write(from: pcm)
        }

        let sr = pcm.format.sampleRate
        writtenFramesLock.withLock { st in
            st.frames += Int64(frames)
            if sr > 0 { st.sampleRate = sr }
        }

        // Deliver pure digital YouTube audio straight to SpeechAnalyzer (zero mic!)
        transcriber.append(buffer: pcm)

        if let ch0 = pcm.floatChannelData?[0] {
            var mono = [Float](repeating: 0, count: frames)
            for i in 0..<frames { mono[i] = ch0[i] }
            let monoSlice = mono
            pcmAccumulatorLock.withLock { st in
                st.sampleRate = sr
                st.samples.append(contentsOf: monoSlice)
                let maxCap = Int(sr * 0.6)
                if st.samples.count > maxCap {
                    st.samples.removeFirst(st.samples.count - maxCap)
                }
            }
        }
    }

    /// Byte-order-safe converter from ReplayKit `CMSampleBuffer` (Big/Little Endian Int16, Int32, or Float32;
    /// interleaved or non-interleaved; 1ch or 2ch) into standard Little-Endian Float32 mono `AVAudioPCMBuffer`.
    nonisolated private static func convertCMSampleBufferToMonoFloatPCM(_ sampleBuffer: CMSampleBuffer) -> AVAudioPCMBuffer? {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return nil
        }
        let asbd = asbdPtr.pointee
        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frameCount > 0, asbd.mSampleRate > 0, asbd.mChannelsPerFrame > 0 else { return nil }

        let channels = Int(asbd.mChannelsPerFrame)
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isSignedInt = (asbd.mFormatFlags & kAudioFormatFlagIsSignedInteger) != 0
        let isBigEndian = (asbd.mFormatFlags & kAudioFormatFlagIsBigEndian) != 0
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0

        let bufferListSize = MemoryLayout<AudioBufferList>.size + max(0, (isNonInterleaved ? channels - 1 : 0)) * MemoryLayout<AudioBuffer>.size
        let rawABL = UnsafeMutableRawPointer.allocate(byteCount: bufferListSize, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawABL.deallocate() }
        let ablPtr = rawABL.bindMemory(to: AudioBufferList.self, capacity: 1)

        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: ablPtr,
            bufferListSize: bufferListSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return nil }

        guard let monoFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: asbd.mSampleRate, channels: 1, interleaved: false),
              let outBuffer = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: AVAudioFrameCount(frameCount)),
              let dst = outBuffer.floatChannelData?[0] else {
            return nil
        }
        outBuffer.frameLength = AVAudioFrameCount(frameCount)

        let buffers = UnsafeMutableAudioBufferListPointer(ablPtr)
        guard !buffers.isEmpty else { return nil }
        let invCh = 1.0 / Float(channels)

        if isFloat && asbd.mBitsPerChannel == 32 {
            if isNonInterleaved {
                for i in 0..<frameCount { dst[i] = 0 }
                for ch in 0..<min(channels, buffers.count) {
                    guard let data = buffers[ch].mData else { continue }
                    let words = data.bindMemory(to: UInt32.self, capacity: frameCount)
                    for i in 0..<frameCount {
                        let bits = isBigEndian ? UInt32(bigEndian: words[i]) : UInt32(littleEndian: words[i])
                        dst[i] += Float(bitPattern: bits) * invCh
                    }
                }
            } else if let data = buffers[0].mData {
                let words = data.bindMemory(to: UInt32.self, capacity: frameCount * channels)
                for i in 0..<frameCount {
                    var sum: Float = 0
                    for ch in 0..<channels {
                        let bits = isBigEndian ? UInt32(bigEndian: words[i * channels + ch]) : UInt32(littleEndian: words[i * channels + ch])
                        sum += Float(bitPattern: bits)
                    }
                    dst[i] = sum * invCh
                }
            }
            return outBuffer
        }

        if isSignedInt && asbd.mBitsPerChannel == 16 {
            let scale: Float = 1.0 / 32768.0
            if isNonInterleaved {
                for i in 0..<frameCount { dst[i] = 0 }
                for ch in 0..<min(channels, buffers.count) {
                    guard let data = buffers[ch].mData else { continue }
                    let words = data.bindMemory(to: Int16.self, capacity: frameCount)
                    for i in 0..<frameCount {
                        let val = isBigEndian ? Int16(bigEndian: words[i]) : Int16(littleEndian: words[i])
                        dst[i] += Float(val) * scale * invCh
                    }
                }
            } else if let data = buffers[0].mData {
                let words = data.bindMemory(to: Int16.self, capacity: frameCount * channels)
                for i in 0..<frameCount {
                    var sum: Float = 0
                    for ch in 0..<channels {
                        let val = isBigEndian ? Int16(bigEndian: words[i * channels + ch]) : Int16(littleEndian: words[i * channels + ch])
                        sum += Float(val) * scale
                    }
                    dst[i] = sum * invCh
                }
            }
            return outBuffer
        }

        if isSignedInt && asbd.mBitsPerChannel == 32 {
            let scale: Float = 1.0 / 2147483648.0
            if let data = buffers[0].mData {
                let words = data.bindMemory(to: Int32.self, capacity: frameCount * channels)
                for i in 0..<frameCount {
                    var sum: Float = 0
                    for ch in 0..<channels {
                        let val = isBigEndian ? Int32(bigEndian: words[i * channels + ch]) : Int32(littleEndian: words[i * channels + ch])
                        sum += Float(val) * scale
                    }
                    dst[i] = sum * invCh
                }
            }
            return outBuffer
        }

        return nil
    }

    public func attachLocationToActiveRecording(_ location: RecordingLocation?) {
        if let location {
            activeLocation = location
        }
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
        // Flush any remaining partial speech BEFORE stopping so the final sentence is never dropped.
        transcriber.stop(at: elapsed)

        if appAudioCaptureMode {
            appAudioCaptureMode = false
            RPScreenRecorder.shared().stopCapture { _ in }
            appAudioFileLock.withLock { $0.file = nil }
        } else if !simulatedCaptureMode {
            audioEngine.inputNode.removeTap(onBus: 0)
            audioEngine.stop()
            try? audioEngine.inputNode.setVoiceProcessingEnabled(false)
        }
        audioFile = nil

        let partial = transcriber.livePartialText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !partial.isEmpty && liveSegments.last?.text != partial {
            let start = max(0, liveSegments.last?.endTime ?? 0)
            liveSegments.append(TranscriptSegment(
                startTime: start,
                endTime: max(start + 0.8, elapsed),
                text: partial,
                confidence: 0.9,
                speakerLabel: transcriber.activeEngineLabel,
                kind: .speech
            ))
        }

        let savedFileName = activeFileName
        let hardwareDuration: Double? = savedFileName.flatMap { name in
            let url = name.hasPrefix("/")
                ? URL(fileURLWithPath: name)
                : audioDirectoryURL().appendingPathComponent(name)
            guard let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate > 0 else { return nil }
            return Double(file.length) / file.processingFormat.sampleRate
        }
        let finalDuration = max(1.0, hardwareDuration ?? elapsed)
        let detectedSpeakers = diarizer.currentSpeakers()
        let sleepSummary = sleepAnalyzer.buildSummary(totalDuration: finalDuration)
        let session = RecordingSession(
            title: activeSessionTitle,
            createdAt: recordingStartDate ?? Date(),
            duration: finalDuration,
            audioFileName: activeFileName,
            localeIdentifier: transcriber.localeIdentifier,
            isSample: false,
            deviceName: activeSourceKind == .phoneCall ? "Speakerphone Call" : UIDevice.current.name,
            sourceKind: activeSourceKind,
            audioCaptureMode: captureMode,
            compressionPreset: compressionPreset,
            channelCount: activeChannelCount,
            location: activeLocation,
            sleepReport: (sleepMonitorEnabled || sleepSummary.hasFindings) ? sleepSummary : nil,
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
        activeLocation = nil
        onTelemetryTick?()
        return session
    }

    // MARK: - Playback, Voice Focus DSP & Spatial 3D Audio

    public func setPlaybackEnhancement(_ mode: PlaybackEnhancementMode) {
        playbackEnhancement = mode
        applyPlaybackDSPSettings()
    }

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

        guard let fileName = session.audioFileName else { return }
        let url = audioDirectoryURL().appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return }

        try? configurePlaybackAudioSession()
        if buildDSPPlaybackEngine(for: url) {
            return
        }

        // Fallback to AVAudioPlayer if AVAudioFile engine graph fails for a given codec
        audioPlayerFallback = try? AVAudioPlayer(contentsOf: url)
        audioPlayerFallback?.enableRate = true
        audioPlayerFallback?.rate = playbackRate
        audioPlayerFallback?.prepareToPlay()
    }

    /// Synchronizes ReVox's timeline & CC playhead from an external player (e.g. embedded YouTube WKWebView).
    /// Returns a seek target timestamp if `playbackSkipMode` determines we should jump over a silent/non-speech gap.
    @discardableResult
    public func syncExternalPlaybackTime(_ time: Double, isPlaying externalPlaying: Bool, for session: RecordingSession) -> Double? {
        if playingSessionId != session.id {
            currentPlaybackSession = session
            playingSessionId = session.id
        }
        let clamped = min(max(0, time), max(0.1, session.duration))
        if abs(playbackTime - clamped) >= 0.08 {
            playbackTime = clamped
        }
        if isPlaying != externalPlaying && playbackNode == nil && audioPlayerFallback == nil {
            isPlaying = externalPlaying
        }

        guard externalPlaying, playbackSkipMode != .off else { return nil }
        guard Date().timeIntervalSince(lastExternalSkipAt) >= 1.1 else { return nil }
        if let jumpTarget = PlaybackSkipPlanner.nextJumpTarget(
            currentTime: clamped,
            session: session,
            mode: playbackSkipMode
        ), jumpTarget < session.duration - 0.25 {
            lastExternalSkipAt = Date()
            playbackTime = jumpTarget
            return jumpTarget
        }
        return nil
    }

    public func seek(to time: Double, in session: RecordingSession) {
        if playingSessionId != session.id {
            loadSessionForPlayback(session)
        }
        let clamped = min(max(0, time), max(0.1, session.duration))
        playbackTime = clamped
        audioPlayerFallback?.currentTime = clamped
        if isPlaying, playbackNode != nil {
            schedulePlaybackSegment(from: clamped)
        }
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
        playbackTimePitch?.rate = rate
        audioPlayerFallback?.rate = rate
    }

    public func pausePlayback() {
        isPlaying = false
        playbackNode?.pause()
        audioPlayerFallback?.pause()
        playbackTimer?.invalidate()
        playbackTimer = nil
        onTelemetryTick?()
    }

    public func stopPlayback() {
        isPlaying = false
        playbackNode?.stop()
        playbackEngine?.stop()
        playbackEngine = nil
        playbackNode = nil
        playbackEQ = nil
        playbackTimePitch = nil
        playbackEnvironment = nil
        playbackAudioFile = nil
        audioPlayerFallback?.stop()
        audioPlayerFallback = nil
        playbackTimer?.invalidate()
        playbackTimer = nil
    }

    private func buildDSPPlaybackEngine(for url: URL) -> Bool {
        do {
            let file = try AVAudioFile(forReading: url)
            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            let eq = AVAudioUnitEQ(numberOfBands: 3)
            let timePitch = AVAudioUnitTimePitch()
            let environment = AVAudioEnvironmentNode()

            timePitch.rate = playbackRate
            environment.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
            environment.renderingAlgorithm = .HRTFHQ
            player.position = AVAudio3DPoint(x: 0, y: 0, z: -1.0)

            engine.attach(player)
            engine.attach(eq)
            engine.attach(timePitch)
            engine.attach(environment)

            let format = file.processingFormat
            engine.connect(player, to: eq, format: format)
            engine.connect(eq, to: timePitch, format: format)

            // Route both mono AND stereo/spatial recordings through AVAudioEnvironmentNode
            // so Spatial 3D playback works on every recording.
            let monoSpatialFormat = AVAudioFormat(
                standardFormatWithSampleRate: format.sampleRate,
                channels: 1
            )
            if format.channelCount == 1 {
                engine.connect(timePitch, to: environment, format: format)
                engine.connect(environment, to: engine.mainMixerNode, format: nil)
            } else if let monoFmt = monoSpatialFormat {
                let downmixer = AVAudioMixerNode()
                engine.attach(downmixer)
                engine.connect(timePitch, to: downmixer, format: format)
                engine.connect(downmixer, to: environment, format: monoFmt)
                engine.connect(environment, to: engine.mainMixerNode, format: nil)
            } else {
                engine.connect(timePitch, to: engine.mainMixerNode, format: format)
            }

            engine.prepare()
            try engine.start()

            self.playbackAudioFile = file
            self.playbackEngine = engine
            self.playbackNode = player
            self.playbackEQ = eq
            self.playbackTimePitch = timePitch
            self.playbackEnvironment = environment
            applyPlaybackDSPSettings()
            return true
        } catch {
            return false
        }
    }

    private func applyPlaybackDSPSettings() {
        guard let eq = playbackEQ else { return }
        let band0 = eq.bands[0] // High-pass rumble filter
        let band1 = eq.bands[1] // Vocal presence / mud control
        let band2 = eq.bands[2] // High-frequency hiss filter

        switch playbackEnhancement {
        case .original:
            band0.bypass = true
            band1.bypass = true
            band2.bypass = true
            eq.globalGain = 0
            playbackNode?.position = AVAudio3DPoint(x: 0, y: 0, z: -1.0)
            playbackEnvironment?.outputVolume = 1.0

        case .voiceFocus:
            // Cut low-end HVAC/desk rumble, boost vocal intelligibility (2.6 kHz), gentle top hiss roll-off
            band0.filterType = .highPass
            band0.frequency = 120
            band0.bypass = false

            band1.filterType = .parametric
            band1.frequency = 2600
            band1.bandwidth = 1.2
            band1.gain = 5.5
            band1.bypass = false

            band2.filterType = .lowPass
            band2.frequency = 7600
            band2.bypass = false
            eq.globalGain = 1.5
            playbackNode?.position = AVAudio3DPoint(x: 0, y: 0, z: -0.8)

        case .noiseReduction:
            // Stronger background suppression for noisy cafés / transit / fans
            band0.filterType = .highPass
            band0.frequency = 165
            band0.bypass = false

            band1.filterType = .parametric
            band1.frequency = 480
            band1.bandwidth = 1.1
            band1.gain = -3.5
            band1.bypass = false

            band2.filterType = .highShelf
            band2.frequency = 5600
            band2.gain = -9.5
            band2.bypass = false
            eq.globalGain = 2.0
            playbackNode?.position = AVAudio3DPoint(x: 0, y: 0, z: -0.9)

        case .spatialStage:
            // Clean voice clarity + 3D HRTF spatial stage width
            band0.filterType = .highPass
            band0.frequency = 90
            band0.bypass = false

            band1.filterType = .parametric
            band1.frequency = 3000
            band1.bandwidth = 1.4
            band1.gain = 2.5
            band1.bypass = false

            band2.bypass = true
            eq.globalGain = 1.0
            updateSpatialSpeakerPosition(for: currentSpeakerAtPlayback())
        }
    }

    private func currentSpeakerAtPlayback() -> String? {
        guard let session = currentPlaybackSession else { return nil }
        return session.transcript.first(where: { playbackTime >= $0.startTime && playbackTime <= $0.endTime })?.speakerId
    }

    private func updateSpatialSpeakerPosition(for speakerId: String?) {
        guard playbackEnhancement == .spatialStage, let node = playbackNode else { return }
        switch speakerId {
        case "A": node.position = AVAudio3DPoint(x: -1.1, y: 0.1, z: -1.2)
        case "B": node.position = AVAudio3DPoint(x: 1.1, y: 0.1, z: -1.2)
        case "C": node.position = AVAudio3DPoint(x: 0.0, y: 0.25, z: -1.5)
        case "D": node.position = AVAudio3DPoint(x: -0.7, y: -0.1, z: -1.6)
        default: node.position = AVAudio3DPoint(x: 0.0, y: 0.0, z: -1.1)
        }
    }

    private func schedulePlaybackSegment(from seconds: Double) {
        guard let file = playbackAudioFile, let player = playbackNode else { return }
        player.stop()
        let sampleRate = file.processingFormat.sampleRate
        let startFrame = AVAudioFramePosition(max(0, seconds) * sampleRate)
        let remainingFrames = file.length - startFrame
        guard remainingFrames > 0 else { return }

        playbackStartOffset = seconds
        player.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: AVAudioFrameCount(min(remainingFrames, AVAudioFramePosition(AVAudioFrameCount.max))),
            at: nil
        )
        if playbackEngine?.isRunning == false {
            try? playbackEngine?.start()
        }
        player.play()
    }

    private func startPlaybackLoop() {
        guard let session = currentPlaybackSession else { return }
        if playbackTime >= session.duration - 0.1 {
            playbackTime = 0
        }

        if playbackNode != nil {
            playbackTimePitch?.rate = playbackRate
            applyPlaybackDSPSettings()
            schedulePlaybackSegment(from: playbackTime)
        } else if let fallback = audioPlayerFallback {
            fallback.currentTime = playbackTime
            fallback.rate = playbackRate
            fallback.play()
        }
        isPlaying = true

        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, let session = self.currentPlaybackSession else { return }
                if let node = self.playbackNode,
                   let nodeTime = node.lastRenderTime,
                   let playerTime = node.playerTime(forNodeTime: nodeTime),
                   playerTime.sampleRate > 0 {
                    // Use playerTime.sampleRate (hardware render rate), NOT file.processingFormat.sampleRate,
                    // preventing continuous 44.1kHz vs 48kHz timeline drift during playback.
                    self.playbackTime = min(
                        session.duration,
                        self.playbackStartOffset + Double(playerTime.sampleTime) / playerTime.sampleRate
                    )
                } else if let player = self.audioPlayerFallback, player.isPlaying {
                    self.playbackTime = player.currentTime
                } else {
                    self.playbackTime += 0.1 * Double(self.playbackRate)
                }

                if self.playbackEnhancement == .spatialStage {
                    self.updateSpatialSpeakerPosition(for: self.currentSpeakerAtPlayback())
                }

                if self.playbackSkipMode != .off,
                   let jumpTarget = PlaybackSkipPlanner.nextJumpTarget(
                       currentTime: self.playbackTime,
                       session: session,
                       mode: self.playbackSkipMode
                   ) {
                    self.playbackTime = jumpTarget
                    self.audioPlayerFallback?.currentTime = jumpTarget
                    if jumpTarget >= session.duration - 0.05 {
                        self.pausePlayback()
                    } else if self.playbackNode != nil {
                        self.schedulePlaybackSegment(from: jumpTarget)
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

    // MARK: - Private Audio Session & Capture Configuration

    private func requestMicPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private func configureBackgroundAudioSession(for mode: AudioCaptureMode) throws {
        let session = AVAudioSession.sharedInstance()

        switch mode {
        case .voiceIsolation:
            // VoiceChat enables Apple's hardware Voice Processing pipeline & AirPods Voice Isolation
            try session.setCategory(
                .playAndRecord,
                mode: .voiceChat,
                options: [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers]
            )
            try? session.setSupportsMultichannelContent(false)

        case .standard:
            // Default mode preserves full-bandwidth natural capture (including far-field / speaker audio)
            // without playback-oriented spokenAudio ducking or aggressive VoIP narrowband filtering.
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP, .mixWithOthers]
            )
            try? session.setSupportsMultichannelContent(false)

        case .spatialAudio:
            // Enable multichannel / stereo polar pattern on iPhone & iPad built-in mic array
            try session.setCategory(
                .playAndRecord,
                mode: .videoRecording,
                options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers]
            )
            try? session.setSupportsMultichannelContent(true)
            configureStereoPolarPatternIfAvailable(on: session)
        }

        try? session.setPreferredIOBufferDuration(0.02)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func configureStereoPolarPatternIfAvailable(on session: AVAudioSession) {
        guard let inputs = session.availableInputs,
              let builtInMic = inputs.first(where: { $0.portType == .builtInMic }),
              let dataSources = builtInMic.dataSources else { return }

        if let stereoSource = dataSources.first(where: { $0.supportedPolarPatterns?.contains(.stereo) == true }) {
            try? stereoSource.setPreferredPolarPattern(.stereo)
            try? builtInMic.setPreferredDataSource(stereoSource)
            try? session.setPreferredInput(builtInMic)
            try? session.setPreferredInputOrientation(.portrait)
        }
    }

    private func configurePlaybackAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playback,
            mode: .spokenAudio,
            options: [.allowAirPlay, .allowBluetoothA2DP]
        )
        try? session.setSupportsMultichannelContent(true)
        try session.setActive(true)
    }

    private func startHardwareCapture(mode: AudioCaptureMode) throws {
        let input = audioEngine.inputNode

        // Toggle Apple's hardware Voice Processing I/O (echo cancellation + background noise suppression + AGC)
        if mode == .voiceIsolation {
            try? input.setVoiceProcessingEnabled(true)
            input.isVoiceProcessingBypassed = false
            input.isVoiceProcessingAGCEnabled = true
        } else {
            try? input.setVoiceProcessingEnabled(false)
        }

        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 && format.sampleRate > 0 else {
            throw NSError(domain: "ReVoxAudio", code: 1, userInfo: [NSLocalizedDescriptionKey: "No audio input format available"])
        }
        activeChannelCount = Int(format.channelCount)

        // Encode in real time using the user's selected compression preset (AAC / ALAC `.m4a`)
        // with automatic fallback to raw `.caf` if an exotic Bluetooth route rejects compressed settings.
        let timestamp = Int(Date().timeIntervalSince1970)
        let channels = max(1, Int(format.channelCount))
        let compressedSettings: [String: Any]
        switch compressionPreset {
        case .ultraCompact, .voiceEfficient, .balanced:
            let sampleRate = min(format.sampleRate, compressionPreset.targetSampleRate)
            compressedSettings = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitRateKey: compressionPreset.targetBitRate * channels,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
        case .studioLossless:
            compressedSettings = [
                AVFormatIDKey: kAudioFormatAppleLossless,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitDepthHintKey: 16
            ]
        }

        let file: AVAudioFile
        let fileName: String
        let m4aName = "revox-\(timestamp).\(compressionPreset.fileExtension)"
        let m4aURL = audioDirectoryURL().appendingPathComponent(m4aName)
        if let encodedFile = try? AVAudioFile(
            forWriting: m4aURL,
            settings: compressedSettings,
            commonFormat: format.commonFormat,
            interleaved: format.isInterleaved
        ) {
            file = encodedFile
            fileName = m4aName
        } else {
            let cafName = "revox-\(timestamp).caf"
            let cafURL = audioDirectoryURL().appendingPathComponent(cafName)
            file = try AVAudioFile(forWriting: cafURL, settings: format.settings)
            fileName = cafName
        }
        self.audioFile = file
        self.activeFileName = fileName

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            try? file.write(from: buffer)
            let frameLength = Int(buffer.frameLength)
            if frameLength > 0 {
                let sr = buffer.format.sampleRate
                self.writtenFramesLock.withLock { st in
                    st.frames += Int64(frameLength)
                    if sr > 0 { st.sampleRate = sr }
                }
            }
            // Feed Apple Speech synchronously on the tap thread before CoreAudio reuses the buffer
            self.transcriber.append(buffer: buffer)

            // Accumulate mono-mixed PCM samples across the full 200ms window (zero dropped audio)
            if frameLength > 0, let chData = buffer.floatChannelData {
                let chCount = Int(buffer.format.channelCount)
                var mono = [Float](repeating: 0, count: frameLength)
                if chCount == 1 {
                    let ch0 = chData[0]
                    for i in 0..<frameLength { mono[i] = ch0[i] }
                } else {
                    let inv = 1.0 / Float(chCount)
                    for i in 0..<frameLength {
                        var sum: Float = 0
                        for c in 0..<chCount { sum += chData[c][i] }
                        mono[i] = sum * inv
                    }
                }
                let sr = buffer.format.sampleRate
                let writtenTotal = self.writtenFramesLock.withLock { $0.frames }
                let endSec = sr > 0 ? Double(writtenTotal) / sr : 0
                self.appendToRollingContextBuffer(mono: mono, sourceSampleRate: sr, endTimeSeconds: endSec)
                self.pcmAccumulatorLock.withLock { state in
                    state.sampleRate = sr
                    state.samples.append(contentsOf: mono)
                    // Cap backlog to 0.6s in case of brief UI stall
                    let maxCap = Int(sr * 0.6)
                    if state.samples.count > maxCap {
                        state.samples.removeFirst(state.samples.count - maxCap)
                    }
                }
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
                if self.simulatedCaptureMode {
                    self.elapsed += 0.2
                } else {
                    let (frames, sr) = self.writtenFramesLock.withLock { ($0.frames, $0.sampleRate) }
                    if frames > 0 && sr > 0 {
                        self.elapsed = Double(frames) / sr
                    } else {
                        self.elapsed += 0.2
                    }
                }

                let decision: AcousticActivityClassifier.FrameDecision
                if self.simulatedCaptureMode {
                    let phase = self.elapsed
                    let speechWave = sin(phase * 1.4) > 0.25
                    let motionWave = !speechWave && sin(phase * 0.7) > 0.72
                    if speechWave {
                        let rmsDb = -20 + sin(phase * 7.3) * 6
                        decision = .init(
                            rmsDb: rmsDb, peakDb: rmsDb + 5,
                            level: min(1.0, max(0.05, (rmsDb + 60) / 52)),
                            zcr: 0.08, voiceBandRatio: 0.78, voicing: 0.72,
                            pitchHz: (Int(phase / 6.0) % 2 == 0) ? 122.0 : 218.0,
                            kind: .speech
                        )
                    } else if motionWave {
                        let rmsDb = -33 + cos(phase * 5.1) * 4
                        decision = .init(
                            rmsDb: rmsDb, peakDb: rmsDb + 12,
                            level: min(1.0, max(0.05, (rmsDb + 60) / 52)),
                            zcr: 0.03, voiceBandRatio: 0.22, voicing: 0.14,
                            pitchHz: nil,
                            kind: .ambientMotion
                        )
                    } else {
                        let rmsDb = -54 + sin(phase * 2.1) * 2
                        decision = .init(
                            rmsDb: rmsDb, peakDb: rmsDb + 2,
                            level: 0.08,
                            zcr: 0.01, voiceBandRatio: 0.1, voicing: 0.05,
                            pitchHz: nil,
                            kind: .quiet
                        )
                    }
                } else {
                    let drained: (samples: [Float], sampleRate: Double) = self.pcmAccumulatorLock.withLock { state in
                        let out = (state.samples, state.sampleRate)
                        state.samples.removeAll(keepingCapacity: true)
                        return out
                    }
                    decision = self.activityClassifier.classify(
                        samples: drained.samples,
                        sampleRate: drained.sampleRate
                    )
                    if !drained.samples.isEmpty {
                        self.sleepAnalyzer.observe(
                            samples: drained.samples,
                            sampleRate: drained.sampleRate,
                            timestamp: max(0, self.elapsed - 0.2)
                        )
                        if self.liveSamples.count % 10 == 0 {
                            let interim = self.sleepAnalyzer.buildSummary(totalDuration: self.elapsed)
                            self.liveSnoreCount = interim.snoreCount
                            self.liveBreathingPauseCount = interim.pauseCount
                        }
                    }
                }

                var detectedSpeakerId: String? = nil
                if decision.kind == .speech, let f0 = decision.pitchHz {
                    let profile = self.diarizer.observe(
                        VoiceDiarizer.AcousticObservation(pitchHz: f0, brightness: decision.zcr, duration: 0.2)
                    )
                    detectedSpeakerId = profile.id
                    self.currentSpeakerId = profile.id
                    self.liveSpeakers = self.enrichLiveSpeakersWithKnownPeople(self.diarizer.currentSpeakers())
                }

                self.currentDb = decision.rmsDb
                self.currentLevel = decision.level
                self.currentActivity = decision.kind

                let sample = ActivitySample(
                    id: self.liveSamples.count,
                    time: self.elapsed,
                    rmsDb: decision.rmsDb,
                    peakDb: decision.peakDb,
                    level: decision.level,
                    kind: decision.kind,
                    speakerId: detectedSpeakerId
                )
                self.liveSamples.append(sample)
                self.onTelemetryTick?()
            }
        }
    }

    // MARK: - Live Known-Person Matching & Contextual Retroactive Backfill

    private func enrichLiveSpeakersWithKnownPeople(_ rawSpeakers: [SpeakerProfile]) -> [SpeakerProfile] {
        guard !knownPeopleSnapshot.isEmpty else { return rawSpeakers }
        var usedPersonIds: Set<String> = []
        return rawSpeakers.map { spk in
            var copy = spk
            if let matched = VoicePersonRegistry.matchKnownPerson(
                pitchHz: spk.averagePitchHz,
                voiceEstimate: spk.voiceEstimate,
                in: knownPeopleSnapshot.filter { !usedPersonIds.contains($0.id) }
            ) {
                usedPersonIds.insert(matched.id)
                copy.personId = matched.id
                if matched.name != "Person \(matched.code.dropFirst())" {
                    copy.displayName = matched.name
                }
                copy.avatarSymbol = matched.avatarSymbol
                copy.avatarImageFileName = matched.avatarImageFileName
                if !matched.habitualLocales.isEmpty {
                    copy.preferredLocales = matched.habitualLocales
                }
            }
            return copy
        }
    }

    nonisolated private func appendToRollingContextBuffer(mono: [Float], sourceSampleRate: Double, endTimeSeconds: Double) {
        guard !mono.isEmpty, sourceSampleRate > 0 else { return }
        let targetSR = 16_000.0
        let downsampled: [Float]
        if abs(sourceSampleRate - targetSR) < 100 {
            downsampled = mono
        } else {
            let ratio = sourceSampleRate / targetSR
            let outCount = max(1, Int(Double(mono.count) / ratio))
            var out = [Float](repeating: 0, count: outCount)
            for i in 0..<outCount {
                let srcIdx = min(mono.count - 1, Int(Double(i) * ratio))
                out[i] = mono[srcIdx]
            }
            downsampled = out
        }

        rollingContextLock.withLock { buf in
            buf.samples.append(contentsOf: downsampled)
            let maxCount = Int(buf.sampleRate * buf.maxSeconds)
            if buf.samples.count > maxCount {
                buf.samples.removeFirst(buf.samples.count - maxCount)
            }
            buf.endTimeSeconds = endTimeSeconds
        }
    }

    private func writeRollingSliceToTempCAF(startTime: Double, endTime: Double) -> URL? {
        let padStart = max(0, startTime - 0.20)
        let padEnd = endTime + 0.25
        let snapshot: (slice: [Float], sr: Double)? = rollingContextLock.withLock { buf in
            guard !buf.samples.isEmpty else { return nil }
            let bufDuration = Double(buf.samples.count) / buf.sampleRate
            let bufStart = max(0, buf.endTimeSeconds - bufDuration)
            guard padEnd > bufStart + 0.3, padStart < buf.endTimeSeconds else { return nil }
            let i0 = max(0, Int((padStart - bufStart) * buf.sampleRate))
            let i1 = min(buf.samples.count, Int((padEnd - bufStart) * buf.sampleRate))
            guard i1 - i0 >= Int(buf.sampleRate * 0.45) else { return nil }
            return (Array(buf.samples[i0..<i1]), buf.sampleRate)
        }
        guard let snapshot,
              let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: snapshot.sr, channels: 1, interleaved: false),
              let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(snapshot.slice.count)),
              let dst = pcm.floatChannelData?[0] else {
            return nil
        }
        pcm.frameLength = AVAudioFrameCount(snapshot.slice.count)
        for i in 0..<snapshot.slice.count { dst[i] = snapshot.slice[i] }

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("revox-ctx-\(UUID().uuidString).caf")
        do {
            let file = try AVAudioFile(forWriting: tempURL, settings: fmt.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: pcm)
            return tempURL
        } catch {
            return nil
        }
    }

    /// Retroactively re-transcribes recent low-quality or language-mismatched live segments using the
    /// evolving conversation context + identified speaker's habitual languages (non-blocking, ring-buffer backed).
    private func scheduleLiveContextualBackfill(forcedContextLocale: String?) {
        guard isRecording, !simulatedCaptureMode, !isBackfillingLiveContext, !liveSegments.isEmpty else { return }

        var speakerHabits: [String: [String]] = [:]
        for spk in liveSpeakers {
            if let prefs = spk.preferredLocales, !prefs.isEmpty {
                speakerHabits[spk.id] = prefs
            }
        }
        var priorities = activeCandidateLocales
        if let forced = forcedContextLocale, !forced.isEmpty {
            priorities.removeAll { $0 == forced }
            priorities.insert(forced, at: 0)
        }

        let minWindowStart = max(0, elapsed - 28.0)
        let candidates = SpeakerLanguageContextEngine.retroactiveCorrectionCandidates(
            segments: liveSegments,
            sessionLocale: forcedContextLocale ?? transcriber.localeIdentifier,
            speakerHabitualLocales: speakerHabits,
            fallbackPriorities: priorities,
            alreadyRefinedIds: backfilledLiveSegmentIds,
            minStartTime: minWindowStart,
            maxCandidates: 2
        )
        guard !candidates.isEmpty else { return }

        isBackfillingLiveContext = true
        for c in candidates {
            backfilledLiveSegmentIds.insert(c.segment.id)
        }

        Task {
            defer { self.isBackfillingLiveContext = false }
            for candidate in candidates {
                guard self.isRecording else { break }
                let seg = candidate.segment
                guard let sliceURL = self.writeRollingSliceToTempCAF(startTime: seg.startTime, endTime: seg.endTime) else {
                    continue
                }
                defer { try? FileManager.default.removeItem(at: sliceURL) }

                let oldLoc = seg.localeIdentifier ?? self.transcriber.localeIdentifier
                let oldScore = SpeechTranscriptScorer.scoreQuality(
                    text: seg.text,
                    avgConfidence: seg.confidence,
                    localeIdentifier: oldLoc
                )

                var bestText: String?
                var bestLocale: String?
                var bestScore = oldScore

                for loc in candidate.candidateLocales {
                    if let rescanned = await SpeechTranscriber.transcribeSegmentSlice(
                        url: sliceURL,
                        startTime: 0,
                        endTime: max(1.0, (seg.endTime - seg.startTime) + 0.45),
                        localeIdentifier: loc
                    ) {
                        let score = SpeechTranscriptScorer.scoreQuality(
                            text: rescanned,
                            avgConfidence: 0.90,
                            localeIdentifier: loc
                        )
                        if score > bestScore + 0.08 {
                            bestScore = score
                            bestText = rescanned
                            bestLocale = loc
                        }
                    }
                }

                if let newText = bestText, let newLocale = bestLocale,
                   let idx = self.liveSegments.firstIndex(where: { $0.id == seg.id }) {
                    self.liveSegments[idx].text = newText
                    self.liveSegments[idx].localeIdentifier = newLocale
                    self.liveSegments[idx].confidence = max(self.liveSegments[idx].confidence, bestScore)
                    self.liveContextRefinementNote = "\(TimecodeFormatter.format(seg.startTime)) · \(newLocale)"
                    self.onTelemetryTick?()
                }
            }
        }
    }

    private static func defaultTitle() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, HH:mm"
        return formatter.string(from: Date())
    }
}
