import Foundation

public enum RecordingSourceKind: String, Codable, CaseIterable, Sendable {
    case microphone = "mic"
    case phoneCall = "phone_call"
    case youtube = "youtube"
    case importedAudio = "imported_audio"

    public var label: String {
        switch self {
        case .microphone: return "Mic"
        case .phoneCall: return "Phone Call"
        case .youtube: return "YouTube"
        case .importedAudio: return "Imported"
        }
    }
}

public enum AudioCaptureMode: String, Codable, CaseIterable, Sendable {
    case standard = "standard"
    case voiceIsolation = "voice_isolation"
    case spatialAudio = "spatial_audio"

    public var title: String {
        switch self {
        case .standard: return "Standard"
        case .voiceIsolation: return "Voice Focus"
        case .spatialAudio: return "Spatial Audio"
        }
    }

    public var subtitle: String {
        switch self {
        case .standard: return "Natural acoustic balance"
        case .voiceIsolation: return "Hardware voice isolation & background noise reduction"
        case .spatialAudio: return "Stereo / multichannel directional capture"
        }
    }

    public var systemImage: String {
        switch self {
        case .standard: return "waveform"
        case .voiceIsolation: return "person.wave.2.fill"
        case .spatialAudio: return "spatial.audio"
        }
    }
}

/// Real-time recording compression presets trading storage footprint against acoustic fidelity.
/// All presets encode directly to `.m4a` on the fly via Apple CoreAudio hardware encoders.
public enum RecordingCompressionPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case ultraCompact = "ultra_compact"
    case voiceEfficient = "voice_efficient"
    case balanced = "balanced"
    case studioLossless = "studio_lossless"

    public var id: String { rawValue }

    public var fileExtension: String { "m4a" }

    public var targetSampleRate: Double {
        switch self {
        case .ultraCompact: return 24_000
        case .voiceEfficient: return 32_000
        case .balanced: return 44_100
        case .studioLossless: return 48_000
        }
    }

    /// Nominal mono target bit rate in bits/sec (ALAC is variable lossless).
    public var targetBitRate: Int {
        switch self {
        case .ultraCompact: return 24_000
        case .voiceEfficient: return 48_000
        case .balanced: return 96_000
        case .studioLossless: return 420_000
        }
    }

    public var codecBadge: String {
        switch self {
        case .ultraCompact: return "AAC 24k"
        case .voiceEfficient: return "AAC 48k"
        case .balanced: return "AAC 96k"
        case .studioLossless: return "ALAC"
        }
    }

    /// Estimated storage in MB per hour of mono recording.
    public var estimatedMegabytesPerHour: Double {
        let mb = (Double(targetBitRate) / 8.0) * 3600.0 / 1_048_576.0
        return (mb * 10).rounded() / 10
    }

    /// Approximate size reduction factor vs uncompressed 48 kHz 32-bit Float PCM (~659 MB/hr).
    public var compressionRatioVsRawPCM: Double {
        let rawFloat32MBPerHour = (48_000.0 * 4.0 * 3600.0) / 1_048_576.0
        return ((rawFloat32MBPerHour / max(1.0, estimatedMegabytesPerHour)) * 10).rounded() / 10
    }
}

public enum PlaybackSkipMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case off
    case skipSilence
    case speechOnly

    public var id: String { rawValue }

    public var next: PlaybackSkipMode {
        switch self {
        case .off: return .skipSilence
        case .skipSilence: return .speechOnly
        case .speechOnly: return .off
        }
    }
}

/// Pure, testable jump planner for skipping silence (`.quiet`) or all non-speech gaps (`.quiet` + `.ambientMotion`)
/// during both local audio playback and external YouTube playback.
public enum PlaybackSkipPlanner {
    public static func activeSpans(for session: RecordingSession, mode: PlaybackSkipMode) -> [ClosedRange<Double>] {
        guard mode != .off else { return [] }
        var raw: [ClosedRange<Double>] = []

        for spike in session.activitySpikes {
            if mode == .speechOnly && spike.kind != .speech { continue }
            if spike.kind == .quiet { continue }
            let s = max(0, spike.startTime)
            let e = max(s + 0.3, min(session.duration, spike.endTime))
            raw.append(s...e)
        }

        for seg in session.transcript {
            if mode == .speechOnly && seg.kind != .speech { continue }
            if seg.kind == .quiet { continue }
            let s = max(0, seg.startTime)
            let e = max(s + 0.3, min(session.duration, seg.endTime))
            raw.append(s...e)
        }

        guard !raw.isEmpty else { return [] }
        let sorted = raw.sorted { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<Double>] = [sorted[0]]
        for r in sorted.dropFirst() {
            let last = merged[merged.count - 1]
            if r.lowerBound <= last.upperBound + 0.45 {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, r.upperBound)
            } else {
                merged.append(r)
            }
        }
        return merged
    }

    /// Returns a seek target timestamp if `currentTime` sits inside a skippable gap under `mode`,
    /// or `nil` when `currentTime` is inside active speech/sound (or `mode == .off`).
    public static func nextJumpTarget(
        currentTime: Double,
        session: RecordingSession,
        mode: PlaybackSkipMode
    ) -> Double? {
        guard mode != .off else { return nil }
        let spans = activeSpans(for: session, mode: mode)
        guard !spans.isEmpty else { return nil }

        let leadPad = 0.18
        let tailPad = 0.25
        for span in spans {
            if currentTime >= span.lowerBound - leadPad && currentTime <= span.upperBound + tailPad {
                return nil
            }
        }

        if let nextSpan = spans.first(where: { $0.lowerBound > currentTime + 0.20 }) {
            let target = max(0, nextSpan.lowerBound - 0.15)
            if target - currentTime >= 0.70 {
                return target
            }
            return nil
        }

        if session.duration - currentTime >= 1.0 {
            return session.duration
        }
        return nil
    }
}

public enum PlaybackEnhancementMode: String, Codable, CaseIterable, Sendable {
    case original = "original"
    case voiceFocus = "voice_focus"
    case noiseReduction = "noise_reduction"
    case spatialStage = "spatial_stage"

    public var title: String {
        switch self {
        case .original: return "Original"
        case .voiceFocus: return "Voice Focus"
        case .noiseReduction: return "Denoise"
        case .spatialStage: return "Spatial 3D"
        }
    }
}

public struct RecordingLocation: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var placeName: String
    public var locality: String
    public var administrativeArea: String?
    public var country: String?
    public var capturedAt: Date

    public init(
        latitude: Double,
        longitude: Double,
        placeName: String,
        locality: String,
        administrativeArea: String? = nil,
        country: String? = nil,
        capturedAt: Date = Date()
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.placeName = placeName
        self.locality = locality
        self.administrativeArea = administrativeArea
        self.country = country
        self.capturedAt = capturedAt
    }

    public var shortDisplayName: String {
        let p = placeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let l = locality.trimmingCharacters(in: .whitespacesAndNewlines)
        if !p.isEmpty && !l.isEmpty && !p.localizedCaseInsensitiveContains(l) {
            return "\(p) · \(l)"
        }
        return !p.isEmpty ? p : (!l.isEmpty ? l : String(format: "%.4f, %.4f", latitude, longitude))
    }
}

public struct PlaceCluster: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var placeName: String
    public var locality: String
    public var country: String?
    public var latitude: Double
    public var longitude: Double
    public var sessionIds: [String]
    public var totalDuration: Double
    public var lastRecordedAt: Date

    public var sessionCount: Int { sessionIds.count }

    public var displayTitle: String {
        if !placeName.isEmpty && !locality.isEmpty && !placeName.localizedCaseInsensitiveContains(locality) {
            return "\(placeName) · \(locality)"
        }
        return !placeName.isEmpty ? placeName : locality
    }
}

public enum ActivityKind: String, Codable, CaseIterable, Sendable {
    case quiet
    case ambientMotion = "motion"
    case speech

    public var label: String {
        switch self {
        case .quiet: return "Quiet"
        case .ambientMotion: return "Movement"
        case .speech: return "Speech"
        }
    }
}

public enum VoiceGenderEstimate: String, Codable, CaseIterable, Sendable {
    case male
    case female
    case neutral

    public var shortLabel: String {
        switch self {
        case .male: return "男聲"
        case .female: return "女聲"
        case .neutral: return "中性"
        }
    }

    public var englishCode: String {
        switch self {
        case .male: return "M"
        case .female: return "F"
        case .neutral: return "N"
        }
    }
}

public struct SpeakerProfile: Codable, Identifiable, Hashable, Sendable {
    public let id: String            // "A", "B", "C", ...
    public var personId: String?     // Cross-recording VoicePerson ID ("person-1", ...)
    public var displayName: String   // "Speaker A" (or cross-recording person name)
    public var voiceEstimate: VoiceGenderEstimate
    public var averagePitchHz: Double
    public var speakingSeconds: Double
    public var segmentCount: Int
    public var avatarSymbol: String?
    public var avatarImageFileName: String?
    public var preferredLocales: [String]?

    public init(
        id: String,
        personId: String? = nil,
        displayName: String? = nil,
        voiceEstimate: VoiceGenderEstimate = .neutral,
        averagePitchHz: Double = 0,
        speakingSeconds: Double = 0,
        segmentCount: Int = 0,
        avatarSymbol: String? = nil,
        avatarImageFileName: String? = nil,
        preferredLocales: [String]? = nil
    ) {
        self.id = id
        self.personId = personId
        self.displayName = displayName ?? "Speaker \(id)"
        self.voiceEstimate = voiceEstimate
        self.averagePitchHz = averagePitchHz
        self.speakingSeconds = speakingSeconds
        self.segmentCount = segmentCount
        self.avatarSymbol = avatarSymbol
        self.avatarImageFileName = avatarImageFileName
        self.preferredLocales = preferredLocales
    }
}

public struct ActivitySample: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let time: Double
    public let rmsDb: Double
    public let peakDb: Double
    public let level: Double
    public let kind: ActivityKind
    public let speakerId: String?

    public init(
        id: Int,
        time: Double,
        rmsDb: Double,
        peakDb: Double,
        level: Double,
        kind: ActivityKind,
        speakerId: String? = nil
    ) {
        self.id = id
        self.time = time
        self.rmsDb = rmsDb
        self.peakDb = peakDb
        self.level = min(max(level, 0.0), 1.0)
        self.kind = kind
        self.speakerId = speakerId
    }
}

public struct TranscriptSegment: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var startTime: Double
    public var endTime: Double
    public var text: String
    public var confidence: Double
    public var speakerId: String?
    public var personId: String?
    public var speakerLabel: String
    public var voiceEstimate: VoiceGenderEstimate?
    public var pitchHz: Double?
    public var kind: ActivityKind
    public var isBookmarked: Bool
    public var localeIdentifier: String?
    /// Snapshot of the original auto-detected speaker before manual reassignment so the user can restore it anytime.
    public var originalSpeakerId: String?
    public var originalSpeakerLabel: String?
    public var originalPersonId: String?
    public var originalVoiceEstimate: VoiceGenderEstimate?

    public var canRestoreOriginalSpeaker: Bool {
        guard let origId = originalSpeakerId else { return false }
        return origId != speakerId || (originalSpeakerLabel != nil && originalSpeakerLabel != speakerLabel)
    }

    public init(
        id: String = UUID().uuidString,
        startTime: Double,
        endTime: Double,
        text: String,
        confidence: Double = 0.94,
        speakerId: String? = nil,
        personId: String? = nil,
        speakerLabel: String = "Speaker A",
        voiceEstimate: VoiceGenderEstimate? = nil,
        pitchHz: Double? = nil,
        kind: ActivityKind = .speech,
        isBookmarked: Bool = false,
        localeIdentifier: String? = nil,
        originalSpeakerId: String? = nil,
        originalSpeakerLabel: String? = nil,
        originalPersonId: String? = nil,
        originalVoiceEstimate: VoiceGenderEstimate? = nil
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
        self.confidence = confidence
        self.speakerId = speakerId
        self.personId = personId
        self.speakerLabel = speakerLabel
        self.voiceEstimate = voiceEstimate
        self.pitchHz = pitchHz
        self.kind = kind
        self.isBookmarked = isBookmarked
        self.localeIdentifier = localeIdentifier
        self.originalSpeakerId = originalSpeakerId
        self.originalSpeakerLabel = originalSpeakerLabel
        self.originalPersonId = originalPersonId
        self.originalVoiceEstimate = originalVoiceEstimate
    }
}

public struct BookmarkMarker: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let time: Double
    public var note: String

    public init(id: String = UUID().uuidString, time: Double, note: String) {
        self.id = id
        self.time = time
        self.note = note
    }
}

public struct ActivitySpike: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let startTime: Double
    public let endTime: Double
    public let peakLevel: Double
    public let kind: ActivityKind
    public let label: String
    public let speakerId: String?

    public var duration: Double { max(0, endTime - startTime) }
}

public struct ParticipantSummary: Codable, Hashable, Sendable {
    public let totalSpeakers: Int
    public let maleCount: Int
    public let femaleCount: Int
    public let neutralCount: Int

    public var conciseLabel: String {
        guard totalSpeakers > 0 else { return "No speakers detected" }
        var parts: [String] = []
        if maleCount > 0 { parts.append("男 \(maleCount)") }
        if femaleCount > 0 { parts.append("女 \(femaleCount)") }
        if neutralCount > 0 { parts.append("中性 \(neutralCount)") }
        let breakdown = parts.isEmpty ? "" : "（\(parts.joined(separator: " · "))）"
        return "\(totalSpeakers) 位參與者\(breakdown)"
    }
}

public struct RecordingSession: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String
    public let createdAt: Date
    public var duration: Double
    public var audioFileName: String?
    public var localeIdentifier: String
    public var isSample: Bool
    public var deviceName: String
    public var sourceKind: RecordingSourceKind
    public var audioCaptureMode: AudioCaptureMode
    public var compressionPreset: RecordingCompressionPreset?
    public var channelCount: Int
    public var location: RecordingLocation?
    public var sleepReport: SleepBreathingSummary?
    public var youtubeVideoId: String?
    public var youtubeUrl: String?
    public var isPasskeyProtected: Bool
    public var passkeyCredentialId: String?
    public var speakers: [SpeakerProfile]
    public var activitySamples: [ActivitySample]
    public var transcript: [TranscriptSegment]
    public var bookmarks: [BookmarkMarker]

    public init(
        id: String = UUID().uuidString,
        title: String,
        createdAt: Date = Date(),
        duration: Double,
        audioFileName: String? = nil,
        localeIdentifier: String = "zh-TW",
        isSample: Bool = false,
        deviceName: String = "iPhone",
        sourceKind: RecordingSourceKind = .microphone,
        audioCaptureMode: AudioCaptureMode = .standard,
        compressionPreset: RecordingCompressionPreset? = nil,
        channelCount: Int = 1,
        location: RecordingLocation? = nil,
        sleepReport: SleepBreathingSummary? = nil,
        youtubeVideoId: String? = nil,
        youtubeUrl: String? = nil,
        isPasskeyProtected: Bool = false,
        passkeyCredentialId: String? = nil,
        speakers: [SpeakerProfile] = [],
        activitySamples: [ActivitySample],
        transcript: [TranscriptSegment],
        bookmarks: [BookmarkMarker] = []
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.duration = duration
        self.audioFileName = audioFileName
        self.localeIdentifier = localeIdentifier
        self.isSample = isSample
        self.deviceName = deviceName
        self.sourceKind = sourceKind
        self.audioCaptureMode = audioCaptureMode
        self.compressionPreset = compressionPreset
        self.channelCount = max(1, channelCount)
        self.location = location
        self.sleepReport = sleepReport
        self.youtubeVideoId = youtubeVideoId
        self.youtubeUrl = youtubeUrl
        self.isPasskeyProtected = isPasskeyProtected
        self.passkeyCredentialId = passkeyCredentialId
        self.speakers = speakers
        self.activitySamples = activitySamples
        self.transcript = transcript
        self.bookmarks = bookmarks
    }

    enum CodingKeys: String, CodingKey {
        case id, title, createdAt, duration, audioFileName, localeIdentifier, isSample
        case deviceName, sourceKind, audioCaptureMode, compressionPreset, channelCount, location, sleepReport
        case youtubeVideoId, youtubeUrl, isPasskeyProtected, passkeyCredentialId
        case speakers, activitySamples, transcript, bookmarks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        duration = try c.decode(Double.self, forKey: .duration)
        audioFileName = try c.decodeIfPresent(String.self, forKey: .audioFileName)
        localeIdentifier = try c.decodeIfPresent(String.self, forKey: .localeIdentifier) ?? "zh-TW"
        isSample = try c.decodeIfPresent(Bool.self, forKey: .isSample) ?? false
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? "iPhone"
        sourceKind = try c.decodeIfPresent(RecordingSourceKind.self, forKey: .sourceKind) ?? .microphone
        audioCaptureMode = try c.decodeIfPresent(AudioCaptureMode.self, forKey: .audioCaptureMode) ?? .standard
        compressionPreset = try c.decodeIfPresent(RecordingCompressionPreset.self, forKey: .compressionPreset)
        channelCount = max(1, try c.decodeIfPresent(Int.self, forKey: .channelCount) ?? 1)
        location = try c.decodeIfPresent(RecordingLocation.self, forKey: .location)
        sleepReport = try c.decodeIfPresent(SleepBreathingSummary.self, forKey: .sleepReport)
        youtubeVideoId = try c.decodeIfPresent(String.self, forKey: .youtubeVideoId)
        youtubeUrl = try c.decodeIfPresent(String.self, forKey: .youtubeUrl)
        isPasskeyProtected = try c.decodeIfPresent(Bool.self, forKey: .isPasskeyProtected) ?? false
        passkeyCredentialId = try c.decodeIfPresent(String.self, forKey: .passkeyCredentialId)
        speakers = try c.decodeIfPresent([SpeakerProfile].self, forKey: .speakers) ?? []
        activitySamples = try c.decodeIfPresent([ActivitySample].self, forKey: .activitySamples) ?? []
        transcript = try c.decodeIfPresent([TranscriptSegment].self, forKey: .transcript) ?? []
        bookmarks = try c.decodeIfPresent([BookmarkMarker].self, forKey: .bookmarks) ?? []
    }

    public var participantSummary: ParticipantSummary {
        let activeSpeakers = speakers.isEmpty ? derivedSpeakersFromTranscript() : speakers
        let male = activeSpeakers.filter { $0.voiceEstimate == .male }.count
        let female = activeSpeakers.filter { $0.voiceEstimate == .female }.count
        let neutral = activeSpeakers.filter { $0.voiceEstimate == .neutral }.count
        return ParticipantSummary(
            totalSpeakers: activeSpeakers.count,
            maleCount: male,
            femaleCount: female,
            neutralCount: neutral
        )
    }

    private func derivedSpeakersFromTranscript() -> [SpeakerProfile] {
        var map: [String: SpeakerProfile] = [:]
        for seg in transcript where seg.kind == .speech {
            let sid = seg.speakerId ?? seg.speakerLabel
            let dur = max(0.5, seg.endTime - seg.startTime)
            if var existing = map[sid] {
                existing.speakingSeconds += dur
                existing.segmentCount += 1
                map[sid] = existing
            } else {
                map[sid] = SpeakerProfile(
                    id: sid,
                    displayName: seg.speakerLabel,
                    voiceEstimate: seg.voiceEstimate ?? .neutral,
                    averagePitchHz: seg.pitchHz ?? 0,
                    speakingSeconds: dur,
                    segmentCount: 1
                )
            }
        }
        return map.values.sorted { $0.id < $1.id }
    }

    public var speechRatio: Double {
        guard !activitySamples.isEmpty else { return 0 }
        let count = activitySamples.filter { $0.kind == .speech }.count
        return Double(count) / Double(activitySamples.count)
    }

    public var motionRatio: Double {
        guard !activitySamples.isEmpty else { return 0 }
        let count = activitySamples.filter { $0.kind == .ambientMotion }.count
        return Double(count) / Double(activitySamples.count)
    }

    public var activitySpikes: [ActivitySpike] {
        guard !activitySamples.isEmpty else { return [] }
        var spikes: [ActivitySpike] = []
        var activeKind: ActivityKind? = nil
        var activeSpeaker: String? = nil
        var startIdx = 0
        var peak: Double = 0
        var speechCounter = 0
        var motionCounter = 0

        func flush(endIdx: Int) {
            guard let kind = activeKind, kind != .quiet else { return }
            let start = activitySamples[startIdx].time
            let end = activitySamples[endIdx].time + 0.5
            let label: String
            if kind == .speech {
                speechCounter += 1
                if let spk = activeSpeaker {
                    label = "Speaker \(spk) · #\(speechCounter)"
                } else {
                    label = "Speech burst #\(speechCounter)"
                }
            } else {
                motionCounter += 1
                label = "Ambient spike #\(motionCounter)"
            }
            spikes.append(ActivitySpike(
                id: "\(id)-spike-\(spikes.count)",
                startTime: start,
                endTime: min(end, duration),
                peakLevel: peak,
                kind: kind,
                label: label,
                speakerId: activeSpeaker
            ))
        }

        for (index, sample) in activitySamples.enumerated() {
            if sample.kind == .quiet {
                if activeKind != nil {
                    flush(endIdx: max(startIdx, index - 1))
                    activeKind = nil
                    activeSpeaker = nil
                    peak = 0
                }
            } else if activeKind == nil {
                activeKind = sample.kind
                activeSpeaker = sample.speakerId
                startIdx = index
                peak = sample.level
            } else if activeKind == sample.kind {
                peak = max(peak, sample.level)
                if activeSpeaker == nil { activeSpeaker = sample.speakerId }
            } else {
                flush(endIdx: max(startIdx, index - 1))
                activeKind = sample.kind
                activeSpeaker = sample.speakerId
                startIdx = index
                peak = sample.level
            }
        }
        if activeKind != nil {
            flush(endIdx: activitySamples.count - 1)
        }
        return spikes
    }
}

public struct RecorderStateSnapshot: Codable, Sendable {
    public let deviceName: String
    public let deviceClass: String
    public let isRecording: Bool
    public let isPaused: Bool
    public let isStealthActive: Bool
    public let elapsed: Double
    public let currentLevel: Double
    public let currentActivity: ActivityKind
    public let currentSpeakerId: String?
    public let detectedSpeakerCount: Int
    public let activeSessionId: String?
    public let playbackTime: Double
    public let isPlaying: Bool
    public let livePartialTranscript: String
    public let localeIdentifier: String
    public let audioCaptureMode: AudioCaptureMode
    public let lanAddress: String
    public let lanPort: Int
    public let connectedClients: Int

    public init(
        deviceName: String,
        deviceClass: String,
        isRecording: Bool,
        isPaused: Bool,
        isStealthActive: Bool,
        elapsed: Double,
        currentLevel: Double,
        currentActivity: ActivityKind,
        currentSpeakerId: String?,
        detectedSpeakerCount: Int,
        activeSessionId: String?,
        playbackTime: Double,
        isPlaying: Bool,
        livePartialTranscript: String,
        localeIdentifier: String,
        audioCaptureMode: AudioCaptureMode = .standard,
        lanAddress: String,
        lanPort: Int,
        connectedClients: Int
    ) {
        self.deviceName = deviceName
        self.deviceClass = deviceClass
        self.isRecording = isRecording
        self.isPaused = isPaused
        self.isStealthActive = isStealthActive
        self.elapsed = elapsed
        self.currentLevel = currentLevel
        self.currentActivity = currentActivity
        self.currentSpeakerId = currentSpeakerId
        self.detectedSpeakerCount = detectedSpeakerCount
        self.activeSessionId = activeSessionId
        self.playbackTime = playbackTime
        self.isPlaying = isPlaying
        self.livePartialTranscript = livePartialTranscript
        self.localeIdentifier = localeIdentifier
        self.audioCaptureMode = audioCaptureMode
        self.lanAddress = lanAddress
        self.lanPort = lanPort
        self.connectedClients = connectedClients
    }
}

public enum TimecodeFormatter {
    public static func format(_ seconds: Double, showTenths: Bool = false) -> String {
        let clamped = max(0, seconds)
        let mins = Int(clamped) / 60
        let secs = Int(clamped) % 60
        if showTenths {
            let tenths = Int((clamped.truncatingRemainder(dividingBy: 1)) * 10)
            return String(format: "%02d:%02d.%d", mins, secs, tenths)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    /// Compact human-friendly duration label: `10s`, `45s`, `1m`, `2m 45s`, `1h 05m`.
    public static func formatCompactDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total < 60 {
            return "\(total)s"
        }
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return mins > 0 ? String(format: "%dh %02dm", hours, mins) : "\(hours)h"
        }
        return secs > 0 ? "\(mins)m \(secs)s" : "\(mins)m"
    }

    /// Combines relative date/time (e.g. "5 min ago", "昨天") with explicit date & time (e.g. "12月29日 14:02").
    public static func formatRelativeAndExactDate(
        _ date: Date,
        relativeTo now: Date = Date(),
        locale: Locale = .current
    ) -> String {
        let delta = date.timeIntervalSince(now)
        let relative: String
        #if !os(Linux)
        let relFormatter = RelativeDateTimeFormatter()
        relFormatter.locale = locale
        relFormatter.unitsStyle = .short
        relFormatter.dateTimeStyle = .named
        if abs(delta) < 45 {
            relative = relFormatter.localizedString(fromTimeInterval: 0)
        } else {
            relative = relFormatter.localizedString(for: date, relativeTo: now)
        }
        #else
        let absSeconds = Int(abs(delta))
        if absSeconds < 45 {
            relative = "now"
        } else if absSeconds < 3600 {
            let mins = max(1, absSeconds / 60)
            relative = delta < 0 ? "\(mins)m ago" : "in \(mins)m"
        } else if absSeconds < 86_400 {
            let hours = max(1, absSeconds / 3600)
            relative = delta < 0 ? "\(hours)h ago" : "in \(hours)h"
        } else {
            let days = max(1, absSeconds / 86_400)
            relative = delta < 0 ? "\(days)d ago" : "in \(days)d"
        }
        #endif

        let exactFormatter = DateFormatter()
        exactFormatter.locale = locale
        let sameYear = Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: now)
        exactFormatter.setLocalizedDateFormatFromTemplate(sameYear ? "MMMd HH:mm" : "yMMMd HH:mm")
        let exact = exactFormatter.string(from: date)
        return "\(relative) · \(exact)"
    }
}

/// Pure geometric helper for interactive pinch-to-zoom & pan on the acoustic waveform timeline.
public enum TimelineZoomMath {
    public static let minScale: Double = 1.0
    public static let maxScale: Double = 12.0

    public static func clampScale(_ scale: Double) -> Double {
        min(maxScale, max(minScale, scale))
    }

    /// Computes visible `[start, end]` seconds window given total duration, zoom scale, and leading scroll fraction `0...1`.
    public static func visibleWindow(
        duration: Double,
        scale: Double,
        leadingFraction: Double
    ) -> ClosedRange<Double> {
        let safeDur = max(0.1, duration)
        let z = clampScale(scale)
        let span = safeDur / z
        let maxStart = max(0.0, safeDur - span)
        let start = min(maxStart, max(0.0, leadingFraction * safeDur))
        return start...(min(safeDur, start + span))
    }

    /// Computes the new leading fraction so that `anchorTime` stays at `anchorViewportFraction` (0...1) after zooming.
    public static func anchoredLeadingFraction(
        duration: Double,
        newScale: Double,
        anchorTime: Double,
        anchorViewportFraction: Double
    ) -> Double {
        let safeDur = max(0.1, duration)
        let z = clampScale(newScale)
        guard z > 1.001 else { return 0.0 }
        let newSpan = safeDur / z
        let desiredStart = anchorTime - anchorViewportFraction * newSpan
        let clampedStart = min(max(0.0, safeDur - newSpan), max(0.0, desiredStart))
        return clampedStart / safeDur
    }

    /// Chooses clean, readable axis tick intervals (in seconds) based on the visible time span.
    public static func tickTimestamps(duration: Double, visibleStart: Double, visibleEnd: Double, targetTickCount: Int = 5) -> [Double] {
        let span = max(0.5, visibleEnd - visibleStart)
        let rawStep = span / Double(max(2, targetTickCount - 1))
        let niceSteps: [Double] = [0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600]
        let step = niceSteps.first(where: { $0 >= rawStep }) ?? ceil(rawStep / 60.0) * 60.0

        var ticks: [Double] = []
        let first = ceil(visibleStart / step) * step
        var t = first
        while t <= visibleEnd + 0.001 && t <= max(duration, 0.1) + 0.001 {
            ticks.append(min(max(0, t), max(duration, 0.1)))
            t += step
            if ticks.count > 40 { break }
        }
        if ticks.isEmpty {
            ticks = [visibleStart, visibleEnd]
        }
        return ticks
    }
}
