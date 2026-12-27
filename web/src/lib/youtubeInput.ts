import { reconcileVoicePeople } from "@/lib/voicePersonRegistry"
import type {
  ActivitySample,
  RecordingSession,
  SpeakerProfile,
  TranscriptSegment,
  VoiceGenderEstimate,
} from "@/types/revox"

export interface ParsedYouTubeUrl {
  videoId: string
  canonicalUrl: string
  embedUrl: string
  startSeconds: number
}

export interface YouTubePreset {
  id: string
  label: string
  url: string
  title: string
  channel: string
  duration: number
  sampleTranscript: string
}

export const YOUTUBE_TEST_PRESETS: YouTubePreset[] = [
  {
    id: "yt-google-io",
    label: "Keynote Demo — Multi-Speaker Tech Talk",
    url: "https://www.youtube.com/watch?v=XEzRZ35urlk",
    title: "Google Keynote Audio Test (YouTube)",
    channel: "Google",
    duration: 180,
    sampleTranscript: `0:08 Speaker A: Welcome everyone to today's product architecture walkthrough. Let's look at how on-device audio transcription stays fast even completely offline.
0:34 [Applause and stage movement]
0:42 Speaker B: When you scrub across a long keynote or meeting, seeing exactly where active speech starts makes jumping to key answers instant.
1:18 Speaker A: We also track speaker transitions automatically so Speaker A, Speaker B, and Speaker C are separated clearly across sessions.
1:52 [Audience laughter and chair noise]
2:05 Speaker C: And with MCP Pages, your local assistant can search transcripts and jump right to the matching timestamp in the YouTube test session.`,
  },
  {
    id: "yt-ted-talk",
    label: "TED Talk — Clean Single-Speaker Speech",
    url: "https://www.youtube.com/watch?v=8S0FDjFBj8o",
    title: "Public Speaking Cadence Test (YouTube)",
    channel: "TED",
    duration: 165,
    sampleTranscript: `0:06 Speaker A: Good evening. Notice how natural pauses between ideas create clear quiet floors on the acoustic timeline.
0:38 [Audience reaction and room ambiance]
0:46 Speaker A: When you toggle Skip Silence during playback, ReVox jumps cleanly from one spoken phrase straight to the next.
1:24 Speaker A: You can also lock sensitive interview recordings individually with a Passkey before anyone can listen.
2:02 [Closing applause]`,
  },
  {
    id: "yt-podcast-bilingual",
    label: "Bilingual zh-TW / EN Interview Test",
    url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
    title: "Bilingual Podcast Voiceprint Test (YouTube)",
    channel: "Test Input",
    duration: 150,
    sampleTranscript: `0:05 Speaker A: 大家好，今天用這段 YouTube 測試輸入來驗證 ReVox 的時間軸同步跳轉與男女聲線分類。
0:32 Speaker B: 沒錯，點選下方任何一句逐字稿，上方的 YouTube 播放器就會直接跳到對應的秒數開始播放。
1:04 [Background music transition]
1:12 Speaker A: 我們也可以把這個測試檔案標記成 Passkey 保護，或讓 AI 透過 MCP 工具來搜尋關鍵字。
1:48 Speaker B: 跨錄音的人聲歸納也會把同一位講者在多段測試影片中的發言自動整理在一起。`,
  },
]

function parseTimeToken(raw: string): number {
  const trimmed = raw.trim().toLowerCase()
  if (/^\d+$/.test(trimmed)) return Number(trimmed)

  // Supports 1h2m3s, 2m15s, 90s
  const hmsMatch = trimmed.match(/^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?$/)
  if (hmsMatch && (hmsMatch[1] || hmsMatch[2] || hmsMatch[3])) {
    return (
      Number(hmsMatch[1] ?? 0) * 3600 +
      Number(hmsMatch[2] ?? 0) * 60 +
      Number(hmsMatch[3] ?? 0)
    )
  }

  // Supports HH:MM:SS(.ms) or MM:SS(.ms)
  const parts = trimmed.replace(",", ".").split(":").map(Number)
  if (parts.some((n) => Number.isNaN(n))) return 0
  if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2]
  if (parts.length === 2) return parts[0] * 60 + parts[1]
  return parts[0] ?? 0
}

export function parseYouTubeUrl(rawInput: string): ParsedYouTubeUrl | null {
  const trimmed = rawInput.trim()
  if (!trimmed) return null

  // Allow pasting bare 11-char video ID directly
  if (/^[A-Za-z0-9_-]{11}$/.test(trimmed)) {
    return {
      videoId: trimmed,
      canonicalUrl: `https://www.youtube.com/watch?v=${trimmed}`,
      embedUrl: `https://www.youtube-nocookie.com/embed/${trimmed}?enablejsapi=1&rel=0`,
      startSeconds: 0,
    }
  }

  let url: URL
  try {
    url = new URL(trimmed.startsWith("http") ? trimmed : `https://${trimmed}`)
  } catch {
    return null
  }

  const host = url.hostname.replace(/^www\./i, "").toLowerCase()
  let videoId: string | null = null

  if (host === "youtu.be") {
    videoId = url.pathname.split("/").filter(Boolean)[0] ?? null
  } else if (
    host === "youtube.com" ||
    host === "m.youtube.com" ||
    host === "music.youtube.com" ||
    host === "youtube-nocookie.com"
  ) {
    if (url.pathname === "/watch") {
      videoId = url.searchParams.get("v")
    } else {
      const segs = url.pathname.split("/").filter(Boolean)
      if (
        segs.length >= 2 &&
        ["embed", "shorts", "live", "v"].includes(segs[0])
      ) {
        videoId = segs[1]
      }
    }
  }

  if (!videoId || !/^[A-Za-z0-9_-]{11}$/.test(videoId)) {
    return null
  }

  const tParam = url.searchParams.get("t") ?? url.searchParams.get("start")
  const startSeconds = tParam ? parseTimeToken(tParam) : 0

  return {
    videoId,
    canonicalUrl: `https://www.youtube.com/watch?v=${videoId}`,
    embedUrl: `https://www.youtube-nocookie.com/embed/${videoId}?enablejsapi=1&rel=0`,
    startSeconds,
  }
}

export async function fetchYouTubeOEmbed(
  canonicalUrl: string,
  signal?: AbortSignal
): Promise<{ title: string; authorName: string } | null> {
  try {
    const endpoint = `https://www.youtube.com/oembed?url=${encodeURIComponent(canonicalUrl)}&format=json`
    const res = await fetch(endpoint, { signal })
    if (!res.ok) return null
    const data = (await res.json()) as {
      title?: string
      author_name?: string
    }
    return {
      title: data.title?.trim() || "YouTube Session",
      authorName: data.author_name?.trim() || "YouTube",
    }
  } catch {
    return null
  }
}

interface RawTimedLine {
  startTime: number
  endTime?: number
  text: string
}

/**
 * Parses YouTube "Show transcript" lines ("0:12 Hello"), SRT, or WebVTT subtitles into timed segments.
 */
export function parseTimedTranscriptText(raw: string): TranscriptSegment[] {
  const cleaned = raw.replace(/\r\n/g, "\n").trim()
  if (!cleaned) return []

  const lines = cleaned.split("\n")
  const items: RawTimedLine[] = []

  // Pattern 1: SRT / VTT cue range: "00:00:10,500 --> 00:00:15,200"
  const rangeRegex =
    /^(\d{1,2}:\d{2}(?::\d{2})?(?:[.,]\d{1,3})?)\s*-->\s*(\d{1,2}:\d{2}(?::\d{2})?(?:[.,]\d{1,3})?)/
  // Pattern 2: Inline timestamp: "0:12 Speaker A: text" or "[01:24] text"
  const inlineRegex = /^\[?(\d{1,2}:\d{2}(?::\d{2})?)\]?\s+(.*)$/
  // Pattern 3: Standalone timestamp line (YouTube copy-paste puts timestamp on its own line)
  const standaloneRegex = /^\[?(\d{1,2}:\d{2}(?::\d{2})?)\]?$/

  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i].trim()
    if (!line || line === "WEBVTT" || /^\d+$/.test(line)) continue

    const rangeMatch = line.match(rangeRegex)
    if (rangeMatch) {
      const startTime = parseTimeToken(rangeMatch[1])
      const endTime = parseTimeToken(rangeMatch[2])
      const bodyLines: string[] = []
      while (i + 1 < lines.length && lines[i + 1].trim() !== "") {
        i += 1
        bodyLines.push(lines[i].trim())
      }
      const text = bodyLines.join(" ").trim()
      if (text) items.push({ startTime, endTime, text })
      continue
    }

    const inlineMatch = line.match(inlineRegex)
    if (inlineMatch) {
      items.push({
        startTime: parseTimeToken(inlineMatch[1]),
        text: inlineMatch[2].trim(),
      })
      continue
    }

    const soloMatch = line.match(standaloneRegex)
    if (soloMatch && i + 1 < lines.length) {
      const startTime = parseTimeToken(soloMatch[1])
      const nextLine = lines[i + 1].trim()
      if (nextLine && !standaloneRegex.test(nextLine)) {
        i += 1
        items.push({ startTime, text: nextLine })
      }
    }
  }

  const speakerPitchDefaults: Record<
    string,
    { estimate: VoiceGenderEstimate; pitchHz: number }
  > = {
    A: { estimate: "male", pitchHz: 124 },
    B: { estimate: "female", pitchHz: 216 },
    C: { estimate: "male", pitchHz: 142 },
    D: { estimate: "female", pitchHz: 204 },
  }

  return items.map((item, idx) => {
    const nextStart = items[idx + 1]?.startTime
    const endTime =
      item.endTime ??
      (nextStart && nextStart > item.startTime + 1
        ? Math.min(nextStart - 0.3, item.startTime + 22)
        : item.startTime + 10)

    const isAmbient = /^\[.+\]$/.test(item.text)
    if (isAmbient) {
      return {
        id: `yt-seg-${idx}`,
        startTime: item.startTime,
        endTime: Math.max(item.startTime + 2, endTime),
        text: item.text,
        confidence: 0.85,
        speakerId: null,
        speakerLabel: "Ambient Audio",
        voiceEstimate: null,
        pitchHz: null,
        kind: "motion",
        isBookmarked: false,
      }
    }

    const spkMatch = item.text.match(/^Speaker\s+([A-Z])\s*[:：-]\s*(.*)$/i)
    const speakerId = spkMatch ? spkMatch[1].toUpperCase() : "A"
    const text = spkMatch ? spkMatch[2].trim() : item.text
    const defaults = speakerPitchDefaults[speakerId] ?? {
      estimate: "neutral" as const,
      pitchHz: 172,
    }

    return {
      id: `yt-seg-${idx}`,
      startTime: item.startTime,
      endTime: Math.max(item.startTime + 2, endTime),
      text,
      confidence: 0.93,
      speakerId,
      speakerLabel: `Speaker ${speakerId}`,
      voiceEstimate: defaults.estimate,
      pitchHz: defaults.pitchHz,
      kind: "speech",
      isBookmarked: false,
    }
  })
}

export function buildYouTubeTestSession(options: {
  parsed: ParsedYouTubeUrl
  title: string
  channelName?: string
  durationSeconds?: number
  transcriptText?: string
  isPasskeyProtected?: boolean
}): RecordingSession {
  const parsedSegments = options.transcriptText
    ? parseTimedTranscriptText(options.transcriptText)
    : []

  const fallbackSegments: TranscriptSegment[] =
    parsedSegments.length > 0
      ? parsedSegments
      : [
          {
            id: `yt-auto-0`,
            startTime: Math.max(0, options.parsed.startSeconds),
            endTime: Math.max(25, options.parsed.startSeconds + 25),
            text: `YouTube test input loaded (${options.parsed.videoId}). Click any bar on the timeline to seek the embedded YouTube player, or paste timed captions to map speech & speaker spikes.`,
            confidence: 0.95,
            speakerId: "A",
            speakerLabel: "Speaker A",
            voiceEstimate: "neutral",
            pitchHz: 170,
            kind: "speech",
            isBookmarked: false,
          },
        ]

  const maxEnd = fallbackSegments.reduce(
    (acc, seg) => Math.max(acc, seg.endTime),
    0
  )
  const duration = Math.max(options.durationSeconds ?? 0, maxEnd + 8, 60)

  // Synthesize deterministic acoustic activity timeline aligned to the timed speech/motion segments
  const bucketCount = 140
  const activitySamples: ActivitySample[] = []
  for (let i = 0; i < bucketCount; i += 1) {
    const t = (i / bucketCount) * duration
    const wave = Math.abs(Math.sin(i * 1.41) * Math.cos(i * 0.67))
    const activeSeg = fallbackSegments.find(
      (seg) => t >= seg.startTime && t <= seg.endTime
    )
    if (activeSeg) {
      const energy = activeSeg.kind === "speech" ? 0.84 : 0.52
      const level = Math.min(0.96, Math.max(0.32, energy * (0.72 + wave * 0.3)))
      const rmsDb = -58 + level * 46
      activitySamples.push({
        id: i,
        time: Number(t.toFixed(2)),
        rmsDb: Number(rmsDb.toFixed(1)),
        peakDb: Number((rmsDb + 4.2).toFixed(1)),
        level: Number(level.toFixed(3)),
        kind: activeSeg.kind,
        speakerId: activeSeg.speakerId ?? null,
      })
    } else {
      const level = 0.06 + wave * 0.08
      const rmsDb = -58 + level * 20
      activitySamples.push({
        id: i,
        time: Number(t.toFixed(2)),
        rmsDb: Number(rmsDb.toFixed(1)),
        peakDb: Number((rmsDb + 2).toFixed(1)),
        level: Number(level.toFixed(3)),
        kind: "quiet",
        speakerId: null,
      })
    }
  }

  // Derive speaker profiles from timed segments
  const speakerMap = new Map<string, SpeakerProfile>()
  for (const seg of fallbackSegments) {
    if (seg.kind !== "speech" || !seg.speakerId) continue
    const dur = Math.max(1, seg.endTime - seg.startTime)
    const prev = speakerMap.get(seg.speakerId)
    if (prev) {
      prev.speakingSeconds = Math.round((prev.speakingSeconds + dur) * 10) / 10
      prev.segmentCount += 1
    } else {
      speakerMap.set(seg.speakerId, {
        id: seg.speakerId,
        displayName: seg.speakerLabel,
        voiceEstimate: seg.voiceEstimate ?? "neutral",
        averagePitchHz: seg.pitchHz ?? 170,
        speakingSeconds: Math.round(dur * 10) / 10,
        segmentCount: 1,
      })
    }
  }

  const baseSession: RecordingSession = {
    id: `yt-${options.parsed.videoId}-${Date.now()}`,
    title: options.title,
    createdAt: new Date().toISOString(),
    duration: Math.round(duration),
    localeIdentifier: "zh-TW",
    isSample: false,
    deviceName: options.channelName
      ? `YouTube · ${options.channelName}`
      : "YouTube Input",
    youtubeVideoId: options.parsed.videoId,
    youtubeUrl: options.parsed.canonicalUrl,
    isPasskeyProtected: Boolean(options.isPasskeyProtected),
    passkeyCredentialId: null,
    speakers: [...speakerMap.values()].sort((a, b) => a.id.localeCompare(b.id)),
    activitySamples,
    transcript: fallbackSegments,
    bookmarks: [],
  }

  return reconcileVoicePeople([baseSession]).sessions[0]
}
