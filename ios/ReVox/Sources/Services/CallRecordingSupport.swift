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

    /// Streams any audio file on disk in constant low-memory chunks to build an accurate 3-band
    /// Speech / Movement / Quiet acoustic timeline + VoiceDiarizer speaker profiles (safe even for 3+ hour files!).
    public static func analyzeAudioFileStreaming(
        url: URL,
        targetBuckets: Int = 180
    ) throws -> (analysis: AnalysisOutput, channelCount: Int) {
        let audioFile = try AVAudioFile(forReading: url)
        let format = audioFile.processingFormat
        let sampleRate = format.sampleRate
        guard sampleRate >= 8000, audioFile.length > 0 else {
            return (AnalysisOutput(duration: 0, activitySamples: [], speakers: []), Int(format.channelCount))
        }

        let totalFrames = audioFile.length
        let duration = Double(totalFrames) / sampleRate
        let buckets = max(24, min(targetBuckets, Int(duration * 3.0) + 20))
        let framesPerBucket = max(256, Int(totalFrames / AVAudioFramePosition(buckets)))

        // Pass 1: fast RMS scan per bucket to calibrate adaptive noise floor (15th percentile)
        let chunkCap = AVAudioFrameCount(min(framesPerBucket, 32_768))
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkCap) else {
            throw NSError(domain: "ReVoxAudioImport", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unable to allocate audio buffer."])
        }

        var bucketSlices: [(time: Double, samples: [Float])] = []
        bucketSlices.reserveCapacity(buckets)
        var rmsValues: [Double] = []
        rmsValues.reserveCapacity(buckets)

        let chCount = max(1, Int(format.channelCount))
        // Keep up to ~0.35s representative PCM per bucket for accurate ZCR + pitch/diarizer classification
        let maxStoredPerBucket = min(framesPerBucket, Int(sampleRate * 0.35))
        var frameCursor: AVAudioFramePosition = 0

        for _ in 0..<buckets {
            guard frameCursor < totalFrames else { break }
            let bucketStartTime = Double(frameCursor) / sampleRate
            var remaining = min(framesPerBucket, Int(totalFrames - frameCursor))
            var sumSq = 0.0
            var totalCount = 0
            var representative: [Float] = []
            representative.reserveCapacity(maxStoredPerBucket)

            while remaining > 0 {
                let toRead = AVAudioFrameCount(min(remaining, Int(chunkCap)))
                buf.frameLength = 0
                try audioFile.read(into: buf, frameCount: toRead)
                let n = Int(buf.frameLength)
                if n == 0 { break }
                if let chData = buf.floatChannelData {
                    let invCh = 1.0 / Float(chCount)
                    for i in 0..<n {
                        var v: Float = 0
                        if chCount == 1 {
                            v = chData[0][i]
                        } else {
                            for c in 0..<chCount { v += chData[c][i] }
                            v *= invCh
                        }
                        sumSq += Double(v) * Double(v)
                        if representative.count < maxStoredPerBucket {
                            representative.append(v)
                        }
                    }
                }
                totalCount += n
                remaining -= n
                frameCursor += AVAudioFramePosition(n)
            }
            if totalCount > 0 {
                let rmsDb = max(-60.0, 20.0 * log10(max(sqrt(sumSq / Double(totalCount)), 1e-6)))
                rmsValues.append(rmsDb)
                bucketSlices.append((bucketStartTime, representative))
            }
        }

        let sortedRms = rmsValues.sorted()
        let floorIdx = min(max(0, sortedRms.count - 1), Int(Double(sortedRms.count) * 0.15))
        let initialFloor = sortedRms.isEmpty ? -52.0 : min(-34.0, sortedRms[floorIdx])

        let classifier = AcousticActivityClassifier(initialNoiseFloorDb: initialFloor)
        let diarizer = VoiceDiarizer()
        let bucketDur = duration / Double(max(1, bucketSlices.count))
        var activitySamples: [ActivitySample] = []
        activitySamples.reserveCapacity(bucketSlices.count)

        for slice in bucketSlices {
            let decision = classifier.classify(samples: slice.samples, sampleRate: sampleRate)
            var speakerId: String? = nil
            if decision.kind == .speech, let pitch = decision.pitchHz {
                let spk = diarizer.observe(.init(pitchHz: pitch, brightness: decision.zcr, duration: bucketDur))
                speakerId = spk.id
            }
            activitySamples.append(ActivitySample(
                id: activitySamples.count,
                time: (slice.time * 100).rounded() / 100,
                rmsDb: decision.rmsDb,
                peakDb: decision.peakDb,
                level: decision.level,
                kind: decision.kind,
                speakerId: speakerId
            ))
        }

        return (
            AnalysisOutput(
                duration: (duration * 10).rounded() / 10,
                activitySamples: activitySamples,
                speakers: diarizer.currentSpeakers()
            ),
            chCount
        )
    }

    /// Imports ANY user-selected audio or video file (`.m4a`, `.mp3`, `.wav`, `.aiff`, `.caf`, `.flac`, `.mp4`, `.mov`),
    /// extracts audio to `.m4a` when needed, streams PCM for 3-band timeline & speaker diarization,
    /// and returns the ready `RecordingSession` immediately so asynchronous SpeechAnalyzer transcription can begin.
    @MainActor
    public static func prepareImportedAudioSession(
        from sourceURL: URL,
        destinationDir: URL,
        title: String? = nil,
        sourceKind: RecordingSourceKind = .importedAudio,
        preferredLocale: String = "zh-TW",
        lockWithPasskey: Bool = false
    ) async throws -> (session: RecordingSession, localFileURL: URL) {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }

        try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        let rawExt = sourceURL.pathExtension.lowercased()
        let videoExts: Set<String> = ["mp4", "mov", "m4v", "qt"]
        let timestamp = Int(Date().timeIntervalSince1970)
        let prefix = sourceKind == .phoneCall ? "call" : "import"

        var savedName: String
        var localURL: URL

        if videoExts.contains(rawExt) {
            savedName = "\(prefix)-\(timestamp).m4a"
            localURL = destinationDir.appendingPathComponent(savedName)
            try await extractAudioTrackToM4A(from: sourceURL, to: localURL)
        } else {
            let ext = rawExt.isEmpty ? "m4a" : rawExt
            savedName = "\(prefix)-\(timestamp).\(ext)"
            localURL = destinationDir.appendingPathComponent(savedName)
            if FileManager.default.fileExists(atPath: localURL.path) {
                try FileManager.default.removeItem(at: localURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: localURL)
            // Verify AVAudioFile can read it; if container needs remuxing, transcode cleanly to .m4a
            if (try? AVAudioFile(forReading: localURL)) == nil {
                let transcodedName = "\(prefix)-\(timestamp).m4a"
                let transcodedURL = destinationDir.appendingPathComponent(transcodedName)
                try await extractAudioTrackToM4A(from: localURL, to: transcodedURL)
                try? FileManager.default.removeItem(at: localURL)
                savedName = transcodedName
                localURL = transcodedURL
            }
        }

        let targetURL = localURL
        let (analysis, chCount) = try await Task.detached(priority: .userInitiated) {
            try analyzeAudioFileStreaming(url: targetURL)
        }.value

        let fallbackTitle = sourceURL.deletingPathExtension().lastPathComponent
        let finalTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? (fallbackTitle.isEmpty ? "Imported Audio" : fallbackTitle)

        let session = RecordingSession(
            title: finalTitle,
            createdAt: Date(),
            duration: max(1.0, analysis.duration),
            audioFileName: savedName,
            localeIdentifier: preferredLocale,
            isSample: false,
            deviceName: sourceKind == .phoneCall ? "Phone Call Import" : "File Import",
            sourceKind: sourceKind,
            channelCount: chCount,
            isPasskeyProtected: lockWithPasskey,
            speakers: analysis.speakers,
            activitySamples: analysis.activitySamples,
            transcript: [],
            bookmarks: []
        )
        return (session, localURL)
    }

    private static func extractAudioTrackToM4A(from sourceURL: URL, to destinationURL: URL) async throws {
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }
        let asset = AVURLAsset(url: sourceURL)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw NSError(domain: "ReVoxAudioImport", code: 3, userInfo: [NSLocalizedDescriptionKey: "Cannot export audio track from file."])
        }
        if #available(iOS 18.0, *) {
            try await exporter.export(to: destinationURL, as: .m4a)
        } else {
            exporter.outputURL = destinationURL
            exporter.outputFileType = .m4a
            await withCheckedContinuation { continuation in
                exporter.exportAsynchronously {
                    continuation.resume()
                }
            }
            if exporter.status != .completed {
                throw exporter.error ?? NSError(domain: "ReVoxAudioImport", code: 4, userInfo: [NSLocalizedDescriptionKey: "Audio extraction failed."])
            }
        }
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
