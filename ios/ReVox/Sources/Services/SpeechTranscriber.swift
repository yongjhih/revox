@preconcurrency import AVFoundation
import CoreMedia
import Foundation
import os
import Speech

/// High-accuracy on-device & hybrid speech transcription engine for ReVox.
///
/// Architecture:
/// - **iOS 26+ Primary Engine**: Apple's next-gen `Speech.SpeechAnalyzer` + `Speech.SpeechTranscriber`
///   (same neural ASR powering Apple Notes & Voice Memos; ~3% WER vs YouTube CC, native long-form
///   support with no 60s timeout, accurate `CMTimeRange` per-token timestamps, automatic punctuation).
/// - **iOS 17–25 & Uninstalled-Asset Fallback**: Legacy `SFSpeechRecognizer` with fixed partial-timestamp
///   handling (never drops trailing partial text or slices zero-timestamp words).
/// - **True Auto-Language Detection**: In `Auto` mode, starts with the UI-inferred priority language,
///   supports live automatic hot-swap if the spoken audio is clearly another language (e.g. English
///   Keynote playing on a `zh-TW` iPhone), and runs multi-locale quality scoring during post-recording
///   full-file refinement.
@MainActor
public final class SpeechTranscriber: ObservableObject {
    public struct FileTranscriptionResult: Sendable {
        public let segments: [TranscriptSegment]
        public let detectedLocale: String
        public let qualityScore: Double
        public let engineName: String
    }

    @Published public private(set) var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = SFSpeechRecognizer.authorizationStatus()
    @Published public private(set) var supportsOnDevice: Bool = false
    @Published public private(set) var livePartialText: String = ""
    @Published public private(set) var localeIdentifier: String = "zh-TW"
    @Published public private(set) var activeEngineLabel: String = "Apple Speech"

    private var autoDetectEnabled: Bool = false
    private var candidateLocales: [String] = ["zh-TW", "en-US"]
    private var hasAutoHotSwapped: Bool = false
    private var liveSampleBufferText: String = ""
    private var liveSampleConfidences: [Double] = []

    // Legacy SFSpeechRecognizer state
    private var recognizer: SFSpeechRecognizer?
    private let activeRequestLock = OSAllocatedUnfairLock<SFSpeechAudioBufferRecognitionRequest?>(initialState: nil)
    private var task: SFSpeechRecognitionTask?
    private var rotationTimer: Timer?
    private var committedSegmentCount: Int = 0
    private var allowOnDevice: Bool = true

    // iOS 26+ SpeechAnalyzer streaming bridge (stored as Any for iOS 17 deployment-target compatibility)
    private let streamBridgeLock = OSAllocatedUnfairLock<AudioStreamBridge?>(initialState: nil)
    private var analyzerTask: Task<Void, Never>?

    private var isRunning: Bool = false
    private var sessionBaseTime: Double = 0
    private var lastLiveActivityTime: Double = 0
    private var currentTaskToken: UUID = UUID()

    public var onSegmentCommitted: ((TranscriptSegment) -> Void)?
    /// Returns the exact hardware recording clock (`AudioRecorderEngine.elapsed`) so language hot-swaps never drift.
    public var currentElapsedProvider: (() -> Double)?
    /// Fired when `Auto` live detection switches language so garbled wrong-language live segments can be pruned.
    public var onLanguageHotSwapped: ((String) -> Void)?

    public static var onModelDownloadProgress: (@MainActor @Sendable (String, Double?) -> Void)?

    /// Pre-reserves & pre-downloads iOS 26+ `Speech.SpeechAnalyzer` assets for the priority locales
    /// (e.g. UI language + English) at app launch so both live capture and post-recording refinement
    /// run natively on-device without falling back to legacy `SFSpeechRecognizer`.
    public static func prepareAssets(for locales: [String]) async {
        guard #available(iOS 26.0, macOS 26.0, *), Speech.SpeechTranscriber.isAvailable else { return }
        for locId in locales.prefix(2) {
            guard let resolved = await Speech.SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: locId)) else {
                continue
            }
            _ = await ensureLocaleAssetInstalled(resolved: resolved, waitForDownload: false)
        }
    }

    @available(iOS 26.0, macOS 26.0, *)
    private static func ensureLocaleAssetInstalled(resolved: Locale, waitForDownload: Bool) async -> Bool {
        // Reserve locale in AssetInventory first (required on iOS 26+ to prevent SFSpeechError.assetLocaleNotAllocated)
        let reserved = await Speech.AssetInventory.reservedLocales
        let alreadyReserved = reserved.contains(where: { $0.identifier == resolved.identifier })
        if !alreadyReserved {
            if reserved.count >= Speech.AssetInventory.maximumReservedLocales, let oldest = reserved.last {
                _ = await Speech.AssetInventory.release(reservedLocale: oldest)
            }
            _ = try? await Speech.AssetInventory.reserve(locale: resolved)
        }

        let probeModule = Speech.SpeechTranscriber(
            locale: resolved,
            transcriptionOptions: [],
            reportingOptions: [],
            attributeOptions: [.audioTimeRange, .transcriptionConfidence]
        )
        let status = await Speech.AssetInventory.status(forModules: [probeModule])
        if status == .installed {
            return true
        }
        if let req = try? await Speech.AssetInventory.assetInstallationRequest(supporting: [probeModule]) {
            let locLabel = resolved.identifier
            let progress = req.progress
            let runDownload: @Sendable () async -> Bool = {
                let poller = Task {
                    while !Task.isCancelled {
                        let frac = max(0.0, min(1.0, progress.fractionCompleted))
                        await MainActor.run {
                            SpeechTranscriber.onModelDownloadProgress?(locLabel, frac)
                        }
                        try? await Task.sleep(nanoseconds: 250_000_000)
                    }
                }
                defer {
                    poller.cancel()
                    Task { @MainActor in
                        SpeechTranscriber.onModelDownloadProgress?(locLabel, nil)
                    }
                }
                do {
                    try await req.downloadAndInstall()
                    return await Speech.AssetInventory.status(forModules: [probeModule]) == .installed
                } catch {
                    return false
                }
            }

            if waitForDownload {
                return await runDownload()
            } else {
                Task.detached(priority: .utility) {
                    _ = await runDownload()
                }
            }
        }
        return false
    }

    public init(localeIdentifier: String = "zh-TW") {
        self.localeIdentifier = localeIdentifier
        configureRecognizer(localeIdentifier: localeIdentifier)
    }

    public func configureRecognizer(
        localeIdentifier: String,
        autoDetect: Bool = false,
        candidateLocales: [String] = []
    ) {
        self.localeIdentifier = localeIdentifier
        self.autoDetectEnabled = autoDetect
        self.candidateLocales = candidateLocales.isEmpty ? [localeIdentifier, "en-US"] : candidateLocales
        let rec = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
        self.recognizer = rec
        self.supportsOnDevice = rec?.supportsOnDeviceRecognition ?? false
        self.allowOnDevice = self.supportsOnDevice
    }

    public func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                Task { @MainActor in
                    self.authorizationStatus = status
                    continuation.resume(returning: status == .authorized)
                }
            }
        }
    }

    public func start(startTime: Double = 0) {
        stop(at: startTime)
        isRunning = true
        sessionBaseTime = startTime
        lastLiveActivityTime = startTime
        hasAutoHotSwapped = false
        liveSampleBufferText = ""
        liveSampleConfidences = []
        livePartialText = ""

        let token = UUID()
        currentTaskToken = token

        if #available(iOS 26.0, macOS 26.0, *), Speech.SpeechTranscriber.isAvailable {
            startModernLiveAnalyzer(baseTime: startTime, token: token)
        } else {
            startLegacyRecognitionTask(baseTime: startTime, token: token)
        }
    }

    /// Synchronous, thread-safe PCM delivery directly on the CoreAudio tap thread.
    nonisolated public func append(buffer: AVAudioPCMBuffer) {
        if let bridge = streamBridgeLock.withLock({ $0 }) {
            bridge.append(buffer)
            return
        }
        activeRequestLock.withLock { req in
            req?.append(buffer)
        }
    }

    public func stop(at endTime: Double? = nil) {
        let flushTime = endTime ?? max(sessionBaseTime + 1.0, lastLiveActivityTime)
        if isRunning {
            flushCurrentPartialIfNeeded(endTime: flushTime)
        }
        isRunning = false
        rotationTimer?.invalidate()
        rotationTimer = nil
        currentTaskToken = UUID()

        // Tear down iOS 26+ SpeechAnalyzer stream bridge
        if let bridge = streamBridgeLock.withLock({ b -> AudioStreamBridge? in
            let current = b
            b = nil
            return current
        }) {
            bridge.finish()
        }
        analyzerTask?.cancel()
        analyzerTask = nil

        // Tear down legacy SFSpeechRecognizer
        activeRequestLock.withLock { req in
            req?.endAudio()
            req = nil
        }
        task?.cancel()
        task = nil
    }

    // MARK: - iOS 26+ Live SpeechAnalyzer Engine

    @available(iOS 26.0, macOS 26.0, *)
    private func startModernLiveAnalyzer(baseTime: Double, token: UUID) {
        let requestedLocale = Locale(identifier: localeIdentifier)
        let activeLocaleId = localeIdentifier

        // Install a buffering bridge immediately so CoreAudio tap PCM arriving during async setup isn't lost
        let bridge = AudioStreamBridge()
        streamBridgeLock.withLock { $0 = bridge }

        analyzerTask?.cancel()
        analyzerTask = Task { [weak self] in
            guard let self else { return }

            guard let resolvedLocale = await Speech.SpeechTranscriber.supportedLocale(equivalentTo: requestedLocale) else {
                await self.fallbackToLegacyIfActive(baseTime: baseTime, token: token)
                return
            }

            // Ensure locale is reserved & installed on iOS 26+; if still downloading, start download and use legacy right away
            let ready = await Self.ensureLocaleAssetInstalled(resolved: resolvedLocale, waitForDownload: false)
            if !ready {
                await self.fallbackToLegacyIfActive(baseTime: baseTime, token: token)
                return
            }

            let module = Speech.SpeechTranscriber(
                locale: resolvedLocale,
                transcriptionOptions: [],
                reportingOptions: [.volatileResults, .fastResults],
                attributeOptions: [.audioTimeRange, .transcriptionConfidence]
            )

            guard let targetFormat = await Speech.SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                await self.fallbackToLegacyIfActive(baseTime: baseTime, token: token)
                return
            }

            guard self.isRunning, self.currentTaskToken == token else {
                bridge.finish()
                return
            }

            self.activeEngineLabel = "SpeechAnalyzer"
            let (inputStream, continuation) = AsyncStream<Speech.AnalyzerInput>.makeStream()
            bridge.activate(targetFormat: targetFormat) { convertedBuffer in
                continuation.yield(Speech.AnalyzerInput(buffer: convertedBuffer))
            } onFinish: {
                continuation.finish()
            }

            let options = Speech.SpeechAnalyzer.Options(
                priority: .userInitiated,
                modelRetention: .whileInUse
            )
            let analyzer = Speech.SpeechAnalyzer(modules: [module], options: options)

            do {
                try? await analyzer.prepareToAnalyze(in: targetFormat)
                try await analyzer.start(inputSequence: inputStream)

                for try await result in module.results {
                    guard self.isRunning, self.currentTaskToken == token else { break }

                    let rawText = String(result.text.characters)
                    let cleaned = SpeechTranscriptScorer.normalizeText(rawText, localeIdentifier: activeLocaleId)
                    let endSec = result.range.end.isNumeric ? baseTime + CMTimeGetSeconds(result.range.end) : self.lastLiveActivityTime
                    if endSec.isFinite && endSec > self.lastLiveActivityTime {
                        self.lastLiveActivityTime = endSec
                    }

                    if result.isFinal {
                        let confs = Self.extractConfidences(from: result.text)
                        let segs = Self.buildSegments(
                            from: result.text,
                            fallbackRange: result.range,
                            baseTime: baseTime,
                            localeIdentifier: activeLocaleId,
                            activitySamples: [],
                            speakers: [],
                            defaultSpeakerLabel: "SpeechAnalyzer"
                        )
                        for seg in segs {
                            self.onSegmentCommitted?(seg)
                        }
                        self.livePartialText = ""
                        self.evaluateLiveAutoHotSwap(
                            newText: cleaned,
                            confidences: confs,
                            currentElapsed: max(self.lastLiveActivityTime, baseTime + 2.0),
                            token: token
                        )
                    } else if !cleaned.isEmpty {
                        self.livePartialText = cleaned
                        let confs = Self.extractConfidences(from: result.text)
                        self.evaluateLiveAutoHotSwap(
                            newText: cleaned,
                            confidences: confs,
                            currentElapsed: max(self.lastLiveActivityTime, baseTime + 2.0),
                            token: token
                        )
                    }
                }
            } catch {
                if self.isRunning, self.currentTaskToken == token {
                    await self.fallbackToLegacyIfActive(baseTime: max(baseTime, self.lastLiveActivityTime), token: token)
                }
            }
        }
    }

    private func fallbackToLegacyIfActive(baseTime: Double, token: UUID) async {
        guard isRunning, currentTaskToken == token else { return }
        // Drain any pre-buffered audio into legacy SFSpeechRecognizer cleanly
        let prebuffered: [AVAudioPCMBuffer] = streamBridgeLock.withLock { bridge in
            let drained = bridge?.drainPrebufferAndFinish() ?? []
            bridge = nil
            return drained
        }
        startLegacyRecognitionTask(baseTime: baseTime, token: token)
        for buf in prebuffered {
            activeRequestLock.withLock { $0?.append(buf) }
        }
    }

    /// Evaluates whether live streaming in `Auto` mode is clearly encountering a different language
    /// (e.g. English YouTube Keynote while started in `zh-TW`) and seamlessly hot-swaps live ASR.
    private func evaluateLiveAutoHotSwap(
        newText: String,
        confidences: [Double],
        currentElapsed: Double,
        token: UUID
    ) {
        guard autoDetectEnabled, !hasAutoHotSwapped, isRunning, currentTaskToken == token else { return }
        if !newText.isEmpty {
            liveSampleBufferText = newText.count >= liveSampleBufferText.count ? newText : (liveSampleBufferText + " " + newText)
        }
        liveSampleConfidences.append(contentsOf: confidences)

        let avgConf = liveSampleConfidences.isEmpty
            ? 0.0
            : liveSampleConfidences.reduce(0, +) / Double(liveSampleConfidences.count)

        guard SpeechTranscriptScorer.shouldLiveHotSwap(
            text: liveSampleBufferText,
            avgConfidence: avgConf,
            currentLocale: localeIdentifier
        ) else { return }

        guard let alternate = SpeechTranscriptScorer.alternateLiveLocale(
            from: localeIdentifier,
            preferredLocales: candidateLocales
        ) else { return }

        hasAutoHotSwapped = true
        liveSampleBufferText = ""
        liveSampleConfidences = []
        livePartialText = ""
        configureRecognizer(localeIdentifier: alternate, autoDetect: true, candidateLocales: candidateLocales)
        onLanguageHotSwapped?(alternate)

        let anchoredElapsed = currentElapsedProvider?() ?? currentElapsed
        let nextToken = UUID()
        currentTaskToken = nextToken
        sessionBaseTime = anchoredElapsed
        lastLiveActivityTime = anchoredElapsed

        // Tear down previous engine cleanly before launching alternate locale
        if let bridge = streamBridgeLock.withLock({ b -> AudioStreamBridge? in
            let current = b
            b = nil
            return current
        }) {
            bridge.finish()
        }
        analyzerTask?.cancel()
        analyzerTask = nil
        activeRequestLock.withLock { req in
            req?.endAudio()
            req = nil
        }
        task?.cancel()
        task = nil

        if #available(iOS 26.0, macOS 26.0, *), Speech.SpeechTranscriber.isAvailable {
            startModernLiveAnalyzer(baseTime: anchoredElapsed, token: nextToken)
        } else {
            startLegacyRecognitionTask(baseTime: anchoredElapsed, token: nextToken)
        }
    }

    // MARK: - Legacy SFSpeechRecognizer Live Engine (iOS 17–25 & Fallback)

    private func startLegacyRecognitionTask(baseTime: Double, token: UUID) {
        guard isRunning, currentTaskToken == token else { return }
        guard authorizationStatus == .authorized, let recognizer, recognizer.isAvailable else { return }

        activeEngineLabel = "Apple Speech"

        activeRequestLock.withLock { req in
            req?.endAudio()
            req = nil
        }
        task?.finish()
        task = nil

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.taskHint = .dictation
        req.contextualStrings = ["ReVox", "Google", "Keynote", "Gemini", "Passkey", "AirPods", "Spatial Audio", "MCP"]
        if allowOnDevice && recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }

        self.sessionBaseTime = baseTime
        self.committedSegmentCount = 0
        self.livePartialText = ""
        activeRequestLock.withLock { $0 = req }

        // Rotate recognition task every 48s (Apple SFSpeechRecognizer hard-caps single requests near ~60s)
        rotationTimer?.invalidate()
        rotationTimer = Timer.scheduledTimer(withTimeInterval: 48.0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning, self.currentTaskToken == token else { return }
                let nextBase = self.sessionBaseTime + 48.0
                self.flushCurrentPartialIfNeeded(endTime: nextBase)
                let nextToken = UUID()
                self.currentTaskToken = nextToken
                self.startLegacyRecognitionTask(baseTime: nextBase, token: nextToken)
            }
        }

        self.task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, self.currentTaskToken == token else { return }

                if let result {
                    self.processLegacyRecognitionResult(result, token: token)
                }

                if let error {
                    if self.isRunning && self.allowOnDevice {
                        self.allowOnDevice = false
                        let nextToken = UUID()
                        self.currentTaskToken = nextToken
                        self.startLegacyRecognitionTask(baseTime: self.sessionBaseTime, token: nextToken)
                        return
                    }
                    if self.isRunning {
                        let elapsedInTask = (result?.bestTranscription.segments.last.map { $0.timestamp + $0.duration }) ?? 2.0
                        let nextBase = self.sessionBaseTime + max(1.0, elapsedInTask)
                        self.flushCurrentPartialIfNeeded(endTime: nextBase)
                        let nsErr = error as NSError
                        if nsErr.code != 1700 {
                            let nextToken = UUID()
                            self.currentTaskToken = nextToken
                            self.startLegacyRecognitionTask(baseTime: nextBase, token: nextToken)
                        }
                    }
                }
            }
        }
    }

    private func processLegacyRecognitionResult(_ result: SFSpeechRecognitionResult, token: UUID) {
        let transcription = result.bestTranscription
        let segments = transcription.segments
        let fullFormatted = SpeechTranscriptScorer.normalizeText(
            transcription.formattedString,
            localeIdentifier: localeIdentifier
        )

        if let last = segments.last, last.timestamp > 0 {
            let endSec = sessionBaseTime + last.timestamp + last.duration
            if endSec > lastLiveActivityTime { lastLiveActivityTime = endSec }
        }

        if result.isFinal {
            let uncommitted = committedSegmentCount < segments.count ? Array(segments[committedSegmentCount...]) : []
            let joined = Self.joinSegments(uncommitted, localeIdentifier: localeIdentifier)
            let finalText = SpeechTranscriptScorer.normalizeText(
                committedSegmentCount == 0 && !fullFormatted.isEmpty ? fullFormatted : joined,
                localeIdentifier: localeIdentifier
            )
            if !finalText.isEmpty {
                let firstTs = uncommitted.first?.timestamp ?? 0
                let lastTs = uncommitted.last.map { $0.timestamp + $0.duration } ?? (firstTs + 1.5)
                let start = sessionBaseTime + firstTs
                let end = max(start + 0.8, sessionBaseTime + lastTs)
                onSegmentCommitted?(TranscriptSegment(
                    startTime: start,
                    endTime: end,
                    text: finalText,
                    confidence: Self.averageConfidence(uncommitted),
                    speakerLabel: "Apple Speech",
                    kind: .speech
                ))
            }
            committedSegmentCount = segments.count
            livePartialText = ""
            return
        }

        // Only split partial segments when Apple actually populated valid non-zero monotonic timestamps
        // (avoids zero-timestamp corruption & dropped/duplicated words during live partials).
        let hasValidTimestamps = segments.count >= 4
            && segments.contains(where: { $0.timestamp > 0.05 })

        if hasValidTimestamps && segments.count > committedSegmentCount {
            let uncommitted = Array(segments[committedSegmentCount...])
            if uncommitted.count >= 5 {
                var splitOffset: Int? = nil
                let searchLimit = uncommitted.count - 3
                for i in 0..<searchLimit {
                    let cur = uncommitted[i]
                    let next = uncommitted[i + 1]
                    guard cur.timestamp > 0 || cur.duration > 0, next.timestamp > cur.timestamp else { continue }
                    let gap = next.timestamp - (cur.timestamp + cur.duration)
                    let endsSentence = cur.substring.last.map { ".?!。？！".contains($0) } ?? false
                    if gap >= 1.35 || (endsSentence && i >= 3) || (cur.timestamp - uncommitted[0].timestamp >= 12.0 && gap >= 0.4) {
                        splitOffset = i
                    }
                }

                if let split = splitOffset {
                    let toCommit = Array(uncommitted[0...split])
                    let committedText = SpeechTranscriptScorer.normalizeText(
                        Self.joinSegments(toCommit, localeIdentifier: localeIdentifier),
                        localeIdentifier: localeIdentifier
                    )
                    if !committedText.isEmpty {
                        let start = sessionBaseTime + toCommit[0].timestamp
                        let end = sessionBaseTime + (toCommit.last.map { $0.timestamp + $0.duration } ?? (toCommit[0].timestamp + 1.0))
                        onSegmentCommitted?(TranscriptSegment(
                            startTime: start,
                            endTime: max(start + 0.8, end),
                            text: committedText,
                            confidence: Self.averageConfidence(toCommit),
                            speakerLabel: "Apple Speech",
                            kind: .speech
                        ))
                    }
                    committedSegmentCount += (split + 1)
                }
            }
        }

        if committedSegmentCount == 0 && !fullFormatted.isEmpty {
            livePartialText = fullFormatted
        } else if committedSegmentCount < segments.count {
            livePartialText = SpeechTranscriptScorer.normalizeText(
                Self.joinSegments(Array(segments[committedSegmentCount...]), localeIdentifier: localeIdentifier),
                localeIdentifier: localeIdentifier
            )
        }

        if !livePartialText.isEmpty {
            let confs = segments.map { Double($0.confidence) }.filter { $0 > 0 }
            evaluateLiveAutoHotSwap(
                newText: livePartialText,
                confidences: confs,
                currentElapsed: max(lastLiveActivityTime, sessionBaseTime + 2.0),
                token: token
            )
        }
    }

    private func flushCurrentPartialIfNeeded(endTime: Double) {
        let pending = SpeechTranscriptScorer.normalizeText(livePartialText, localeIdentifier: localeIdentifier)
        guard !pending.isEmpty else { return }
        let start = max(0, min(endTime - 2.5, sessionBaseTime))
        onSegmentCommitted?(TranscriptSegment(
            startTime: start,
            endTime: max(start + 0.8, endTime),
            text: pending,
            confidence: 0.88,
            speakerLabel: activeEngineLabel,
            kind: .speech
        ))
        livePartialText = ""
    }

    // MARK: - High-Accuracy Full-File Offline Transcription & Auto-Language Detection

    public static func transcribeFile(
        url: URL,
        localeIdentifier: String,
        activitySamples: [ActivitySample],
        speakers: [SpeakerProfile]
    ) async -> [TranscriptSegment] {
        let res = await transcribeFileAutoDetect(
            url: url,
            preferredLocales: [localeIdentifier],
            autoDetect: false,
            activitySamples: activitySamples,
            speakers: speakers
        )
        return res.segments
    }

    /// Re-transcribes a single transcript segment's audio window `[startTime, endTime]` in a user-chosen language.
    public static func transcribeSegmentSlice(
        url: URL,
        startTime: Double,
        endTime: Double,
        localeIdentifier: String
    ) async -> String? {
        let paddedStart = max(0, startTime - 0.35)
        let paddedDuration = max(1.0, (endTime - startTime) + 0.70)
        guard let sliceURL = extractAudioWindow(from: url, startSeconds: paddedStart, durationSeconds: paddedDuration) else {
            return nil
        }
        defer { try? FileManager.default.removeItem(at: sliceURL) }
        let res = await transcribeSingleLocale(
            url: sliceURL,
            localeIdentifier: localeIdentifier,
            activitySamples: [],
            speakers: []
        )
        let combined = res.segments.map(\.text).joined(separator: localeIdentifier.lowercased().hasPrefix("zh") || localeIdentifier.lowercased().hasPrefix("ja") ? "" : " ")
        let cleaned = SpeechTranscriptScorer.normalizeText(combined, localeIdentifier: localeIdentifier)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Full-file transcription supporting:
    /// - Single explicit language (`selectedLocales.count == 1`)
    /// - Multi-language best-match detection among the user's chosen locales (`bilingualChunkScan == false`)
    /// - Bilingual / mixed-language per-window scan (`bilingualChunkScan == true`), scoring each ~22s chunk
    ///   across the selected languages and keeping the best-matching language per window!
    public static func transcribeFileMultiLanguage(
        url: URL,
        selectedLocales: [String],
        bilingualChunkScan: Bool,
        activitySamples: [ActivitySample],
        speakers: [SpeakerProfile],
        onStageProgress: (@MainActor @Sendable (String, Double?) -> Void)? = nil
    ) async -> FileTranscriptionResult {
        var unique: [String] = []
        for loc in selectedLocales where !loc.isEmpty && !unique.contains(loc) {
            unique.append(loc)
        }
        guard !unique.isEmpty else {
            return await transcribeFileAutoDetect(
                url: url,
                preferredLocales: ["en-US", "zh-TW"],
                autoDetect: true,
                activitySamples: activitySamples,
                speakers: speakers
            )
        }

        if unique.count == 1 {
            let loc = unique[0]
            onStageProgress?("SpeechAnalyzer (\(loc))", nil)
            return await transcribeSingleLocale(
                url: url,
                localeIdentifier: loc,
                activitySamples: activitySamples,
                speakers: speakers
            )
        }

        let totalDuration = fileDurationSeconds(url: url)

        // Bilingual / mixed-language mode: score each selected language per ~22s window and stitch winners!
        if bilingualChunkScan && totalDuration > 14.0 {
            let windowSec = 22.0
            let totalWindows = max(1, Int(ceil(totalDuration / windowSec)))
            var stitched: [TranscriptSegment] = []
            var winningLocales: [String] = []
            var scoreSum = 0.0
            var engineLabel = "SpeechAnalyzer"

            for wIdx in 0..<totalWindows {
                let startSec = Double(wIdx) * windowSec
                let durSec = min(windowSec, totalDuration - startSec)
                if durSec < 0.8 { break }

                let frac = Double(wIdx) / Double(totalWindows)
                onStageProgress?(
                    "Scanning \(TimecodeFormatter.format(startSec))–\(TimecodeFormatter.format(startSec + durSec)) (\(unique.joined(separator: "/")))",
                    frac
                )

                guard let sliceURL = extractAudioWindow(from: url, startSeconds: startSec, durationSeconds: durSec) else {
                    continue
                }
                defer { try? FileManager.default.removeItem(at: sliceURL) }

                var bestWindow: FileTranscriptionResult?
                for loc in unique {
                    let cand = await transcribeSingleLocale(
                        url: sliceURL,
                        localeIdentifier: loc,
                        activitySamples: [],
                        speakers: speakers
                    )
                    if bestWindow == nil || cand.qualityScore > (bestWindow?.qualityScore ?? -1) {
                        bestWindow = cand
                    }
                }

                if let winner = bestWindow, !winner.segments.isEmpty {
                    engineLabel = winner.engineName
                    scoreSum += winner.qualityScore
                    if !winningLocales.contains(winner.detectedLocale) {
                        winningLocales.append(winner.detectedLocale)
                    }
                    let shifted = winner.segments.map { seg -> TranscriptSegment in
                        var copy = seg
                        copy.startTime += startSec
                        copy.endTime += startSec
                        return copy
                    }
                    stitched.append(contentsOf: shifted)
                }
            }

            let localeSummary = winningLocales.isEmpty ? unique[0] : winningLocales.joined(separator: " + ")
            let avgScore = winningLocales.isEmpty ? 0.0 : scoreSum / Double(max(1, totalWindows))
            return FileTranscriptionResult(
                segments: stitched.sorted { $0.startTime < $1.startTime },
                detectedLocale: localeSummary,
                qualityScore: avgScore,
                engineName: engineLabel
            )
        }

        // Standard multi-language auto-pick among ONLY the user's selected locales
        let probeSliceURL: URL? = totalDuration > 35.0
            ? createSpeechProbeSlice(from: url, activitySamples: activitySamples, maxDuration: 24.0)
            : nil
        defer {
            if let slice = probeSliceURL { try? FileManager.default.removeItem(at: slice) }
        }
        let probeURL = probeSliceURL ?? url

        var best: FileTranscriptionResult?
        for (idx, loc) in unique.enumerated() {
            let frac = Double(idx) / Double(unique.count + (probeSliceURL != nil ? 1 : 0))
            onStageProgress?("Testing \(loc) (\(idx + 1)/\(unique.count))...", frac)
            let cand = await transcribeSingleLocale(
                url: probeURL,
                localeIdentifier: loc,
                activitySamples: probeSliceURL == nil ? activitySamples : [],
                speakers: probeSliceURL == nil ? speakers : []
            )
            if best == nil || cand.qualityScore > (best?.qualityScore ?? -1) {
                best = cand
            }
        }

        guard let winner = best else {
            return FileTranscriptionResult(segments: [], detectedLocale: unique[0], qualityScore: 0, engineName: "Apple Speech")
        }
        if probeSliceURL != nil {
            onStageProgress?("Transcribing full audio (\(winner.detectedLocale))...", 0.78)
            return await transcribeSingleLocale(
                url: url,
                localeIdentifier: winner.detectedLocale,
                activitySamples: activitySamples,
                speakers: speakers
            )
        }
        return winner
    }

    /// Full-file transcription using iOS 26+ `Speech.SpeechAnalyzer` (with `SFSpeechRecognizer` fallback)
    /// and true multi-locale language scoring when `autoDetect == true`.
    public static func transcribeFileAutoDetect(
        url: URL,
        preferredLocales: [String],
        autoDetect: Bool,
        activitySamples: [ActivitySample],
        speakers: [SpeakerProfile]
    ) async -> FileTranscriptionResult {
        let ordered = preferredLocales.isEmpty ? ["en-US", "zh-TW"] : preferredLocales

        if !autoDetect {
            let targetLocale = ordered[0]
            return await transcribeSingleLocale(
                url: url,
                localeIdentifier: targetLocale,
                activitySamples: activitySamples,
                speakers: speakers
            )
        }

        // Fast path: probe the top 2 languages (UI-priority language + English, deduplicated).
        // If audio is > 35s, probe a 24-second slice starting near the first speech activity so
        // language detection finishes in ~1-2s instead of transcribing the full recording multiple times.
        let audioDuration = fileDurationSeconds(url: url)
        let probeSliceURL: URL? = audioDuration > 35.0
            ? createSpeechProbeSlice(from: url, activitySamples: activitySamples, maxDuration: 24.0)
            : nil
        defer {
            if let slice = probeSliceURL {
                try? FileManager.default.removeItem(at: slice)
            }
        }

        let probeURL = probeSliceURL ?? url
        let primaryCandidates = Array(ordered.prefix(2))
        var bestResult: FileTranscriptionResult?

        for loc in primaryCandidates {
            let candidate = await transcribeSingleLocale(
                url: probeURL,
                localeIdentifier: loc,
                activitySamples: probeSliceURL == nil ? activitySamples : [],
                speakers: probeSliceURL == nil ? speakers : []
            )
            if bestResult == nil || candidate.qualityScore > (bestResult?.qualityScore ?? -1) {
                bestResult = candidate
            }
        }

        // If neither of the first 2 candidates scored cleanly (>= 0.70), also check remaining languages (ja/ko/zh)
        if (bestResult?.qualityScore ?? 0) < 0.70, ordered.count > 2 {
            for loc in ordered.dropFirst(2) {
                let candidate = await transcribeSingleLocale(
                    url: probeURL,
                    localeIdentifier: loc,
                    activitySamples: probeSliceURL == nil ? activitySamples : [],
                    speakers: probeSliceURL == nil ? speakers : []
                )
                if bestResult == nil || candidate.qualityScore > (bestResult?.qualityScore ?? -1) {
                    bestResult = candidate
                }
            }
        }

        guard let winner = bestResult else {
            return FileTranscriptionResult(segments: [], detectedLocale: ordered[0], qualityScore: 0, engineName: "Apple Speech")
        }

        // If we probed a shorter slice of a long recording, run the full file once in the winning locale!
        if probeSliceURL != nil {
            return await transcribeSingleLocale(
                url: url,
                localeIdentifier: winner.detectedLocale,
                activitySamples: activitySamples,
                speakers: speakers
            )
        }
        return winner
    }

    private static func transcribeSingleLocale(
        url: URL,
        localeIdentifier: String,
        activitySamples: [ActivitySample],
        speakers: [SpeakerProfile]
    ) async -> FileTranscriptionResult {
        // 1. Prefer iOS 26+ Speech.SpeechAnalyzer (vastly higher accuracy, native long-form, no 60s cap)
        if #available(iOS 26.0, macOS 26.0, *), Speech.SpeechTranscriber.isAvailable {
            if let modern = await runModernFileTranscription(
                url: url,
                localeIdentifier: localeIdentifier,
                activitySamples: activitySamples,
                speakers: speakers
            ), !modern.segments.isEmpty {
                return modern
            }
        }

        // 2. Graceful fallback to chunked legacy SFSpeechRecognizer (handles >60s recordings without truncation)
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
              recognizer.isAvailable else {
            return FileTranscriptionResult(segments: [], detectedLocale: localeIdentifier, qualityScore: 0, engineName: "Apple Speech")
        }

        if recognizer.supportsOnDeviceRecognition {
            let local = await runChunkedLegacyURLRecognition(
                recognizer: recognizer,
                url: url,
                localeIdentifier: localeIdentifier,
                requireOnDevice: true,
                activitySamples: activitySamples,
                speakers: speakers
            )
            if !local.segments.isEmpty {
                return local
            }
        }

        return await runChunkedLegacyURLRecognition(
            recognizer: recognizer,
            url: url,
            localeIdentifier: localeIdentifier,
            requireOnDevice: false,
            activitySamples: activitySamples,
            speakers: speakers
        )
    }

    @available(iOS 26.0, macOS 26.0, *)
    private static func runModernFileTranscription(
        url: URL,
        localeIdentifier: String,
        activitySamples: [ActivitySample],
        speakers: [SpeakerProfile]
    ) async -> FileTranscriptionResult? {
        let requested = Locale(identifier: localeIdentifier)
        guard let resolved = await Speech.SpeechTranscriber.supportedLocale(equivalentTo: requested) else {
            return nil
        }

        let installed = await ensureLocaleAssetInstalled(resolved: resolved, waitForDownload: true)
        guard installed else { return nil }

        let module = Speech.SpeechTranscriber(
            locale: resolved,
            transcriptionOptions: [],
            reportingOptions: [],
            attributeOptions: [.audioTimeRange, .transcriptionConfidence]
        )

        do {
            let audioFile = try AVAudioFile(forReading: url)
            let analyzer = Speech.SpeechAnalyzer(modules: [module])

            let collector = Task { () -> ([TranscriptSegment], [Double]) in
                var built: [TranscriptSegment] = []
                var confs: [Double] = []
                do {
                    for try await result in module.results {
                        guard result.isFinal else { continue }
                        confs.append(contentsOf: Self.extractConfidences(from: result.text))
                        let segs = Self.buildSegments(
                            from: result.text,
                            fallbackRange: result.range,
                            baseTime: 0,
                            localeIdentifier: localeIdentifier,
                            activitySamples: activitySamples,
                            speakers: speakers,
                            defaultSpeakerLabel: speakers.first?.displayName ?? "Speaker A"
                        )
                        built.append(contentsOf: segs)
                    }
                } catch {}
                return (built, confs)
            }

            if let lastTime = try await analyzer.analyzeSequence(from: audioFile) {
                try await analyzer.finalizeAndFinish(through: lastTime)
            } else {
                try await analyzer.finalizeAndFinishThroughEndOfInput()
            }

            let (segments, confs) = await collector.value
            let joined = segments.map(\.text).joined(separator: " ")
            let avgConf = confs.isEmpty ? 0.88 : confs.reduce(0, +) / Double(confs.count)
            let score = SpeechTranscriptScorer.scoreQuality(
                text: joined,
                avgConfidence: avgConf,
                localeIdentifier: localeIdentifier
            )
            return FileTranscriptionResult(
                segments: segments,
                detectedLocale: localeIdentifier,
                qualityScore: score,
                engineName: "SpeechAnalyzer"
            )
        } catch {
            return nil
        }
    }

    // MARK: - AttributedString -> Time-Indexed CC Subtitle Segments (iOS 26+)

    @available(iOS 26.0, macOS 26.0, *)
    nonisolated private static func extractConfidences(from attributed: AttributedString) -> [Double] {
        var confs: [Double] = []
        for run in attributed.runs {
            if let c = run.transcriptionConfidence, c > 0 {
                confs.append(c)
            }
        }
        return confs
    }

    @available(iOS 26.0, macOS 26.0, *)
    nonisolated private static func buildSegments(
        from attributed: AttributedString,
        fallbackRange: CMTimeRange,
        baseTime: Double,
        localeIdentifier: String,
        activitySamples: [ActivitySample],
        speakers: [SpeakerProfile],
        defaultSpeakerLabel: String
    ) -> [TranscriptSegment] {
        struct TimedPiece {
            let text: String
            let start: Double
            let end: Double
            let confidence: Double
        }

        let fallbackStart = fallbackRange.start.isNumeric ? CMTimeGetSeconds(fallbackRange.start) : 0
        let fallbackEnd = fallbackRange.end.isNumeric ? CMTimeGetSeconds(fallbackRange.end) : (fallbackStart + 1.5)

        var pieces: [TimedPiece] = []
        for run in attributed.runs {
            let slice = String(attributed[run.range].characters)
            guard !slice.isEmpty else { continue }
            let tr = run.audioTimeRange
            let s = (tr?.start.isNumeric == true) ? CMTimeGetSeconds(tr!.start) : fallbackStart
            let e = (tr?.end.isNumeric == true) ? CMTimeGetSeconds(tr!.end) : fallbackEnd
            let conf = run.transcriptionConfidence ?? 0.90
            pieces.append(TimedPiece(text: slice, start: s, end: max(s, e), confidence: conf))
        }

        if pieces.isEmpty {
            let text = SpeechTranscriptScorer.normalizeText(String(attributed.characters), localeIdentifier: localeIdentifier)
            guard !text.isEmpty else { return [] }
            return [makeSegment(
                start: baseTime + fallbackStart,
                end: baseTime + max(fallbackStart + 0.8, fallbackEnd),
                text: text,
                confidence: 0.90,
                activitySamples: activitySamples,
                speakers: speakers,
                defaultSpeakerLabel: defaultSpeakerLabel
            )]
        }

        // Split long utterances cleanly into CC-subtitle-sized sentences using exact run timestamps & punctuation
        var built: [TranscriptSegment] = []
        var chunk: [TimedPiece] = []

        func flushChunk() {
            guard !chunk.isEmpty else { return }
            let raw = chunk.map(\.text).joined()
            let cleaned = SpeechTranscriptScorer.normalizeText(raw, localeIdentifier: localeIdentifier)
            guard !cleaned.isEmpty else {
                chunk = []
                return
            }
            let start = baseTime + (chunk.first?.start ?? fallbackStart)
            let end = baseTime + max((chunk.first?.start ?? fallbackStart) + 0.8, chunk.last?.end ?? fallbackEnd)
            let validConfs = chunk.map(\.confidence).filter { $0 > 0 }
            let avgConf = validConfs.isEmpty ? 0.90 : ((validConfs.reduce(0, +) / Double(validConfs.count)) * 100).rounded() / 100
            built.append(makeSegment(
                start: start,
                end: end,
                text: cleaned,
                confidence: avgConf,
                activitySamples: activitySamples,
                speakers: speakers,
                defaultSpeakerLabel: defaultSpeakerLabel
            ))
            chunk = []
        }

        for piece in pieces {
            if let prev = chunk.last {
                let gap = piece.start - prev.end
                let elapsed = piece.start - (chunk.first?.start ?? piece.start)
                let prevTrimmed = prev.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let endsSentence = prevTrimmed.last.map { ".?!。？！".contains($0) } ?? false
                let endsClause = prevTrimmed.last.map { ",，;；".contains($0) } ?? false

                if gap >= 0.55 || (endsSentence && elapsed >= 0.6) || (endsClause && elapsed >= 4.0) || elapsed >= 6.5 {
                    flushChunk()
                }
            }
            chunk.append(piece)
        }
        flushChunk()

        return built
    }

    nonisolated private static func makeSegment(
        start: Double,
        end: Double,
        text: String,
        confidence: Double,
        activitySamples: [ActivitySample],
        speakers: [SpeakerProfile],
        defaultSpeakerLabel: String
    ) -> TranscriptSegment {
        let matchedSpeakerId = activitySamples.first(where: { $0.time >= start && $0.speakerId != nil })?.speakerId
            ?? speakers.first?.id
        let spk = speakers.first(where: { $0.id == matchedSpeakerId })
        return TranscriptSegment(
            startTime: max(0, start),
            endTime: max(max(0, start) + 0.8, end),
            text: text,
            confidence: confidence,
            speakerId: spk?.id,
            speakerLabel: spk?.displayName ?? defaultSpeakerLabel,
            voiceEstimate: spk?.voiceEstimate,
            pitchHz: spk?.averagePitchHz,
            kind: .speech
        )
    }

    // MARK: - Audio Probe Slicer for Fast Auto-Language Detection on Long Recordings

    private static func fileDurationSeconds(url: URL) -> Double {
        guard let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate > 0 else { return 0 }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    private static func createSpeechProbeSlice(
        from url: URL,
        activitySamples: [ActivitySample],
        maxDuration: Double
    ) -> URL? {
        guard let src = try? AVAudioFile(forReading: url) else { return nil }
        let sr = src.processingFormat.sampleRate
        guard sr > 0 else { return nil }

        // Start near the first detected speech burst so leading silence doesn't waste probe time
        let firstSpeechSec = activitySamples.first(where: { $0.kind == .speech })?.time ?? 0
        let startSec = max(0, firstSpeechSec - 0.5)
        let startFrame = min(src.length, AVAudioFramePosition(startSec * sr))
        let maxFrames = AVAudioFramePosition(maxDuration * sr)
        let framesToCopy = min(maxFrames, src.length - startFrame)
        guard framesToCopy > AVAudioFramePosition(sr * 1.0) else { return nil }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("revox-probe-\(UUID().uuidString).caf")
        guard let dst = try? AVAudioFile(forWriting: tempURL, settings: src.processingFormat.settings) else {
            return nil
        }

        src.framePosition = startFrame
        let chunkFrames: AVAudioFrameCount = 8192
        var remaining = framesToCopy
        while remaining > 0 {
            let count = AVAudioFrameCount(min(AVAudioFramePosition(chunkFrames), remaining))
            guard let buf = AVAudioPCMBuffer(pcmFormat: src.processingFormat, frameCapacity: count) else { break }
            do {
                try src.read(into: buf, frameCount: count)
                if buf.frameLength == 0 { break }
                try dst.write(from: buf)
                remaining -= AVAudioFramePosition(buf.frameLength)
            } catch {
                try? FileManager.default.removeItem(at: tempURL)
                return nil
            }
        }
        return tempURL
    }

    // MARK: - Legacy SFSpeechRecognizer File Recognition Fallback (Chunked for >50s files)

    private static func runChunkedLegacyURLRecognition(
        recognizer: SFSpeechRecognizer,
        url: URL,
        localeIdentifier: String,
        requireOnDevice: Bool,
        activitySamples: [ActivitySample],
        speakers: [SpeakerProfile]
    ) async -> FileTranscriptionResult {
        let totalDuration = fileDurationSeconds(url: url)
        if totalDuration <= 50.0 {
            return await runLegacyURLRecognition(
                recognizer: recognizer,
                url: url,
                timeOffset: 0,
                localeIdentifier: localeIdentifier,
                requireOnDevice: requireOnDevice,
                activitySamples: activitySamples,
                speakers: speakers
            )
        }

        // Legacy SFSpeechURLRecognitionRequest caps/truncates near ~60s on iOS; slice into 45s windows cleanly.
        let chunkLen = 45.0
        var offset = 0.0
        var allSegments: [TranscriptSegment] = []
        var confSum = 0.0
        var confCount = 0

        while offset < totalDuration - 0.5 {
            guard let sliceURL = extractAudioWindow(from: url, startSeconds: offset, durationSeconds: chunkLen) else {
                break
            }
            defer { try? FileManager.default.removeItem(at: sliceURL) }
            let part = await runLegacyURLRecognition(
                recognizer: recognizer,
                url: sliceURL,
                timeOffset: offset,
                localeIdentifier: localeIdentifier,
                requireOnDevice: requireOnDevice,
                activitySamples: activitySamples,
                speakers: speakers
            )
            allSegments.append(contentsOf: part.segments)
            for s in part.segments {
                confSum += s.confidence
                confCount += 1
            }
            offset += chunkLen
        }

        let fullText = allSegments.map(\.text).joined(separator: " ")
        let avgConf = confCount == 0 ? 0.0 : confSum / Double(confCount)
        let score = SpeechTranscriptScorer.scoreQuality(
            text: fullText,
            avgConfidence: avgConf,
            localeIdentifier: localeIdentifier
        )
        return FileTranscriptionResult(
            segments: allSegments,
            detectedLocale: localeIdentifier,
            qualityScore: score,
            engineName: "Apple Speech"
        )
    }

    private static func extractAudioWindow(from url: URL, startSeconds: Double, durationSeconds: Double) -> URL? {
        guard let src = try? AVAudioFile(forReading: url) else { return nil }
        let sr = src.processingFormat.sampleRate
        guard sr > 0 else { return nil }
        let startFrame = min(src.length, AVAudioFramePosition(max(0, startSeconds) * sr))
        let framesToCopy = min(AVAudioFramePosition(durationSeconds * sr), src.length - startFrame)
        guard framesToCopy > AVAudioFramePosition(sr * 0.5) else { return nil }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("revox-win-\(UUID().uuidString).caf")
        guard let dst = try? AVAudioFile(forWriting: tempURL, settings: src.processingFormat.settings) else { return nil }

        src.framePosition = startFrame
        var remaining = framesToCopy
        let chunkFrames: AVAudioFrameCount = 8192
        while remaining > 0 {
            let count = AVAudioFrameCount(min(AVAudioFramePosition(chunkFrames), remaining))
            guard let buf = AVAudioPCMBuffer(pcmFormat: src.processingFormat, frameCapacity: count) else { break }
            do {
                try src.read(into: buf, frameCount: count)
                if buf.frameLength == 0 { break }
                try dst.write(from: buf)
                remaining -= AVAudioFramePosition(buf.frameLength)
            } catch {
                try? FileManager.default.removeItem(at: tempURL)
                return nil
            }
        }
        return tempURL
    }

    private static func runLegacyURLRecognition(
        recognizer: SFSpeechRecognizer,
        url: URL,
        timeOffset: Double = 0,
        localeIdentifier: String,
        requireOnDevice: Bool,
        activitySamples: [ActivitySample],
        speakers: [SpeakerProfile]
    ) async -> FileTranscriptionResult {
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.requiresOnDeviceRecognition = requireOnDevice

        return await withCheckedContinuation { continuation in
            var resumed = false
            recognizer.recognitionTask(with: request) { result, error in
                guard !resumed else { return }
                if let result, result.isFinal {
                    resumed = true
                    let words = result.bestTranscription.segments
                    if words.isEmpty {
                        let fallback = SpeechTranscriptScorer.normalizeText(
                            result.bestTranscription.formattedString,
                            localeIdentifier: localeIdentifier
                        )
                        if fallback.isEmpty {
                            continuation.resume(returning: FileTranscriptionResult(
                                segments: [],
                                detectedLocale: localeIdentifier,
                                qualityScore: 0,
                                engineName: "Apple Speech"
                            ))
                        } else {
                            let seg = makeSegment(
                                start: timeOffset,
                                end: timeOffset + max(1.0, activitySamples.last?.time ?? 5.0),
                                text: fallback,
                                confidence: 0.85,
                                activitySamples: activitySamples,
                                speakers: speakers,
                                defaultSpeakerLabel: "Speaker A"
                            )
                            let score = SpeechTranscriptScorer.scoreQuality(
                                text: fallback,
                                avgConfidence: 0.85,
                                localeIdentifier: localeIdentifier
                            )
                            continuation.resume(returning: FileTranscriptionResult(
                                segments: [seg],
                                detectedLocale: localeIdentifier,
                                qualityScore: score,
                                engineName: "Apple Speech"
                            ))
                        }
                        return
                    }

                    var built: [TranscriptSegment] = []
                    var chunk: [SFTranscriptionSegment] = []

                    func flush() {
                        guard !chunk.isEmpty else { return }
                        let start = timeOffset + chunk[0].timestamp
                        let end = timeOffset + (chunk.last.map { $0.timestamp + $0.duration } ?? (chunk[0].timestamp + 1.0))
                        let text = SpeechTranscriptScorer.normalizeText(
                            joinSegments(chunk, localeIdentifier: localeIdentifier),
                            localeIdentifier: localeIdentifier
                        )
                        guard !text.isEmpty else {
                            chunk = []
                            return
                        }
                        built.append(makeSegment(
                            start: start,
                            end: max(start + 0.8, end),
                            text: text,
                            confidence: averageConfidence(chunk),
                            activitySamples: activitySamples,
                            speakers: speakers,
                            defaultSpeakerLabel: "Speaker A"
                        ))
                        chunk = []
                    }

                    for w in words {
                        if let prev = chunk.last {
                            let gap = w.timestamp - (prev.timestamp + prev.duration)
                            let elapsed = w.timestamp - chunk[0].timestamp
                            let prevEndsSentence = prev.substring.last.map { ".?!。？！".contains($0) } ?? false
                            if gap >= 0.75 || (prevEndsSentence && elapsed >= 1.2) || elapsed >= 7.5 {
                                flush()
                            }
                        }
                        chunk.append(w)
                    }
                    flush()

                    let fullText = built.map(\.text).joined(separator: " ")
                    let avgConf = averageConfidence(words)
                    let score = SpeechTranscriptScorer.scoreQuality(
                        text: fullText,
                        avgConfidence: avgConf,
                        localeIdentifier: localeIdentifier
                    )
                    continuation.resume(returning: FileTranscriptionResult(
                        segments: built,
                        detectedLocale: localeIdentifier,
                        qualityScore: score,
                        engineName: "Apple Speech"
                    ))
                } else if error != nil {
                    resumed = true
                    continuation.resume(returning: FileTranscriptionResult(
                        segments: [],
                        detectedLocale: localeIdentifier,
                        qualityScore: 0,
                        engineName: "Apple Speech"
                    ))
                }
            }
        }
    }

    nonisolated private static func joinSegments(_ segments: [SFTranscriptionSegment], localeIdentifier: String) -> String {
        let isCJK = localeIdentifier.lowercased().hasPrefix("zh") || localeIdentifier.lowercased().hasPrefix("ja")
        var out = ""
        for seg in segments {
            let piece = seg.substring.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !piece.isEmpty else { continue }
            if out.isEmpty {
                out = piece
            } else if isCJK || piece.first.map({ ",.?!;:。，？！；：".contains($0) }) == true {
                out += piece
            } else {
                out += " " + piece
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func averageConfidence(_ segments: [SFTranscriptionSegment]) -> Double {
        let valid = segments.map { Double($0.confidence) }.filter { $0 > 0 }
        guard !valid.isEmpty else { return 0.90 }
        return (valid.reduce(0, +) / Double(valid.count) * 100).rounded() / 100
    }
}

// MARK: - Thread-Safe Audio Format Bridge for iOS 26+ SpeechAnalyzer Streaming

/// Converts CoreAudio tap PCM buffers (e.g. 48kHz mono/stereo Float32) synchronously on the audio
/// thread into `SpeechAnalyzer`'s optimal PCM format and buffers early frames during async startup.
private final class AudioStreamBridge: @unchecked Sendable {
    private struct State {
        var targetFormat: AVAudioFormat?
        var converter: AVAudioConverter?
        var sourceFormat: AVAudioFormat?
        var onBuffer: ((AVAudioPCMBuffer) -> Void)?
        var onFinish: (() -> Void)?
        var prebuffer: [AVAudioPCMBuffer] = []
        var finished: Bool = false
    }

    private let lock = OSAllocatedUnfairLock<State>(initialState: State())

    func activate(
        targetFormat: AVAudioFormat,
        onBuffer: @escaping (AVAudioPCMBuffer) -> Void,
        onFinish: @escaping () -> Void
    ) {
        let buffered: [AVAudioPCMBuffer] = lock.withLock { st in
            guard !st.finished else { return [] }
            st.targetFormat = targetFormat
            st.onBuffer = onBuffer
            st.onFinish = onFinish
            let pending = st.prebuffer
            st.prebuffer.removeAll(keepingCapacity: false)
            return pending
        }
        for buf in buffered {
            append(buf)
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }
        lock.withLock { st in
            guard !st.finished else { return }

            guard let targetFormat = st.targetFormat, let onBuffer = st.onBuffer else {
                // Copy up to ~1.5s of audio while SpeechAnalyzer initializes asynchronously
                if st.prebuffer.count < 64, let copy = Self.copyBuffer(buffer) {
                    st.prebuffer.append(copy)
                }
                return
            }

            if buffer.format == targetFormat {
                if let copy = Self.copyBuffer(buffer) {
                    onBuffer(copy)
                }
                return
            }

            if st.converter == nil || st.sourceFormat != buffer.format {
                st.sourceFormat = buffer.format
                st.converter = AVAudioConverter(from: buffer.format, to: targetFormat)
            }
            guard let converter = st.converter else { return }

            let ratio = targetFormat.sampleRate / max(1.0, buffer.format.sampleRate)
            let outCapacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio)) + 64
            guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else { return }

            var provided = false
            var convError: NSError?
            let status = converter.convert(to: converted, error: &convError) { _, outStatus in
                if provided {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                provided = true
                outStatus.pointee = .haveData
                return buffer
            }

            if (status == .haveData || status == .inputRanDry), converted.frameLength > 0 {
                onBuffer(converted)
            }
        }
    }

    func finish() {
        let finishHandler: (() -> Void)? = lock.withLock { st in
            guard !st.finished else { return nil }
            st.finished = true
            st.prebuffer.removeAll(keepingCapacity: false)
            let handler = st.onFinish
            st.onBuffer = nil
            st.onFinish = nil
            return handler
        }
        finishHandler?()
    }

    func drainPrebufferAndFinish() -> [AVAudioPCMBuffer] {
        let (drained, finishHandler): ([AVAudioPCMBuffer], (() -> Void)?) = lock.withLock { st in
            st.finished = true
            let pending = st.prebuffer
            st.prebuffer.removeAll(keepingCapacity: false)
            let handler = st.onFinish
            st.onBuffer = nil
            st.onFinish = nil
            return (pending, handler)
        }
        finishHandler?()
        return drained
    }

    private static func copyBuffer(_ source: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: source.frameLength) else {
            return nil
        }
        copy.frameLength = source.frameLength
        let frames = Int(source.frameLength)
        let channels = Int(source.format.channelCount)
        if let srcFloat = source.floatChannelData, let dstFloat = copy.floatChannelData {
            for ch in 0..<channels {
                dstFloat[ch].update(from: srcFloat[ch], count: frames)
            }
            return copy
        }
        if let srcInt16 = source.int16ChannelData, let dstInt16 = copy.int16ChannelData {
            for ch in 0..<channels {
                dstInt16[ch].update(from: srcInt16[ch], count: frames)
            }
            return copy
        }
        return nil
    }
}
