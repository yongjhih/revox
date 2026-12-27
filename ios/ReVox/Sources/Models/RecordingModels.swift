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

    public init(
        id: String,
        personId: String? = nil,
        displayName: String? = nil,
        voiceEstimate: VoiceGenderEstimate = .neutral,
        averagePitchHz: Double = 0,
        speakingSeconds: Double = 0,
        segmentCount: Int = 0
    ) {
        self.id = id
        self.personId = personId
        self.displayName = displayName ?? "Speaker \(id)"
        self.voiceEstimate = voiceEstimate
        self.averagePitchHz = averagePitchHz
        self.speakingSeconds = speakingSeconds
        self.segmentCount = segmentCount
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
        isBookmarked: Bool = false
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
        self.youtubeVideoId = youtubeVideoId
        self.youtubeUrl = youtubeUrl
        self.isPasskeyProtected = isPasskeyProtected
        self.passkeyCredentialId = passkeyCredentialId
        self.speakers = speakers
        self.activitySamples = activitySamples
        self.transcript = transcript
        self.bookmarks = bookmarks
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
    public let lanAddress: String
    public let lanPort: Int
    public let connectedClients: Int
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
}
