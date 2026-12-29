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
    label: "Google Keynote (Google I/O '24) — Official CC",
    url: "https://www.youtube.com/watch?v=XEzRZ35urlk&t=107s",
    title: "Google Keynote (Google I/O ‘24)",
    channel: "Google",
    duration: 185,
    sampleTranscript: `0:00 [Cheers and Applause]
0:01 >>WOMAN: Google's ambitions in artificial intelligence.
0:03 >>MAN: Google launches Gemini, the generative AI. And it's completely changing the way we work.
1:47 >>SUNDAR PICHAI: Hi, everyone. Good morning. Welcome to Google I/O. It's great to have all of you with us.
2:00 >>SUNDAR PICHAI: We have a few thousand developers with us here today at Shoreline. Millions more are joining virtually around the world. Thanks to everyone for being here.
2:16 >>SUNDAR PICHAI: At Google, though, we are fully in our Gemini era.`,
  },
  {
    id: "yt-gemini-demo",
    label: "Hands-on with Gemini — Official CC",
    url: "https://www.youtube.com/watch?v=UIZAiXYceBI&t=17s",
    title: "Hands-on with Gemini: Interacting with multimodal AI",
    channel: "Google",
    duration: 75,
    sampleTranscript: `0:17 >>MAN: All right. Testing Gemini. Here we go. Tell me what you see.
0:22 >>GEMINI: I see you placing a piece of paper on the table.
0:26 >>GEMINI: I see a squiggly line.
0:29 >>MAN: What about now?
0:30 >>GEMINI: The contour lines are smooth and flowing with no sharp angles or jagged edges.
0:36 >>GEMINI: It looks like a bird to me.
0:38 >>MAN: Hmm, what if I add this?
0:41 >>GEMINI: The bird is swimming in the water. It has a long neck and beak. It is a duck.`,
  },
  {
    id: "yt-ted-talk",
    label: "TEDx: How to sound smart (Will Stephen) — Official CC",
    url: "https://www.youtube.com/watch?v=8S0FDjFBj8o&t=19s",
    title: "How to sound smart in your TEDx Talk | Will Stephen",
    channel: "TEDx Talks",
    duration: 145,
    sampleTranscript: `0:19 >>WILL STEPHEN: Hear that? That's nothing.
0:24 >>WILL STEPHEN: Which is what I, as a speaker at today's conference, have for you all.
0:30 >>WILL STEPHEN: I have nothing. Nada. Zip. Zilch. Zippo.
1:02 >>WILL STEPHEN: Now, I'm going to get started with the opening. I'm going to make a lot of hand gestures.
1:23 >>WILL STEPHEN: Now, I'm gonna react to that and act like I'm telling you a personal anecdote.
1:45 >>WILL STEPHEN: And now I'm going to bring it to a broader point.`,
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

export function decodeCaptionText(raw: string): string {
  return raw
    .replace(/<[^>]+>/g, "")
    .replace(/&gt;/g, ">")
    .replace(/&lt;/g, "<")
    .replace(/&amp;/g, "&")
    .replace(/&nbsp;/g, " ")
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/\s+/g, " ")
    .trim()
}

export function parseYouTubeUrl(rawInput: string): ParsedYouTubeUrl | null {
  const trimmed = rawInput.trim()
  if (!trimmed) return null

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
 * Parses YouTube "Show transcript", SRT, or real WebVTT subtitles (including HTML entities and `>>SUNDAR PICHAI:` cues)
 * and merges fragmented 2-second caption cues into clean readable sentences.
 */
export function parseTimedTranscriptText(raw: string): TranscriptSegment[] {
  const cleaned = raw.replace(/\r\n/g, "\n").trim()
  if (!cleaned) return []

  const lines = cleaned.split("\n")
  const items: RawTimedLine[] = []

  const rangeRegex =
    /^(\d{1,2}:\d{2}(?::\d{2})?(?:[.,]\d{1,3})?)\s*-->\s*(\d{1,2}:\d{2}(?::\d{2})?(?:[.,]\d{1,3})?)/
  const inlineRegex = /^\[?(\d{1,2}:\d{2}(?::\d{2})?)\]?\s+(.*)$/
  const standaloneRegex = /^\[?(\d{1,2}:\d{2}(?::\d{2})?)\]?$/

  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i].trim()
    if (
      !line ||
      line === "WEBVTT" ||
      line.startsWith("Kind:") ||
      line.startsWith("Language:") ||
      line.startsWith("NOTE") ||
      line.startsWith("STYLE") ||
      /^\d+$/.test(line)
    ) {
      continue
    }

    const rangeMatch = line.match(rangeRegex)
    if (rangeMatch) {
      const startTime = parseTimeToken(rangeMatch[1])
      const endTime = parseTimeToken(rangeMatch[2])
      const bodyLines: string[] = []
      while (i + 1 < lines.length && lines[i + 1].trim() !== "") {
        i += 1
        bodyLines.push(lines[i].trim())
      }
      const text = decodeCaptionText(bodyLines.join(" "))
      if (text) items.push({ startTime, endTime, text })
      continue
    }

    const inlineMatch = line.match(inlineRegex)
    if (inlineMatch) {
      const text = decodeCaptionText(inlineMatch[2])
      if (text) {
        items.push({ startTime: parseTimeToken(inlineMatch[1]), text })
      }
      continue
    }

    const soloMatch = line.match(standaloneRegex)
    if (soloMatch && i + 1 < lines.length) {
      const startTime = parseTimeToken(soloMatch[1])
      const nextLine = decodeCaptionText(lines[i + 1])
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

  type SpeakerMeta = {
    id: string
    label: string
    estimate: VoiceGenderEstimate
    pitchHz: number
  }
  const namedSpeakers = new Map<string, SpeakerMeta>()
  let nextIdx = 0
  let activeSpeaker: SpeakerMeta = {
    id: "A",
    label: "Speaker A",
    estimate: "male",
    pitchHz: 124,
  }

  const resolveSpeaker = (rawName: string): SpeakerMeta => {
    const trimmed = rawName.trim()
    const key = trimmed.toLowerCase()
    const existing = namedSpeakers.get(key)
    if (existing) return existing

    const stdMatch = trimmed.match(/^Speaker\s+([A-Z])$/i)
    if (stdMatch) {
      const id = stdMatch[1].toUpperCase()
      const def = speakerPitchDefaults[id] ?? {
        estimate: "neutral" as const,
        pitchHz: 172,
      }
      const meta: SpeakerMeta = {
        id,
        label: `Speaker ${id}`,
        estimate: def.estimate,
        pitchHz: def.pitchHz,
      }
      namedSpeakers.set(key, meta)
      return meta
    }

    const letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    const id = nextIdx < letters.length ? letters[nextIdx] : `S${nextIdx + 1}`
    nextIdx += 1
    const label =
      trimmed === trimmed.toUpperCase()
        ? trimmed
            .toLowerCase()
            .replace(/\b\w/g, (ch) => ch.toUpperCase())
        : trimmed
    let estimate: VoiceGenderEstimate
    let pitchHz: number
    if (key.includes("woman") || key.includes("female")) {
      estimate = "female"
      pitchHz = 216
    } else if (
      key.includes("man") ||
      key.includes("male") ||
      key.includes("sundar")
    ) {
      estimate = "male"
      pitchHz = 124
    } else {
      const def = speakerPitchDefaults[id] ?? {
        estimate: "neutral" as const,
        pitchHz: 172,
      }
      estimate = def.estimate
      pitchHz = def.pitchHz
    }
    const meta: SpeakerMeta = { id, label, estimate, pitchHz }
    namedSpeakers.set(key, meta)
    return meta
  }

  const expanded: Array<{
    startTime: number
    endTime?: number
    text: string
    hadChevron: boolean
  }> = []
  for (const item of items) {
    const chunks = item.text.split(">>")
    if (chunks.length <= 1) {
      expanded.push({ ...item, hadChevron: false })
    } else {
      for (let c = 0; c < chunks.length; c += 1) {
        const trimmed = chunks[c].trim()
        if (!trimmed) continue
        expanded.push({
          startTime: item.startTime,
          endTime: item.endTime,
          text: trimmed,
          hadChevron: c > 0,
        })
      }
    }
  }

  const parsed: TranscriptSegment[] = []

  for (let idx = 0; idx < expanded.length; idx += 1) {
    const item = expanded[idx]
    const nextStart = expanded[idx + 1]?.startTime
    const endTime =
      item.endTime ??
      (nextStart && nextStart > item.startTime + 0.8
        ? Math.min(nextStart - 0.1, item.startTime + 18)
        : item.startTime + 8)

    let body = item.text
    let speakerChanged = item.hadChevron

    if (/^\[.+\]\.?$/.test(body)) {
      parsed.push({
        id: `yt-seg-${parsed.length}`,
        startTime: item.startTime,
        endTime: Math.max(item.startTime + 1.5, endTime),
        text: body,
        confidence: 0.85,
        speakerId: null,
        speakerLabel: "Ambient Audio",
        voiceEstimate: null,
        pitchHz: null,
        kind: "motion",
        isBookmarked: false,
      })
      continue
    }

    const leadingBracket = body.match(/^(\[[^\]]+\])\.?\s+(.+)$/)
    if (leadingBracket) {
      parsed.push({
        id: `yt-seg-${parsed.length}`,
        startTime: item.startTime,
        endTime: Math.max(item.startTime + 1, item.startTime + 1.5),
        text: leadingBracket[1],
        confidence: 0.85,
        speakerId: null,
        speakerLabel: "Ambient Audio",
        voiceEstimate: null,
        pitchHz: null,
        kind: "motion",
        isBookmarked: false,
      })
      body = leadingBracket[2].trim()
    }

    if (body.startsWith(">>")) {
      speakerChanged = true
      body = body.slice(2).trim()
    }

    const spkMatch = body.match(/^([^:：]{1,28})[:：]\s*(.+)$/)
    if (spkMatch) {
      const candidate = spkMatch[1].trim()
      const looksLikeSpeaker =
        candidate.split(/\s+/).length <= 4 &&
        (speakerChanged ||
          /^speaker\s+[A-Z]$/i.test(candidate) ||
          candidate === candidate.toUpperCase())
      if (looksLikeSpeaker) {
        activeSpeaker = resolveSpeaker(candidate)
        body = spkMatch[2].trim()
        speakerChanged = true
      }
    }

    const last = parsed[parsed.length - 1]
    if (
      last &&
      last.kind === "speech" &&
      !speakerChanged &&
      last.speakerId === activeSpeaker.id &&
      item.startTime - last.endTime <= 1.2
    ) {
      if (last.text.toLowerCase().endsWith(body.toLowerCase())) {
        continue
      }
      const combinedDur = Math.max(endTime, last.endTime) - last.startTime
      const lastEndsSentence = /[.?!。？！]$/.test(last.text)
      if (combinedDur <= 14 && !(lastEndsSentence && combinedDur >= 5)) {
        last.endTime = Math.max(last.endTime, endTime)
        last.text = `${last.text} ${body}`.trim()
        continue
      }
    }

    parsed.push({
      id: `yt-seg-${parsed.length}`,
      startTime: item.startTime,
      endTime: Math.max(item.startTime + 1.5, endTime),
      text: body,
      confidence: 0.94,
      speakerId: activeSpeaker.id,
      speakerLabel: activeSpeaker.label,
      voiceEstimate: activeSpeaker.estimate,
      pitchHz: activeSpeaker.pitchHz,
      kind: "speech",
      isBookmarked: false,
    })
  }

  return parsed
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
    localeIdentifier: "en-US",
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
