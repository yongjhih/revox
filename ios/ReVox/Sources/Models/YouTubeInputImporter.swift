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
            label: "Google Keynote (Google I/O '24) — Official CC Timeline",
            url: "https://www.youtube.com/watch?v=XEzRZ35urlk&t=107s",
            title: "Google Keynote (Google I/O ‘24)",
            channel: "Google",
            duration: 185,
            sampleTranscript: """
            00:00.000 --> 00:01.520
            [Cheers and Applause]
            >>WOMAN: Google's ambitions in

            00:01.520 --> 00:03.880
            artificial intelligence.
            >>MAN: Google launches Gemini,

            00:03.880 --> 00:06.480
            the generative AI.
            >> And it's completely changing

            00:06.480 --> 00:09.760
            the way we work.
            >> You know, a lot has happened in a year.

            01:47.480 --> 01:56.098
            >>SUNDAR PICHAI: Hi, everyone. Good morning.

            01:56.098 --> 01:57.280
            [Cheers and Applause]
            Welcome to Google I/O.

            01:57.280 --> 02:00.840
            It's great to have all of you with us. We have a few thousand

            02:00.840 --> 02:03.800
            developers with us here today at Shoreline.

            02:03.800 --> 02:06.560
            Millions more are joining virtually around the world.

            02:06.560 --> 02:09.120
            Thanks to everyone for being here.

            02:09.120 --> 02:13.800
            For those of you who haven't seen I/O before, it's basically Google's version of the Eras Tour,

            02:13.800 --> 02:16.500
            but with fewer costume changes.

            02:16.500 --> 02:20.400
            At Google, though, we are fully in our Gemini era.

            02:20.400 --> 02:25.200
            Before we get into it, I want to reflect on this moment we're in.

            02:25.200 --> 02:32.100
            We've been investing in AI for more than a decade, and innovating at every layer of the stack:

            02:32.100 --> 02:36.200
            Research, product, infrastructure. We're going to talk about it all today.

            02:36.200 --> 02:41.500
            Still, we are in the early days of the AI platform shift.
            """
        ),
        YouTubeTestPreset(
            id: "yt-gemini-demo",
            label: "Hands-on with Gemini — Official CC Timeline",
            url: "https://www.youtube.com/watch?v=UIZAiXYceBI&t=17s",
            title: "Hands-on with Gemini: Interacting with multimodal AI",
            channel: "Google",
            duration: 75,
            sampleTranscript: """
            00:17.417 --> 00:19.579
            >>MAN: All right. Testing Gemini.

            00:19.579 --> 00:22.273
            Here we go. Tell me what you see.

            00:22.273 --> 00:24.842
            >>GEMINI: I see you placing a piece of paper on the table.

            00:26.311 --> 00:27.885
            I see a squiggly line.

            00:29.054 --> 00:30.122
            >>MAN: What about now?

            00:30.122 --> 00:34.659
            >>GEMINI: The contour lines are smooth and flowing with no sharp angles or jagged edges.

            00:36.952 --> 00:38.621
            It looks like a bird to me.

            00:38.689 --> 00:40.440
            >>MAN: Hmm, what if I add this?

            00:41.467 --> 00:45.748
            >>GEMINI: The bird is swimming in the water. It has a long neck and beak. It is a duck.

            00:45.840 --> 00:46.648
            >>MAN: Yes!

            00:46.821 --> 00:52.994
            >>GEMINI: A duck is a type of waterfowl in the family Anatidae. Ducks are closely related to geese and swans.

            00:53.212 --> 00:57.112
            The duck appears to be blue. This is not a common color for ducks.

            00:57.500 --> 01:06.234
            However, there are some breeds of blue ducks. It is more common for ducks to be brown, black or white.
            """
        ),
        YouTubeTestPreset(
            id: "yt-ted-talk",
            label: "TEDx: How to sound smart (Will Stephen) — Official CC",
            url: "https://www.youtube.com/watch?v=8S0FDjFBj8o&t=19s",
            title: "How to sound smart in your TEDx Talk | Will Stephen",
            channel: "TEDx Talks",
            duration: 145,
            sampleTranscript: """
            00:19.514 --> 00:21.226
            >>WILL STEPHEN: Hear that?

            00:21.762 --> 00:24.027
            That's nothing.

            00:24.736 --> 00:29.816
            Which is what I, as a speaker at today's conference, have for you all.

            00:30.216 --> 00:37.407
            I have nothing. Nada. Zip. Zilch. Zippo.

            00:37.977 --> 00:43.688
            Nothing smart. Nothing inspirational. Nothing even remotely researched at all.

            00:43.688 --> 00:47.147
            I have absolutely nothing to say whatsoever.

            00:47.147 --> 00:52.178
            And yet, through my manner of speaking, I will make it seem like I do.

            00:53.238 --> 00:55.879
            Like what I am saying is brilliant.

            00:55.879 --> 01:01.769
            And maybe, just maybe, you will feel like you've learned something.

            01:02.789 --> 01:06.935
            Now, I'm going to get started with the opening. I'm going to make a lot of hand gestures.

            01:06.935 --> 01:11.803
            I'm going to do this with my right hand, I'm going to do this with my left. I'm going to adjust my glasses.

            01:11.803 --> 01:17.502
            And then I'm going to ask you all a question. By a show of hands, how many of you all have been asked a question before?

            01:18.490 --> 01:22.150
            Okay, great, I'm seeing some hands. And again, I have nothing here.

            01:23.260 --> 01:27.910
            Now, I'm gonna react to that and act like I'm telling you a personal anecdote.

            01:27.910 --> 01:36.113
            Something to break the tension. Something to endear myself a little bit. Something kind of embarrassing.

            01:38.257 --> 01:44.351
            And you guys are going to make an "aw" sound. It's true. It really happened.

            01:45.336 --> 01:55.122
            And now I'm going to bring it to a broader point. I'm going to really beckon. I'm going to make it intellectual. I'm going to bring it to this man right here.

            01:55.122 --> 02:07.502
            Now, what this man did was important, I'm sure. But I, for one, have no idea who he is. I simply googled image the word "Scientist."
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

    /// Cleans HTML entities (`&gt;`, `&nbsp;`, `&#39;`, etc.) and inline VTT `<c>` / `<00:00:...>` cue tags.
    public static func decodeCaptionText(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("• ") {
            text = String(text.dropFirst(2))
        }
        return text
    }

    /// Parses YouTube "Show transcript", SRT, or real WebVTT subtitles (including `>>SUNDAR PICHAI:` / `>>WOMAN:` cues)
    /// and merges fragmented 2-second caption cues into clean readable sentences.
    public static func parseTimedTranscript(_ raw: String) -> [TranscriptSegment] {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var rawItems: [(start: Double, end: Double?, text: String)] = []

        var i = 0
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            if line.isEmpty
                || line == "WEBVTT"
                || line.hasPrefix("Kind:")
                || line.hasPrefix("Language:")
                || line.hasPrefix("NOTE")
                || line.hasPrefix("STYLE")
                || Int(line) != nil {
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
                    let joined = decodeCaptionText(body.joined(separator: " "))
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
                    let clean = decodeCaptionText(parts[1])
                    if !clean.isEmpty {
                        rawItems.append((parseTimeToken(token), nil, clean))
                    }
                    i += 1
                    continue
                }
            }

            // Standalone timestamp followed by text line
            let solo = line.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            if isTimestampToken(solo), i + 1 < lines.count {
                let next = decodeCaptionText(lines[i + 1])
                if !next.isEmpty && !isTimestampToken(next) {
                    rawItems.append((parseTimeToken(solo), nil, next))
                    i += 2
                    continue
                }
            }

            i += 1
        }

        // Map real speaker names (`SUNDAR PICHAI`, `WOMAN`, `MAN`, `Speaker B`) to stable A/B/C IDs
        let defaults: [String: (VoiceGenderEstimate, Double)] = [
            "A": (.male, 124),
            "B": (.female, 216),
            "C": (.male, 142),
            "D": (.female, 204)
        ]

        var namedSpeakerToId: [String: (id: String, label: String, voice: VoiceGenderEstimate, pitch: Double)] = [:]
        var nextSpeakerIndex = 0
        var activeSpeaker: (id: String, label: String, voice: VoiceGenderEstimate, pitch: Double) = ("A", "Speaker A", .male, 124)

        func registerNamedSpeaker(_ rawName: String) -> (id: String, label: String, voice: VoiceGenderEstimate, pitch: Double) {
            let trimmedName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = trimmedName.lowercased()
            if let existing = namedSpeakerToId[key] {
                return existing
            }
            if key.hasPrefix("speaker "), trimmedName.count == 9, let letter = trimmedName.last?.uppercased(), letter >= "A", letter <= "Z" {
                let def = defaults[letter] ?? (.neutral, 172)
                let entry = (letter, "Speaker \(letter)", def.0, def.1)
                namedSpeakerToId[key] = entry
                return entry
            }
            let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
            let id = nextSpeakerIndex < letters.count ? String(letters[nextSpeakerIndex]) : "S\(nextSpeakerIndex + 1)"
            nextSpeakerIndex += 1
            let niceLabel = trimmedName == trimmedName.uppercased() ? trimmedName.capitalized : trimmedName
            let voice: VoiceGenderEstimate
            let pitch: Double
            if key.contains("woman") || key.contains("female") || key.contains("ms.") {
                voice = .female; pitch = 216
            } else if key.contains("man") || key.contains("male") || key.contains("mr.") || key.contains("sundar") {
                voice = .male; pitch = 124
            } else {
                let def = defaults[id] ?? (.neutral, 172)
                voice = def.0; pitch = def.1
            }
            let entry = (id, niceLabel, voice, pitch)
            namedSpeakerToId[key] = entry
            return entry
        }

        // Expand any mid-cue `>>` speaker turns into distinct chronological sub-items
        var expandedItems: [(start: Double, end: Double?, text: String, hadChevron: Bool)] = []
        for item in rawItems {
            let chunks = item.text.components(separatedBy: ">>")
            if chunks.count <= 1 {
                expandedItems.append((item.start, item.end, item.text, false))
            } else {
                for (cIdx, rawChunk) in chunks.enumerated() {
                    let trimmed = rawChunk.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty { continue }
                    expandedItems.append((item.start, item.end, trimmed, cIdx > 0))
                }
            }
        }

        // First expand raw items into tagged utterances, then merge short adjacent cues from the same speaker
        var parsed: [TranscriptSegment] = []

        for (idx, item) in expandedItems.enumerated() {
            let nextStart = idx + 1 < expandedItems.count ? expandedItems[idx + 1].start : nil
            let endTime = item.end ?? (nextStart.map { min(max(item.start + 1.5, $0 - 0.1), item.start + 18) } ?? (item.start + 8))
            var body = item.text
            var speakerChanged = item.hadChevron

            // Pure bracketed ambient event: [Cheers and Applause] or [Applause].
            if body.hasPrefix("[") && (body.hasSuffix("]") || body.hasSuffix("].")) {
                parsed.append(TranscriptSegment(
                    id: "yt-seg-\(parsed.count)",
                    startTime: item.start,
                    endTime: max(item.start + 1.5, endTime),
                    text: body,
                    confidence: 0.85,
                    speakerId: nil,
                    speakerLabel: "Ambient Audio",
                    voiceEstimate: nil,
                    pitchHz: nil,
                    kind: .ambientMotion
                ))
                continue
            }

            // Strip leading bracketed cue before spoken text (e.g. "[Cheers and Applause]. >>SUNDAR PICHAI: Hi")
            if body.hasPrefix("["), let closeIdx = body.firstIndex(of: "]") {
                let after = body[body.index(after: closeIdx)...]
                    .trimmingCharacters(in: CharacterSet(charactersIn: ". \t"))
                if !after.isEmpty {
                    let bracket = String(body[...closeIdx])
                    parsed.append(TranscriptSegment(
                        id: "yt-seg-\(parsed.count)",
                        startTime: item.start,
                        endTime: max(item.start + 1.0, item.start + 1.5),
                        text: bracket,
                        confidence: 0.85,
                        speakerId: nil,
                        speakerLabel: "Ambient Audio",
                        voiceEstimate: nil,
                        pitchHz: nil,
                        kind: .ambientMotion
                    ))
                    body = after
                }
            }

            // Handle YouTube `>>` speaker change prefix (e.g. ">>SUNDAR PICHAI: Hi" or ">> Next speaker")
            if body.hasPrefix(">>") {
                speakerChanged = true
                body = body.dropFirst(2).trimmingCharacters(in: .whitespaces)
            }

            // Extract named speaker prefix ("SUNDAR PICHAI: ...", "WOMAN: ...", "Speaker B: ...")
            if let colonRange = body.range(of: ":") ?? body.range(of: "：") {
                let candidate = String(body[..<colonRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                let rest = String(body[colonRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                let looksLikeSpeaker = !candidate.isEmpty
                    && candidate.count <= 28
                    && candidate.split(separator: " ").count <= 4
                    && (speakerChanged || candidate.lowercased().hasPrefix("speaker ") || candidate == candidate.uppercased())
                if looksLikeSpeaker && !rest.isEmpty {
                    activeSpeaker = registerNamedSpeaker(candidate)
                    body = rest
                    speakerChanged = true
                }
            }

            // Deduplicate rolling YouTube auto-caption prefix overlap with previous segment
            if let last = parsed.last,
               last.kind == .speech,
               !speakerChanged,
               last.speakerId == activeSpeaker.id,
               item.start - last.endTime <= 1.2 {
                if last.text.lowercased().hasSuffix(body.lowercased()) {
                    continue
                }
                let combinedDur = max(endTime, last.endTime) - last.startTime
                let lastEndsSentence = last.text.last.map { ".?!。？！".contains($0) } ?? false
                if combinedDur <= 14.0 && !(lastEndsSentence && combinedDur >= 5.0) {
                    var merged = last
                    merged.endTime = max(last.endTime, endTime)
                    merged.text = "\(last.text) \(body)".trimmingCharacters(in: .whitespaces)
                    parsed[parsed.count - 1] = merged
                    continue
                }
            }

            parsed.append(TranscriptSegment(
                id: "yt-seg-\(parsed.count)",
                startTime: item.start,
                endTime: max(item.start + 1.5, endTime),
                text: body,
                confidence: 0.94,
                speakerId: activeSpeaker.id,
                speakerLabel: activeSpeaker.label,
                voiceEstimate: activeSpeaker.voice,
                pitchHz: activeSpeaker.pitch,
                kind: .speech
            ))
        }

        return parsed
    }

    public static func buildSession(
        parsed: ParsedYouTubeURL,
        title: String,
        channelName: String = "YouTube",
        durationSeconds: Double? = nil,
        transcriptText: String = "",
        isPasskeyProtected: Bool = false
    ) -> RecordingSession {
        let segments = parseTimedTranscript(transcriptText)

        let maxEnd = segments.map(\.endTime).max() ?? 0
        let duration = max(durationSeconds ?? 0, maxEnd + 8, 120)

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
            localeIdentifier: "en-US",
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
        #if os(Linux)
        return nil
        #else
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
        #endif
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
