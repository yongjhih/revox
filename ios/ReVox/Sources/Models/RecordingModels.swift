import Foundation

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

public struct ActivitySample: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let time: Double
    public let rmsDb: Double
    public let peakDb: Double
    public let level: Double
    public let kind: ActivityKind

    public init(id: Int, time: Double, rmsDb: Double, peakDb: Double, level: Double, kind: ActivityKind) {
        self.id = id
        self.time = time
        self.rmsDb = rmsDb
        self.peakDb = peakDb
        self.level = min(max(level, 0.0), 1.0)
        self.kind = kind
    }
}

public struct TranscriptSegment: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var startTime: Double
    public var endTime: Double
    public var text: String
    public var confidence: Double
    public var speakerLabel: String
    public var kind: ActivityKind
    public var isBookmarked: Bool

    public init(
        id: String = UUID().uuidString,
        startTime: Double,
        endTime: Double,
        text: String,
        confidence: Double = 0.94,
        speakerLabel: String = "Speaker",
        kind: ActivityKind = .speech,
        isBookmarked: Bool = false
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
        self.confidence = confidence
        self.speakerLabel = speakerLabel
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

    public var duration: Double { max(0, endTime - startTime) }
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
        self.activitySamples = activitySamples
        self.transcript = transcript
        self.bookmarks = bookmarks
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
                label = "Speech burst #\(speechCounter)"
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
                label: label
            ))
        }

        for (index, sample) in activitySamples.enumerated() {
            if sample.kind == .quiet {
                if activeKind != nil {
                    flush(endIdx: max(startIdx, index - 1))
                    activeKind = nil
                    peak = 0
                }
            } else if activeKind == nil {
                activeKind = sample.kind
                startIdx = index
                peak = sample.level
            } else if activeKind == sample.kind {
                peak = max(peak, sample.level)
            } else {
                flush(endIdx: max(startIdx, index - 1))
                activeKind = sample.kind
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
