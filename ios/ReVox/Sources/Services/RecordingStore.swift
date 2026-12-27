import Foundation
import UIKit

@MainActor
public final class RecordingStore: ObservableObject {
    @Published public private(set) var sessions: [RecordingSession] = []
    @Published public var selectedSessionId: String?

    private let storageURL: URL

    public init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("ReVox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storageURL = dir.appendingPathComponent("sessions.json")
        load()
    }

    public var selectedSession: RecordingSession? {
        if let id = selectedSessionId, let found = sessions.first(where: { $0.id == id }) {
            return found
        }
        return sessions.first
    }

    public func load() {
        if let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder.revox.decode([RecordingSession].self, from: data),
           !decoded.isEmpty {
            sessions = decoded
        } else {
            sessions = Self.makeSampleSessions()
            persist()
        }
        if selectedSessionId == nil {
            selectedSessionId = sessions.first?.id
        }
    }

    public func add(_ session: RecordingSession) {
        sessions.insert(session, at: 0)
        selectedSessionId = session.id
        persist()
    }

    public func delete(id: String) {
        sessions.removeAll { $0.id == id }
        if selectedSessionId == id {
            selectedSessionId = sessions.first?.id
        }
        persist()
    }

    public func rename(id: String, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[idx].title = trimmed
        persist()
    }

    public func addBookmark(sessionId: String, time: Double, note: String) -> BookmarkMarker? {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return nil }
        let marker = BookmarkMarker(time: max(0, time), note: note)
        sessions[idx].bookmarks.append(marker)
        persist()
        return marker
    }

    public func toggleSegmentBookmark(sessionId: String, segmentId: String) {
        guard let sIdx = sessions.firstIndex(where: { $0.id == sessionId }),
              let tIdx = sessions[sIdx].transcript.firstIndex(where: { $0.id == segmentId }) else { return }
        sessions[sIdx].transcript[tIdx].isBookmarked.toggle()
        persist()
    }

    public func searchTranscripts(query: String) -> [(session: RecordingSession, segment: TranscriptSegment)] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var results: [(RecordingSession, TranscriptSegment)] = []
        for session in sessions {
            for seg in session.transcript {
                if q.isEmpty || seg.text.lowercased().contains(q) || seg.speakerLabel.lowercased().contains(q) {
                    results.append((session, seg))
                }
            }
        }
        return results
    }

    public func exportMarkdown(for session: RecordingSession) -> String {
        var lines: [String] = [
            "# \(session.title)",
            "",
            "- Device: \(session.deviceName)",
            "- Duration: \(TimecodeFormatter.format(session.duration, showTenths: true))",
            "- Speech activity: \(Int(session.speechRatio * 100))%",
            "",
            "## Transcript",
            ""
        ]
        for seg in session.transcript {
            lines.append("- **\(TimecodeFormatter.format(seg.startTime, showTenths: true))** (\(seg.speakerLabel)): \(seg.text)")
        }
        return lines.joined(separator: "\n")
    }

    private func persist() {
        if let data = try? JSONEncoder.revox.encode(sessions) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    // MARK: - Sample Sessions (Clearly labeled as Sample)

    private static func buildEnvelope(
        duration: Double,
        bucketCount: Int,
        spans: [(start: Double, end: Double, kind: ActivityKind, energy: Double)],
        seed: Double
    ) -> [ActivitySample] {
        (0..<bucketCount).map { i in
            let t = (Double(i) / Double(bucketCount)) * duration
            let wave = abs(sin(Double(i) * 1.37 + seed) * cos(Double(i) * 0.53 + seed))
            if let match = spans.first(where: { t >= $0.start && t <= $0.end }) {
                let level = min(0.98, max(0.32, match.energy * (0.72 + wave * 0.34)))
                let rmsDb = -58 + level * 46
                return ActivitySample(id: i, time: t, rmsDb: rmsDb, peakDb: rmsDb + 4.5, level: level, kind: match.kind)
            } else {
                let level = 0.06 + wave * 0.09
                let rmsDb = -58 + level * 22
                return ActivitySample(id: i, time: t, rmsDb: rmsDb, peakDb: rmsDb + 2.0, level: level, kind: .quiet)
            }
        }
    }

    private static func makeSampleSessions() -> [RecordingSession] {
        let deviceLabel = UIDevice.current.name
        return [
            RecordingSession(
                id: "sample-arch-review",
                title: "Q4 Architecture Review (Sample)",
                createdAt: Date().addingTimeInterval(-3600 * 3),
                duration: 210,
                localeIdentifier: "zh-TW",
                isSample: true,
                deviceName: "\(deviceLabel) (Sample)",
                activitySamples: buildEnvelope(
                    duration: 210,
                    bucketCount: 140,
                    spans: [
                        (10, 36, .speech, 0.84),
                        (44, 52, .ambientMotion, 0.48),
                        (58, 94, .speech, 0.91),
                        (109, 118, .ambientMotion, 0.52),
                        (122, 158, .speech, 0.87),
                        (171, 198, .speech, 0.78)
                    ],
                    seed: 1.2
                ),
                transcript: [
                    TranscriptSegment(
                        id: "seg-1",
                        startTime: 10.4,
                        endTime: 35.8,
                        text: "今天先確認 ReVox 在 iPhone Duo 折疊展開與 iPad 分割視窗下的版面切換，錄音過程中預設啟動全黑暗屏模式，避免會議桌上螢幕發光干擾。",
                        confidence: 0.96,
                        speakerLabel: "Lead Engineer",
                        kind: .speech
                    ),
                    TranscriptSegment(
                        id: "seg-2",
                        startTime: 44.2,
                        endTime: 51.6,
                        text: "[Ambient movement — conference room door & notebook pages turning before Q&A]",
                        confidence: 0.82,
                        speakerLabel: "Room Sensor",
                        kind: .ambientMotion
                    ),
                    TranscriptSegment(
                        id: "seg-3",
                        startTime: 58.0,
                        endTime: 93.4,
                        text: "On the timeline, we separate active speech bursts in vermilion from non-speech ambient spikes in amber, so anyone scrubbing a long session jumps straight to spoken segments.",
                        confidence: 0.95,
                        speakerLabel: "Product Design",
                        kind: .speech,
                        isBookmarked: true
                    ),
                    TranscriptSegment(
                        id: "seg-4",
                        startTime: 122.1,
                        endTime: 157.5,
                        text: "遠端控制透過區域網路 Bonjour 橋接靜態 GitHub Pages Webapp，同時在 mcp.html 註冊 WebMCP 工具，讓本機 AI 助手透過 ai-proxy 查詢逐字稿並跳轉至關鍵時間點。",
                        confidence: 0.94,
                        speakerLabel: "Lead Engineer",
                        kind: .speech,
                        isBookmarked: true
                    )
                ],
                bookmarks: [
                    BookmarkMarker(id: "bm-1", time: 58.0, note: "Timeline color separation decision"),
                    BookmarkMarker(id: "bm-2", time: 122.1, note: "LAN + MCP Pages bridge spec")
                ]
            ),
            RecordingSession(
                id: "sample-field-taipei",
                title: "Field Interview — Taipei (Sample)",
                createdAt: Date().addingTimeInterval(-3600 * 18),
                duration: 185,
                localeIdentifier: "zh-TW",
                isSample: true,
                deviceName: "iPhone 18 Pro (Sample)",
                activitySamples: buildEnvelope(
                    duration: 185,
                    bucketCount: 140,
                    spans: [
                        (8, 42, .speech, 0.79),
                        (56, 64, .ambientMotion, 0.56),
                        (78, 118, .speech, 0.89),
                        (136, 168, .speech, 0.82)
                    ],
                    seed: 2.7
                ),
                transcript: [
                    TranscriptSegment(
                        id: "f-1",
                        startTime: 8.2,
                        endTime: 41.5,
                        text: "在咖啡廳訪談時，手機放在桌上完全暗屏加上長按解鎖非常關鍵，不會不小心碰到就中斷背景錄音。",
                        confidence: 0.95,
                        speakerLabel: "Interviewee",
                        kind: .speech,
                        isBookmarked: true
                    ),
                    TranscriptSegment(
                        id: "f-2",
                        startTime: 56.0,
                        endTime: 63.8,
                        text: "[Ambient movement — espresso steam & cup placed on wooden table]",
                        confidence: 0.81,
                        speakerLabel: "Room Sensor",
                        kind: .ambientMotion
                    ),
                    TranscriptSegment(
                        id: "f-3",
                        startTime: 78.4,
                        endTime: 117.2,
                        text: "事後整理逐字稿時，我通常會開啟 Skip Silence，並直接點時間軸上紅色人聲區塊快速確認受訪者的原話。",
                        confidence: 0.94,
                        speakerLabel: "Researcher",
                        kind: .speech
                    )
                ],
                bookmarks: [
                    BookmarkMarker(id: "bm-f1", time: 8.2, note: "Stealth screen feedback")
                ]
            ),
            RecordingSession(
                id: "sample-night-check",
                title: "Acoustic Room Check (Sample)",
                createdAt: Date().addingTimeInterval(-3600 * 34),
                duration: 150,
                localeIdentifier: "en-US",
                isSample: true,
                deviceName: "iPad Pro (Sample)",
                activitySamples: buildEnvelope(
                    duration: 150,
                    bucketCount: 140,
                    spans: [
                        (18, 27, .ambientMotion, 0.58),
                        (64, 76, .ambientMotion, 0.64),
                        (94, 114, .speech, 0.77),
                        (131, 139, .ambientMotion, 0.49)
                    ],
                    seed: 4.4
                ),
                transcript: [
                    TranscriptSegment(
                        id: "n-1",
                        startTime: 18.0,
                        endTime: 26.8,
                        text: "[Ambient movement — hallway footsteps and distant elevator chime detected]",
                        confidence: 0.85,
                        speakerLabel: "Room Sensor",
                        kind: .ambientMotion
                    ),
                    TranscriptSegment(
                        id: "n-2",
                        startTime: 64.2,
                        endTime: 75.5,
                        text: "[Ambient movement — HVAC compressor kick-in + desk vibration spike]",
                        confidence: 0.88,
                        speakerLabel: "Room Sensor",
                        kind: .ambientMotion,
                        isBookmarked: true
                    ),
                    TranscriptSegment(
                        id: "n-3",
                        startTime: 94.0,
                        endTime: 113.6,
                        text: "Voice calibration check at three meters from the microphone. Quiet floor holds around minus fifty-four decibels.",
                        confidence: 0.96,
                        speakerLabel: "Calibration Note",
                        kind: .speech
                    )
                ],
                bookmarks: [
                    BookmarkMarker(id: "bm-n1", time: 64.2, note: "HVAC spike timestamp")
                ]
            )
        ]
    }
}

public extension JSONEncoder {
    static var revox: JSONEncoder {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }
}

public extension JSONDecoder {
    static var revox: JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }
}
