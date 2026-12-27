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
        let bucketDuration = duration / Double(max(1, buckets))

        // Pre-estimate quiet noise floor from the 15th percentile RMS so speech right at t=0 is detected immediately
        var rmsValues: [Double] = []
        rmsValues.reserveCapacity(buckets)
        for b in 0..<buckets {
            let start = b * chunkSize
            let end = min(totalSamples, start + chunkSize)
            let len = end - start
            guard len > 0 else { continue }
            var sumSq = 0.0
            for i in start..<end {
                let v = Double(samples[i])
                sumSq += v * v
            }
            rmsValues.append(max(-60.0, 20.0 * log10(max(sqrt(sumSq / Double(len)), 1e-6))))
        }
        let sortedRms = rmsValues.sorted()
        let floorIdx = min(max(0, sortedRms.count - 1), Int(Double(sortedRms.count) * 0.15))
        let initialFloor = sortedRms.isEmpty ? -52.0 : min(-34.0, sortedRms[floorIdx])

        let classifier = AcousticActivityClassifier(initialNoiseFloorDb: initialFloor)
        let diarizer = VoiceDiarizer()
        var activitySamples: [ActivitySample] = []
        activitySamples.reserveCapacity(buckets)

        for b in 0..<buckets {
            let start = b * chunkSize
            let end = min(totalSamples, start + chunkSize)
            guard end > start else { continue }
            let slice = Array(samples[start..<end])
            let decision = classifier.classify(samples: slice, sampleRate: sampleRate)

            var speakerId: String? = nil
            if decision.kind == .speech, let pitch = decision.pitchHz {
                let spk = diarizer.observe(.init(pitchHz: pitch, brightness: decision.zcr, duration: bucketDuration))
                speakerId = spk.id
            }

            let time = Double(start) / sampleRate
            activitySamples.append(ActivitySample(
                id: activitySamples.count,
                time: (time * 100).rounded() / 100,
                rmsDb: decision.rmsDb,
                peakDb: decision.peakDb,
                level: decision.level,
                kind: decision.kind,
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
        let recognized = await SpeechTranscriber.transcribeFile(
            url: fileURL,
            localeIdentifier: localeIdentifier,
            activitySamples: samples,
            speakers: speakers
        )
        return recognized.isEmpty
            ? buildAcousticPlaceholderSegments(samples: samples, speakers: speakers)
            : recognized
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
