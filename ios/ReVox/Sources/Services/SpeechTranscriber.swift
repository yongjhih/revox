import AVFoundation
import Foundation
import os
import Speech

@MainActor
public final class SpeechTranscriber: ObservableObject {
    @Published public private(set) var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = SFSpeechRecognizer.authorizationStatus()
    @Published public private(set) var supportsOnDevice: Bool = false
    @Published public private(set) var livePartialText: String = ""
    @Published public private(set) var localeIdentifier: String = "zh-TW"

    private var recognizer: SFSpeechRecognizer?
    /// Lock-protected active request so `append(buffer:)` feeds CoreAudio PCM synchronously on the audio thread
    /// BEFORE CoreAudio reuses the buffer (preventing buffer-overwrite corruption).
    private let activeRequestLock = OSAllocatedUnfairLock<SFSpeechAudioBufferRecognitionRequest?>(initialState: nil)
    private var task: SFSpeechRecognitionTask?
    private var isRunning: Bool = false
    private var allowOnDevice: Bool = true
    private var sessionBaseTime: Double = 0
    private var committedSegmentCount: Int = 0
    private var rotationTimer: Timer?
    private var currentTaskToken: UUID = UUID()

    public var onSegmentCommitted: ((TranscriptSegment) -> Void)?

    public init(localeIdentifier: String = "zh-TW") {
        self.localeIdentifier = localeIdentifier
        configureRecognizer(localeIdentifier: localeIdentifier)
    }

    public func configureRecognizer(localeIdentifier: String) {
        self.localeIdentifier = localeIdentifier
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
        stop()
        guard authorizationStatus == .authorized, let recognizer, recognizer.isAvailable else {
            return
        }
        isRunning = true
        sessionBaseTime = startTime
        allowOnDevice = recognizer.supportsOnDeviceRecognition
        startRecognitionTask(baseTime: startTime)
    }

    private func startRecognitionTask(baseTime: Double) {
        guard isRunning, let recognizer, recognizer.isAvailable else { return }

        // Cleanly end any previous task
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

        let token = UUID()
        self.currentTaskToken = token
        self.sessionBaseTime = baseTime
        self.committedSegmentCount = 0
        self.livePartialText = ""
        activeRequestLock.withLock { $0 = req }

        // Rotate recognition task every 50s (Apple SFSpeechRecognizer hard-caps single requests near ~60s)
        rotationTimer?.invalidate()
        rotationTimer = Timer.scheduledTimer(withTimeInterval: 50.0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning, self.currentTaskToken == token else { return }
                let nextBase = self.sessionBaseTime + 50.0
                self.flushCurrentPartialIfNeeded(endTime: nextBase)
                self.startRecognitionTask(baseTime: nextBase)
            }
        }

        self.task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, self.currentTaskToken == token else { return }

                if let result {
                    self.processRecognitionResult(result)
                }

                if let error {
                    // If on-device model failed or wasn't downloaded yet, seamlessly retry with standard Speech service
                    if self.isRunning && self.allowOnDevice {
                        self.allowOnDevice = false
                        self.startRecognitionTask(baseTime: self.sessionBaseTime)
                        return
                    }
                    // Otherwise if still recording (e.g. Apple's 60s timeout or silence timeout), roll over seamlessly
                    if self.isRunning {
                        let elapsedInTask = (result?.bestTranscription.segments.last.map { $0.timestamp + $0.duration }) ?? 2.0
                        let nextBase = self.sessionBaseTime + max(1.0, elapsedInTask)
                        self.flushCurrentPartialIfNeeded(endTime: nextBase)
                        let nsErr = error as NSError
                        // Avoid tight spin loop on fatal permission errors
                        if nsErr.code != 1700 {
                            self.startRecognitionTask(baseTime: nextBase)
                        }
                    }
                }
            }
        }
    }

    private func processRecognitionResult(_ result: SFSpeechRecognitionResult) {
        let transcription = result.bestTranscription
        let segments = transcription.segments

        // Build clean committed sentences ONLY on real pauses (>= 1.2s) or sentence punctuation,
        // never slicing mid-word by raw character count.
        if segments.count > committedSegmentCount {
            let uncommitted = Array(segments[committedSegmentCount...])
            let fullFormatted = transcription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)

            if result.isFinal {
                let text = Self.joinSegments(uncommitted, localeIdentifier: localeIdentifier)
                let finalText = committedSegmentCount == 0 && !fullFormatted.isEmpty ? fullFormatted : text
                if !finalText.isEmpty {
                    let start = sessionBaseTime + (uncommitted.first?.timestamp ?? 0)
                    let end = sessionBaseTime + (uncommitted.last.map { $0.timestamp + $0.duration } ?? (start - sessionBaseTime + 1.5))
                    let avgConf = Self.averageConfidence(uncommitted)
                    onSegmentCommitted?(TranscriptSegment(
                        startTime: start,
                        endTime: max(start + 0.8, end),
                        text: finalText,
                        confidence: avgConf,
                        speakerLabel: "On-Device Speech",
                        kind: .speech
                    ))
                }
                committedSegmentCount = segments.count
                livePartialText = ""
                return
            }

            // Look for a stable earlier sentence boundary (leaving at least 2 trailing words unfinalized so Apple can refine them)
            if uncommitted.count >= 4 {
                var splitOffset: Int? = nil
                let searchLimit = uncommitted.count - 2
                for i in 0..<searchLimit {
                    let cur = uncommitted[i]
                    let next = uncommitted[i + 1]
                    let gap = next.timestamp - (cur.timestamp + cur.duration)
                    let endsSentence = cur.substring.last.map { ".?!。？！".contains($0) } ?? false
                    if gap >= 1.25 || (endsSentence && i >= 2) || (cur.timestamp - uncommitted[0].timestamp >= 12.0 && gap >= 0.35) {
                        splitOffset = i
                    }
                }

                if let split = splitOffset {
                    let toCommit = Array(uncommitted[0...split])
                    let committedText = Self.joinSegments(toCommit, localeIdentifier: localeIdentifier)
                    if !committedText.isEmpty {
                        let start = sessionBaseTime + toCommit[0].timestamp
                        let end = sessionBaseTime + (toCommit.last.map { $0.timestamp + $0.duration } ?? (toCommit[0].timestamp + 1.0))
                        onSegmentCommitted?(TranscriptSegment(
                            startTime: start,
                            endTime: max(start + 0.8, end),
                            text: committedText,
                            confidence: Self.averageConfidence(toCommit),
                            speakerLabel: "On-Device Speech",
                            kind: .speech
                        ))
                    }
                    committedSegmentCount += (split + 1)
                }
            }

            let remaining = committedSegmentCount < segments.count ? Array(segments[committedSegmentCount...]) : []
            if committedSegmentCount == 0 && !fullFormatted.isEmpty {
                livePartialText = fullFormatted
            } else {
                livePartialText = Self.joinSegments(remaining, localeIdentifier: localeIdentifier)
            }
        } else if !result.bestTranscription.formattedString.isEmpty && committedSegmentCount == 0 {
            livePartialText = result.bestTranscription.formattedString
        }
    }

    private func flushCurrentPartialIfNeeded(endTime: Double) {
        let pending = livePartialText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pending.isEmpty else { return }
        onSegmentCommitted?(TranscriptSegment(
            startTime: max(0, endTime - 4.0),
            endTime: max(1.0, endTime),
            text: pending,
            confidence: 0.88,
            speakerLabel: "On-Device Speech",
            kind: .speech
        ))
        livePartialText = ""
    }

    /// Synchronous, thread-safe PCM delivery directly on the CoreAudio tap thread.
    nonisolated public func append(buffer: AVAudioPCMBuffer) {
        activeRequestLock.withLock { req in
            req?.append(buffer)
        }
    }

    public func stop() {
        isRunning = false
        rotationTimer?.invalidate()
        rotationTimer = nil
        currentTaskToken = UUID()
        activeRequestLock.withLock { req in
            req?.endAudio()
            req = nil
        }
        task?.cancel()
        task = nil
    }

    // MARK: - High-Accuracy Full-File Offline Transcription (Re-Transcribe & Call Import)

    public static func transcribeFile(
        url: URL,
        localeIdentifier: String,
        activitySamples: [ActivitySample],
        speakers: [SpeakerProfile]
    ) async -> [TranscriptSegment] {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
              recognizer.isAvailable else {
            return []
        }

        // First try on-device if supported; if empty/error, retry once with Apple server-assisted recognition
        if recognizer.supportsOnDeviceRecognition {
            let localResult = await runURLRecognition(
                recognizer: recognizer,
                url: url,
                localeIdentifier: localeIdentifier,
                requireOnDevice: true,
                activitySamples: activitySamples,
                speakers: speakers
            )
            if !localResult.isEmpty {
                return localResult
            }
        }

        return await runURLRecognition(
            recognizer: recognizer,
            url: url,
            localeIdentifier: localeIdentifier,
            requireOnDevice: false,
            activitySamples: activitySamples,
            speakers: speakers
        )
    }

    private static func runURLRecognition(
        recognizer: SFSpeechRecognizer,
        url: URL,
        localeIdentifier: String,
        requireOnDevice: Bool,
        activitySamples: [ActivitySample],
        speakers: [SpeakerProfile]
    ) async -> [TranscriptSegment] {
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
                        let fallback = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                        if fallback.isEmpty {
                            continuation.resume(returning: [])
                        } else {
                            let spk = speakers.first
                            continuation.resume(returning: [
                                TranscriptSegment(
                                    startTime: 0,
                                    endTime: max(1.0, activitySamples.last?.time ?? 5.0),
                                    text: fallback,
                                    confidence: 0.9,
                                    speakerId: spk?.id,
                                    speakerLabel: spk?.displayName ?? "Speaker A",
                                    voiceEstimate: spk?.voiceEstimate,
                                    pitchHz: spk?.averagePitchHz,
                                    kind: .speech
                                )
                            ])
                        }
                        return
                    }

                    var built: [TranscriptSegment] = []
                    var chunk: [SFTranscriptionSegment] = []

                    func flush() {
                        guard !chunk.isEmpty else { return }
                        let start = chunk[0].timestamp
                        let end = chunk.last.map { $0.timestamp + $0.duration } ?? (start + 1.0)
                        let text = joinSegments(chunk, localeIdentifier: localeIdentifier)
                        guard !text.isEmpty else { return }
                        let matchedSpeakerId = activitySamples.first(where: { $0.time >= start && $0.speakerId != nil })?.speakerId ?? speakers.first?.id
                        let spk = speakers.first(where: { $0.id == matchedSpeakerId })
                        built.append(TranscriptSegment(
                            startTime: start,
                            endTime: max(start + 0.8, end),
                            text: text,
                            confidence: averageConfidence(chunk),
                            speakerId: spk?.id,
                            speakerLabel: spk?.displayName ?? "Speaker A",
                            voiceEstimate: spk?.voiceEstimate,
                            pitchHz: spk?.averagePitchHz,
                            kind: .speech
                        ))
                        chunk = []
                    }

                    for w in words {
                        if let prev = chunk.last {
                            let gap = w.timestamp - (prev.timestamp + prev.duration)
                            let elapsed = w.timestamp - chunk[0].timestamp
                            let prevEndsSentence = prev.substring.last.map { ".?!。？！".contains($0) } ?? false
                            if gap >= 1.2 || (prevEndsSentence && elapsed >= 3.5) || elapsed >= 11.0 {
                                flush()
                            }
                        }
                        chunk.append(w)
                    }
                    flush()
                    continuation.resume(returning: built)
                } else if error != nil {
                    resumed = true
                    continuation.resume(returning: [])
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
        guard !valid.isEmpty else { return 0.92 }
        return (valid.reduce(0, +) / Double(valid.count) * 100).rounded() / 100
    }
}
