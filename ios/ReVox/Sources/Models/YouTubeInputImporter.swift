import Foundation

public struct ParsedYouTubeURL: Codable, Hashable, Sendable {
    public let videoId: String
    public let canonicalUrl: String
    public let embedUrl: String
    public let startSeconds: Double

    public init(videoId: String, startSeconds: Double = 0) {
        self.videoId = videoId
        self.canonicalUrl = "https://www.youtube.com/watch?v=\(videoId)"
        self.embedUrl = "https://www.youtube-nocookie.com/embed/\(videoId)?playsinline=1&enablejsapi=1&rel=0"
        self.startSeconds = max(0, startSeconds)
    }
}

public struct YouTubeTestPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let url: String
    public let title: String
    public let channel: String
    public let duration: Double
    public let sampleTranscript: String
}

public enum YouTubeInputImporter {
    public static let presets: [YouTubeTestPreset] = [
        YouTubeTestPreset(
            id: "yt-google-io",
            label: "Keynote Demo — Multi-Speaker Tech Talk",
            url: "https://www.youtube.com/watch?v=XEzRZ35urlk",
            title: "Google Keynote Audio Test (YouTube)",
            channel: "Google",
            duration: 180,
            sampleTranscript: """
            0:08 Speaker A: Welcome everyone to today's product architecture walkthrough. Let's look at how on-device audio transcription stays fast even completely offline.
            0:34 [Applause and stage movement]
            0:42 Speaker B: When you scrub across a long keynote or meeting, seeing exactly where active speech starts makes jumping to key answers instant.
            1:18 Speaker A: We also track speaker transitions automatically so Speaker A, Speaker B, and Speaker C are separated clearly across sessions.
            1:52 [Audience laughter and chair noise]
            2:05 Speaker C: And with MCP Pages, your local assistant can search transcripts and jump right to the matching timestamp in the YouTube test session.
            """
        ),
        YouTubeTestPreset(
            id: "yt-ted-talk",
            label: "TED Talk — Clean Speech Cadence",
            url: "https://www.youtube.com/watch?v=8S0FDjFBj8o",
            title: "Public Speaking Cadence Test (YouTube)",
            channel: "TED",
            duration: 165,
            sampleTranscript: """
            0:06 Speaker A: Good evening. Notice how natural pauses between ideas create clear quiet floors on the acoustic timeline.
            0:38 [Audience reaction and room ambiance]
            0:46 Speaker A: When you toggle Skip Silence during playback, ReVox jumps cleanly from one spoken phrase straight to the next.
            1:24 Speaker A: You can also lock sensitive interview recordings individually with a Passkey before anyone can listen.
            2:02 [Closing applause]
            """
        ),
        YouTubeTestPreset(
            id: "yt-bilingual",
            label: "Bilingual zh-TW / EN Interview Test",
            url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            title: "Bilingual Podcast Voiceprint Test (YouTube)",
            channel: "Test Input",
            duration: 150,
            sampleTranscript: """
            0:05 Speaker A: 大家好，今天用這段 YouTube 測試輸入來驗證 ReVox 的時間軸同步跳轉與男女聲線分類。
            0:32 Speaker B: 沒錯，點選下方任何一句逐字稿，上方的 YouTube 播放器就會直接跳到對應的秒數開始播放。
            1:04 [Background music transition]
            1:12 Speaker A: 我們也可以把這個測試檔案標記成 Passkey 保護，或讓 AI 透過 MCP 工具來搜尋關鍵字。
            1:48 Speaker B: 跨錄音的人聲歸納也會把同一位講者在多段測試影片中的發言自動整理在一起。
            """
        )
    ]

    public static func parseURL(_ rawInput: String) -> ParsedYouTubeURL? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if isValidVideoId(trimmed) {
            return ParsedYouTubeURL(videoId: trimmed, startSeconds: 0)
        }

        let normalized = trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://")
            ? trimmed
            : "https://\(trimmed)"
        guard let components = URLComponents(string: normalized),
              let rawHost = components.host else {
            return nil
        }

        let host = rawHost.lowercased().replacingOccurrences(of: "www.", with: "")
        let pathParts = components.path.split(separator: "/").map(String.init)
        var videoId: String?

        if host == "youtu.be" {
            videoId = pathParts.first
        } else if ["youtube.com", "m.youtube.com", "music.youtube.com", "youtube-nocookie.com"].contains(host) {
            if components.path == "/watch" {
                videoId = components.queryItems?.first(where: { $0.name == "v" })?.value
            } else if pathParts.count >= 2 && ["embed", "shorts", "live", "v"].contains(pathParts[0]) {
                videoId = pathParts[1]
            }
        }

        guard let id = videoId, isValidVideoId(id) else { return nil }

        let startParam = components.queryItems?.first(where: { $0.name == "t" || $0.name == "start" })?.value
        let startSeconds = startParam.map(parseTimeToken) ?? 0
        return ParsedYouTubeURL(videoId: id, startSeconds: startSeconds)
    }

    public static func parseTimeToken(_ raw: String) -> Double {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let plain = Double(t) { return max(0, plain) }

        if t.contains(":") {
            let parts = t.replacingOccurrences(of: ",", with: ".").split(separator: ":").compactMap { Double($0) }
            if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
            if parts.count == 2 { return parts[0] * 60 + parts[1] }
            return parts.first ?? 0
        }

        // Parse 1h2m3s style
        var total: Double = 0
        var numberBuffer = ""
        for ch in t {
            if ch.isNumber {
                numberBuffer.append(ch)
            } else if let value = Double(numberBuffer) {
                switch ch {
                case "h": total += value * 3600
                case "m": total += value * 60
                case "s": total += value
                default: break
                }
                numberBuffer = ""
            }
        }
        return total
    }

    public static func parseTimedTranscript(_ raw: String) -> [TranscriptSegment] {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var rawItems: [(start: Double, end: Double?, text: String)] = []

        var i = 0
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line == "WEBVTT" || Int(line) != nil {
                i += 1
                continue
            }

            if line.contains("-->") {
                let halves = line.components(separatedBy: "-->")
                if halves.count == 2 {
                    let start = parseTimeToken(halves[0])
                    let end = parseTimeToken(halves[1].split(separator: " ").first.map(String.init) ?? halves[1])
                    var body: [String] = []
                    while i + 1 < lines.count && !lines[i + 1].trimmingCharacters(in: .whitespaces).isEmpty {
                        i += 1
                        body.append(lines[i].trimmingCharacters(in: .whitespaces))
                    }
                    let joined = body.joined(separator: " ")
                    if !joined.isEmpty {
                        rawItems.append((start, end, joined))
                    }
                }
                i += 1
                continue
            }

            // Inline timestamp: "0:12 text" or "[01:20] text"
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2 {
                let token = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                if isTimestampToken(token) {
                    rawItems.append((parseTimeToken(token), nil, parts[1].trimmingCharacters(in: .whitespaces)))
                    i += 1
                    continue
                }
            }

            // Standalone timestamp followed by text line
            let solo = line.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            if isTimestampToken(solo), i + 1 < lines.count {
                let next = lines[i + 1].trimmingCharacters(in: .whitespaces)
                if !next.isEmpty && !isTimestampToken(next) {
                    rawItems.append((parseTimeToken(solo), nil, next))
                    i += 2
                    continue
                }
            }

            i += 1
        }

        let defaults: [String: (VoiceGenderEstimate, Double)] = [
            "A": (.male, 124),
            "B": (.female, 216),
            "C": (.male, 142),
            "D": (.female, 204)
        ]

        return rawItems.enumerated().map { idx, item in
            let nextStart = idx + 1 < rawItems.count ? rawItems[idx + 1].start : nil
            let endTime = item.end ?? (nextStart.map { min(max(item.start + 2, $0 - 0.3), item.start + 22) } ?? (item.start + 10))
            let trimmedText = item.text

            if trimmedText.hasPrefix("[") && trimmedText.hasSuffix("]") {
                return TranscriptSegment(
                    id: "yt-seg-\(idx)",
                    startTime: item.start,
                    endTime: max(item.start + 2, endTime),
                    text: trimmedText,
                    confidence: 0.85,
                    speakerId: nil,
                    speakerLabel: "Ambient Audio",
                    voiceEstimate: nil,
                    pitchHz: nil,
                    kind: .ambientMotion
                )
            }

            var speakerId = "A"
            var body = trimmedText
            if trimmedText.lowercased().hasPrefix("speaker "), trimmedText.count > 10 {
                let letterIdx = trimmedText.index(trimmedText.startIndex, offsetBy: 8)
                let letter = String(trimmedText[letterIdx]).uppercased()
                if let sepRange = trimmedText.range(of: ":") ?? trimmedText.range(of: "：") {
                    if letter >= "A" && letter <= "Z" {
                        speakerId = letter
                        body = String(trimmedText[sepRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    }
                }
            }

            let profile = defaults[speakerId] ?? (.neutral, 172)
            return TranscriptSegment(
                id: "yt-seg-\(idx)",
                startTime: item.start,
                endTime: max(item.start + 2, endTime),
                text: body,
                confidence: 0.93,
                speakerId: speakerId,
                speakerLabel: "Speaker \(speakerId)",
                voiceEstimate: profile.0,
                pitchHz: profile.1,
                kind: .speech
            )
        }
    }

    public static func buildSession(
        parsed: ParsedYouTubeURL,
        title: String,
        channelName: String = "YouTube",
        durationSeconds: Double? = nil,
        transcriptText: String = "",
        isPasskeyProtected: Bool = false
    ) -> RecordingSession {
        let parsedSegs = parseTimedTranscript(transcriptText)
        let segments: [TranscriptSegment] = parsedSegs.isEmpty
            ? [
                TranscriptSegment(
                    id: "yt-auto-0",
                    startTime: parsed.startSeconds,
                    endTime: max(25, parsed.startSeconds + 25),
                    text: "YouTube test input loaded (\(parsed.videoId)). Scrub the activity timeline to seek the embedded YouTube player, or paste timed captions.",
                    confidence: 0.95,
                    speakerId: "A",
                    speakerLabel: "Speaker A",
                    voiceEstimate: .neutral,
                    pitchHz: 170,
                    kind: .speech
                )
            ]
            : parsedSegs

        let maxEnd = segments.map(\.endTime).max() ?? 0
        let duration = max(durationSeconds ?? 0, maxEnd + 8, 60)

        let bucketCount = 140
        let samples: [ActivitySample] = (0..<bucketCount).map { i in
            let t = (Double(i) / Double(bucketCount)) * duration
            let wave = abs(sin(Double(i) * 1.41) * cos(Double(i) * 0.67))
            if let active = segments.first(where: { t >= $0.startTime && t <= $0.endTime }) {
                let energy = active.kind == .speech ? 0.84 : 0.52
                let level = min(0.96, max(0.32, energy * (0.72 + wave * 0.3)))
                let rmsDb = -58 + level * 46
                return ActivitySample(id: i, time: t, rmsDb: rmsDb, peakDb: rmsDb + 4.2, level: level, kind: active.kind, speakerId: active.speakerId)
            } else {
                let level = 0.06 + wave * 0.08
                let rmsDb = -58 + level * 20
                return ActivitySample(id: i, time: t, rmsDb: rmsDb, peakDb: rmsDb + 2, level: level, kind: .quiet, speakerId: nil)
            }
        }

        var speakerMap: [String: SpeakerProfile] = [:]
        for seg in segments where seg.kind == .speech {
            guard let spkId = seg.speakerId else { continue }
            let dur = max(1, seg.endTime - seg.startTime)
            if var existing = speakerMap[spkId] {
                existing.speakingSeconds += dur
                existing.segmentCount += 1
                speakerMap[spkId] = existing
            } else {
                speakerMap[spkId] = SpeakerProfile(
                    id: spkId,
                    displayName: seg.speakerLabel,
                    voiceEstimate: seg.voiceEstimate ?? .neutral,
                    averagePitchHz: seg.pitchHz ?? 170,
                    speakingSeconds: dur,
                    segmentCount: 1
                )
            }
        }

        return RecordingSession(
            id: "yt-\(parsed.videoId)-\(Int(Date().timeIntervalSince1970))",
            title: title,
            createdAt: Date(),
            duration: duration,
            localeIdentifier: "zh-TW",
            isSample: false,
            deviceName: "YouTube · \(channelName)",
            sourceKind: .youtube,
            youtubeVideoId: parsed.videoId,
            youtubeUrl: parsed.canonicalUrl,
            isPasskeyProtected: isPasskeyProtected,
            speakers: speakerMap.values.sorted { $0.id < $1.id },
            activitySamples: samples,
            transcript: segments,
            bookmarks: []
        )
    }

    public static func fetchOEmbed(canonicalUrl: String) async -> (title: String, authorName: String)? {
        guard let encoded = canonicalUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.youtube.com/oembed?url=\(encoded)&format=json") else {
            return nil
        }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            let title = (obj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "YouTube Session"
            let author = (obj["author_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "YouTube"
            return (title, author)
        } catch {
            return nil
        }
    }

    private static func isValidVideoId(_ id: String) -> Bool {
        guard id.count == 11 else { return false }
        return id.allSatisfy { ch in
            ch.isASCII && (ch.isLetter || ch.isNumber || ch == "_" || ch == "-")
        }
    }

    private static func isTimestampToken(_ token: String) -> Bool {
        guard token.contains(":") else { return false }
        let parts = token.split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return false }
        return parts.allSatisfy { part in !part.isEmpty && part.allSatisfy(\.isNumber) }
    }
}
