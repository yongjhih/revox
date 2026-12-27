import AVFoundation
import CallKit
import Foundation
import Speech

/// Observes live cellular/VoIP phone call states via Apple CallKit (`CXCallObserver`).
/// Enables call-aware pause/auto-resume and guides users to Apple-compliant call recording import.
@MainActor
public final class CallMonitorService: NSObject, ObservableObject, CXCallObserverDelegate {
    @Published public private(set) var isOnActiveCall: Bool = false
    @Published public private(set) var callStatusLabel: String = "No active call"
    @Published public private(set) var lastCallEndedAt: Date?

    private let callObserver = CXCallObserver()
    public var onCallStateChanged: ((Bool) -> Void)?

    public override init() {
        super.init()
        callObserver.setDelegate(self, queue: nil)
        refreshCurrentCalls()
    }

    private func refreshCurrentCalls() {
        let calls = callObserver.calls
        let active = calls.contains { !$0.hasEnded }
        isOnActiveCall = active
        if active {
            if calls.contains(where: { $0.hasConnected }) {
                callStatusLabel = "Phone call in progress"
            } else {
                callStatusLabel = "Incoming / dialing call"
            }
        } else {
            callStatusLabel = "No active call"
        }
    }

    nonisolated public func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        Task { @MainActor in
            let wasActive = self.isOnActiveCall
            self.refreshCurrentCalls()
            if wasActive && !self.isOnActiveCall {
                self.lastCallEndedAt = Date()
            }
            self.onCallStateChanged?(self.isOnActiveCall)
        }
    }
}

/// Decodes real imported call audio files (`.m4a` from iOS 18+ Phone Call Recording / Notes / Voice Memos,
/// `.wav`, `.mp3`, `.caf`) into real acoustic activity timelines, Speaker A/B diarization, and on-device transcripts.
public enum CallAudioAnalyzer {
    public struct AnalysisOutput: Sendable {
        public let duration: Double
        public let activitySamples: [ActivitySample]
        public let speakers: [SpeakerProfile]
    }

    /// Analyze a mono float PCM array into a real visual activity timeline + VoiceDiarizer speakers.
    /// Pure Foundation math so it can be unit-tested on both macOS and Linux.
    public static func analyzeMonoPCM(
        samples: [Float],
        sampleRate: Double,
        bucketCount: Int = 140
    ) -> AnalysisOutput {
        guard !samples.isEmpty, sampleRate >= 8000 else {
            return AnalysisOutput(duration: 0, activitySamples: [], speakers: [])
        }

        let totalSamples = samples.count
        let duration = Double(totalSamples) / sampleRate
        let buckets = max(20, min(bucketCount, totalSamples / 64))
        let chunkSize = max(1, totalSamples / buckets)

        // First pass: estimate adaptive noise floor from lower-energy buckets
        var bucketMetrics: [(time: Double, rmsDb: Double, peakDb: Double, zcr: Double, sliceStart: Int, sliceLen: Int)] = []
        bucketMetrics.reserveCapacity(buckets)

        for b in 0..<buckets {
            let start = b * chunkSize
            let end = min(totalSamples, start + chunkSize)
            let len = end - start
            guard len > 0 else { continue }

            var sumSq: Double = 0
            var peak: Float = 0
            var zc = 0
            var prev = samples[start]
            for i in start..<end {
                let v = samples[i]
                let a = abs(v)
                if a > peak { peak = a }
                sumSq += Double(v * v)
                if (v >= 0 && prev < 0) || (v < 0 && prev >= 0) { zc += 1 }
                prev = v
            }
            let rms = sqrt(sumSq / Double(len))
            let rmsDb = max(-60.0, 20.0 * log10(max(rms, 1e-6)))
            let peakDb = max(-60.0, 20.0 * log10(max(Double(peak), 1e-6)))
            let zcr = Double(zc) / Double(len)
            let time = (Double(start) / sampleRate)
            bucketMetrics.append((time, rmsDb, peakDb, zcr, start, len))
        }

        let sortedRms = bucketMetrics.map(\.rmsDb).sorted()
        let floorIdx = min(sortedRms.count - 1, max(0, Int(Double(sortedRms.count) * 0.2)))
        let noiseFloorDb = sortedRms.isEmpty ? -52.0 : min(-32.0, sortedRms[floorIdx])

        let diarizer = VoiceDiarizer()
        let bucketDuration = duration / Double(max(1, bucketMetrics.count))
        var activitySamples: [ActivitySample] = []
        activitySamples.reserveCapacity(bucketMetrics.count)

        for (idx, m) in bucketMetrics.enumerated() {
            let snr = m.rmsDb - noiseFloorDb
            let level = min(max((m.rmsDb + 60.0) / 54.0, 0.05), 1.0)
            let kind: ActivityKind
            if snr > 12.0 && m.zcr >= 0.01 && m.zcr <= 0.35 {
                kind = .speech
            } else if snr > 6.5 || (m.peakDb - m.rmsDb > 11.0 && snr > 4.5) {
                kind = .ambientMotion
            } else {
                kind = .quiet
            }

            var speakerId: String? = nil
            if kind == .speech {
                let sliceEnd = min(totalSamples, m.sliceStart + min(m.sliceLen, 2048))
                let frame = Array(samples[m.sliceStart..<sliceEnd])
                if let pitch = VoiceDiarizer.estimatePitchHz(samples: frame, sampleRate: sampleRate) {
                    let spk = diarizer.observe(.init(pitchHz: pitch, brightness: m.zcr, duration: bucketDuration))
                    speakerId = spk.id
                }
            }

            activitySamples.append(ActivitySample(
                id: idx,
                time: (m.time * 100).rounded() / 100,
                rmsDb: (m.rmsDb * 10).rounded() / 10,
                peakDb: (m.peakDb * 10).rounded() / 10,
                level: (level * 1000).rounded() / 1000,
                kind: kind,
                speakerId: speakerId
            ))
        }

        return AnalysisOutput(
            duration: (duration * 10).rounded() / 10,
            activitySamples: activitySamples,
            speakers: diarizer.currentSpeakers()
        )
    }

    /// Reads an audio file URL (e.g. `.m4a` from iOS Phone Call Recording / Notes / Voice Memos),
    /// copies it into ReVox storage, analyzes its real PCM waveform & speakers, and runs offline Apple Speech transcription.
    @MainActor
    public static func importCallAudioFile(
        from sourceURL: URL,
        destinationDir: URL,
        title: String?,
        localeIdentifier: String = "zh-TW",
        lockWithPasskey: Bool = true
    ) async throws -> RecordingSession {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }

        try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        let ext = sourceURL.pathExtension.isEmpty ? "m4a" : sourceURL.pathExtension
        let savedName = "call-\(Int(Date().timeIntervalSince1970)).\(ext)"
        let localURL = destinationDir.appendingPathComponent(savedName)
        if FileManager.default.fileExists(atPath: localURL.path) {
            try FileManager.default.removeItem(at: localURL)
        }
        try FileManager.default.copyItem(at: sourceURL, to: localURL)

        let audioFile = try AVAudioFile(forReading: localURL)
        let format = audioFile.processingFormat
        let frameCount = AVAudioFrameCount(min(audioFile.length, AVAudioFramePosition(format.sampleRate * 3600)))
        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw NSError(domain: "ReVoxCallImport", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unable to allocate audio buffer."])
        }
        try audioFile.read(into: pcmBuffer)

        let count = Int(pcmBuffer.frameLength)
        var mono = [Float](repeating: 0, count: count)
        if let ch0 = pcmBuffer.floatChannelData?[0] {
            for i in 0..<count { mono[i] = ch0[i] }
        }

        let analysis = analyzeMonoPCM(samples: mono, sampleRate: format.sampleRate)
        let transcript = await transcribeFileIfAuthorized(
            fileURL: localURL,
            localeIdentifier: localeIdentifier,
            samples: analysis.activitySamples,
            speakers: analysis.speakers
        )

        let fallbackTitle = sourceURL.deletingPathExtension().lastPathComponent
        let finalTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? (fallbackTitle.isEmpty ? "Phone Call Recording" : fallbackTitle)

        return RecordingSession(
            title: finalTitle,
            createdAt: Date(),
            duration: max(1.0, analysis.duration),
            audioFileName: savedName,
            localeIdentifier: localeIdentifier,
            isSample: false,
            deviceName: "Phone Call Import",
            sourceKind: .phoneCall,
            isPasskeyProtected: lockWithPasskey,
            speakers: analysis.speakers,
            activitySamples: analysis.activitySamples,
            transcript: transcript,
            bookmarks: []
        )
    }

    @MainActor
    private static func transcribeFileIfAuthorized(
        fileURL: URL,
        localeIdentifier: String,
        samples: [ActivitySample],
        speakers: [SpeakerProfile]
    ) async -> [TranscriptSegment] {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
              recognizer.isAvailable else {
            return buildAcousticPlaceholderSegments(samples: samples, speakers: speakers)
        }

        let request = SFSpeechURLRecognitionRequest(url: fileURL)
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        let resultText: [TranscriptSegment] = await withCheckedContinuation { continuation in
            var resumed = false
            recognizer.recognitionTask(with: request) { result, error in
                guard !resumed else { return }
                if let result, result.isFinal {
                    resumed = true
                    let words = result.bestTranscription.segments
                    if words.isEmpty {
                        continuation.resume(returning: [])
                        return
                    }
                    // Group words into ~8-second utterances and attach nearest diarized speaker
                    var built: [TranscriptSegment] = []
                    var chunkStart = words[0].timestamp
                    var chunkEnd = words[0].timestamp + words[0].duration
                    var chunkWords: [String] = []

                    func flushChunk() {
                        let text = chunkWords.joined(separator: " ").trimmingCharacters(in: .whitespaces)
                        guard !text.isEmpty else { return }
                        let matchedSpeakerId = samples.first(where: { $0.time >= chunkStart && $0.speakerId != nil })?.speakerId ?? speakers.first?.id
                        let spk = speakers.first(where: { $0.id == matchedSpeakerId })
                        built.append(TranscriptSegment(
                            startTime: chunkStart,
                            endTime: max(chunkStart + 1, chunkEnd),
                            text: text,
                            confidence: 0.92,
                            speakerId: spk?.id,
                            speakerLabel: spk?.displayName ?? "Speaker A",
                            voiceEstimate: spk?.voiceEstimate,
                            pitchHz: spk?.averagePitchHz,
                            kind: .speech
                        ))
                    }

                    for w in words {
                        if !chunkWords.isEmpty && (w.timestamp - chunkStart >= 8.0 || w.timestamp - chunkEnd >= 1.8) {
                            flushChunk()
                            chunkStart = w.timestamp
                            chunkWords = []
                        }
                        chunkWords.append(w.substring)
                        chunkEnd = w.timestamp + w.duration
                    }
                    flushChunk()
                    continuation.resume(returning: built)
                } else if error != nil {
                    resumed = true
                    continuation.resume(returning: [])
                }
            }
        }

        return resultText.isEmpty
            ? buildAcousticPlaceholderSegments(samples: samples, speakers: speakers)
            : resultText
    }

    private static func buildAcousticPlaceholderSegments(
        samples: [ActivitySample],
        speakers: [SpeakerProfile]
    ) -> [TranscriptSegment] {
        let temp = RecordingSession(title: "", duration: samples.last?.time ?? 1, activitySamples: samples, transcript: [])
        return temp.activitySpikes.prefix(12).enumerated().map { idx, spike in
            let spk = speakers.first(where: { $0.id == spike.speakerId })
            return TranscriptSegment(
                id: "call-spk-\(idx)",
                startTime: spike.startTime,
                endTime: spike.endTime,
                text: spike.kind == .speech
                    ? "Detected call speech segment (\(TimecodeFormatter.format(spike.startTime))–\(TimecodeFormatter.format(spike.endTime))) — tap to listen."
                    : "[Call line / room movement detected]",
                confidence: 0.88,
                speakerId: spk?.id,
                speakerLabel: spk?.displayName ?? (spike.kind == .speech ? "Caller" : "Line Noise"),
                voiceEstimate: spk?.voiceEstimate,
                pitchHz: spk?.averagePitchHz,
                kind: spike.kind
            )
        }
    }
}
