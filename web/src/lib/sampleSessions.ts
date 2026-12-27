import type {
  ActivityKind,
  ActivitySample,
  ActivitySpike,
  RecordingSession,
} from "@/types/revox"

export function formatTimecode(seconds: number, showTenths = false): string {
  const clamped = Math.max(0, Number.isFinite(seconds) ? seconds : 0)
  const mins = Math.floor(clamped / 60)
  const secs = Math.floor(clamped % 60)
  const mm = String(mins).padStart(2, "0")
  const ss = String(secs).padStart(2, "0")
  if (showTenths) {
    const tenths = Math.floor((clamped % 1) * 10)
    return `${mm}:${ss}.${tenths}`
  }
  return `${mm}:${ss}`
}

export function computeActivityRatio(
  samples: ActivitySample[],
  kind: ActivityKind
): number {
  if (!samples.length) return 0
  let count = 0
  for (const s of samples) {
    if (s.kind === kind) count += 1
  }
  return Math.round((count / samples.length) * 100)
}

export function computeActivitySpikes(
  sessionId: string,
  samples: ActivitySample[],
  duration: number
): ActivitySpike[] {
  if (!samples.length) return []
  const spikes: ActivitySpike[] = []
  let activeKind: Exclude<ActivityKind, "quiet"> | null = null
  let startIdx = 0
  let peak = 0
  let speechIndex = 0
  let motionIndex = 0

  const flush = (endIdx: number) => {
    if (!activeKind) return
    const startTime = samples[startIdx].time
    const step = samples.length > 1 ? samples[1].time - samples[0].time : 1
    const endTime = Math.min(duration, samples[endIdx].time + step)
    if (activeKind === "speech") {
      speechIndex += 1
      spikes.push({
        id: `${sessionId}-spike-${spikes.length}`,
        startTime,
        endTime,
        peakLevel: peak,
        kind: "speech",
        label: `Speech burst #${speechIndex}`,
      })
    } else {
      motionIndex += 1
      spikes.push({
        id: `${sessionId}-spike-${spikes.length}`,
        startTime,
        endTime,
        peakLevel: peak,
        kind: "motion",
        label: `Ambient spike #${motionIndex}`,
      })
    }
  }

  for (let i = 0; i < samples.length; i += 1) {
    const sample = samples[i]
    if (sample.kind === "quiet") {
      if (activeKind) {
        flush(Math.max(startIdx, i - 1))
        activeKind = null
        peak = 0
      }
    } else if (!activeKind) {
      activeKind = sample.kind
      startIdx = i
      peak = sample.level
    } else if (activeKind === sample.kind) {
      peak = Math.max(peak, sample.level)
    } else {
      flush(Math.max(startIdx, i - 1))
      activeKind = sample.kind
      startIdx = i
      peak = sample.level
    }
  }

  if (activeKind) {
    flush(samples.length - 1)
  }

  return spikes
}

interface EnvelopeSpan {
  start: number
  end: number
  kind: Exclude<ActivityKind, "quiet">
  energy: number
}

function buildEnvelope(
  duration: number,
  bucketCount: number,
  spans: EnvelopeSpan[],
  seed: number
): ActivitySample[] {
  const samples: ActivitySample[] = []
  for (let i = 0; i < bucketCount; i += 1) {
    const t = (i / bucketCount) * duration
    const wave = Math.abs(Math.sin(i * 1.37 + seed) * Math.cos(i * 0.53 + seed))
    const match = spans.find((s) => t >= s.start && t <= s.end)
    if (match) {
      const level = Math.min(0.98, Math.max(0.32, match.energy * (0.72 + wave * 0.34)))
      const rmsDb = -58 + level * 46
      samples.push({
        id: i,
        time: Number(t.toFixed(2)),
        rmsDb: Number(rmsDb.toFixed(1)),
        peakDb: Number((rmsDb + 4.5).toFixed(1)),
        level: Number(level.toFixed(3)),
        kind: match.kind,
      })
    } else {
      const level = 0.06 + wave * 0.09
      const rmsDb = -58 + level * 22
      samples.push({
        id: i,
        time: Number(t.toFixed(2)),
        rmsDb: Number(rmsDb.toFixed(1)),
        peakDb: Number((rmsDb + 2.1).toFixed(1)),
        level: Number(level.toFixed(3)),
        kind: "quiet",
      })
    }
  }
  return samples
}

export const SAMPLE_SESSIONS: RecordingSession[] = [
  {
    id: "sample-arch-review",
    title: "Q4 Architecture Review (Sample)",
    createdAt: "2026-12-27T10:14:00+08:00",
    duration: 210,
    localeIdentifier: "zh-TW",
    isSample: true,
    deviceName: "iPhone Duo (Sample)",
    activitySamples: buildEnvelope(
      210,
      140,
      [
        { start: 10, end: 36, kind: "speech", energy: 0.84 },
        { start: 44, end: 52, kind: "motion", energy: 0.48 },
        { start: 58, end: 94, kind: "speech", energy: 0.91 },
        { start: 109, end: 118, kind: "motion", energy: 0.52 },
        { start: 122, end: 158, kind: "speech", energy: 0.87 },
        { start: 171, end: 198, kind: "speech", energy: 0.78 },
      ],
      1.2
    ),
    transcript: [
      {
        id: "seg-1",
        startTime: 10.4,
        endTime: 35.8,
        text: "今天先確認 ReVox 在 iPhone Duo 折疊展開與 iPad 分割視窗下的版面切換，錄音過程中預設啟動全黑暗屏模式，避免會議桌上螢幕發光干擾。",
        confidence: 0.96,
        speakerLabel: "Lead Engineer",
        kind: "speech",
        isBookmarked: false,
      },
      {
        id: "seg-2",
        startTime: 44.2,
        endTime: 51.6,
        text: "[Ambient movement — conference room door & notebook pages turning before Q&A]",
        confidence: 0.82,
        speakerLabel: "Room Sensor",
        kind: "motion",
        isBookmarked: false,
      },
      {
        id: "seg-3",
        startTime: 58.0,
        endTime: 93.4,
        text: "On the timeline, we separate active speech bursts in vermilion from non-speech ambient spikes in amber, so anyone scrubbing a two-hour session can jump directly to where someone started speaking.",
        confidence: 0.95,
        speakerLabel: "Product Design",
        kind: "speech",
        isBookmarked: true,
      },
      {
        id: "seg-4",
        startTime: 109.5,
        endTime: 117.8,
        text: "[Ambient movement — whiteboard marker & chair movement detected at -31 dBFS]",
        confidence: 0.79,
        speakerLabel: "Room Sensor",
        kind: "motion",
        isBookmarked: false,
      },
      {
        id: "seg-5",
        startTime: 122.1,
        endTime: 157.5,
        text: "遠端控制透過區域網路 Bonjour 橋接靜態 GitHub Pages Webapp，同時在 mcp.html 註冊 WebMCP 工具，讓本機 AI 助手透過 ai-proxy 查詢逐字稿並跳轉至關鍵時間點。",
        confidence: 0.94,
        speakerLabel: "Lead Engineer",
        kind: "speech",
        isBookmarked: true,
      },
      {
        id: "seg-6",
        startTime: 171.2,
        endTime: 197.4,
        text: "Let's keep mcp-key strictly out of localStorage and sessionStorage, relying on vendored ai-proxy handshake state so GitHub Pages origin isolation stays intact.",
        confidence: 0.97,
        speakerLabel: "Security Review",
        kind: "speech",
        isBookmarked: false,
      },
    ],
    bookmarks: [
      { id: "bm-1", time: 58.0, note: "Timeline color separation decision" },
      { id: "bm-2", time: 122.1, note: "LAN + MCP Pages bridge spec" },
    ],
  },
  {
    id: "sample-field-taipei",
    title: "Field Interview — Taipei (Sample)",
    createdAt: "2026-12-26T16:40:00+08:00",
    duration: 185,
    localeIdentifier: "zh-TW",
    isSample: true,
    deviceName: "iPhone 18 Pro (Sample)",
    activitySamples: buildEnvelope(
      185,
      140,
      [
        { start: 8, end: 42, kind: "speech", energy: 0.79 },
        { start: 56, end: 64, kind: "motion", energy: 0.56 },
        { start: 78, end: 118, kind: "speech", energy: 0.89 },
        { start: 136, end: 168, kind: "speech", energy: 0.82 },
      ],
      2.7
    ),
    transcript: [
      {
        id: "f-1",
        startTime: 8.2,
        endTime: 41.5,
        text: "在咖啡廳訪談時，手機放在桌上完全暗屏加上長按解鎖非常關鍵，不會不小心碰到就中斷背景錄音。",
        confidence: 0.95,
        speakerLabel: "Interviewee",
        kind: "speech",
        isBookmarked: true,
      },
      {
        id: "f-2",
        startTime: 56.0,
        endTime: 63.8,
        text: "[Ambient movement — espresso steam & cup placed on wooden table]",
        confidence: 0.81,
        speakerLabel: "Room Sensor",
        kind: "motion",
        isBookmarked: false,
      },
      {
        id: "f-3",
        startTime: 78.4,
        endTime: 117.2,
        text: "事後整理逐字稿時，我通常會開啟 Skip Silence，並直接點時間軸上紅色人聲區塊快速確認受訪者的原話。",
        confidence: 0.94,
        speakerLabel: "Researcher",
        kind: "speech",
        isBookmarked: false,
      },
      {
        id: "f-4",
        startTime: 136.5,
        endTime: 167.8,
        text: "如果能直接請本機 AI 用 MCP 搜尋這三場訪談中提到「離線」或「隱私」的片段並跳過去聽，整理速度會快很多。",
        confidence: 0.96,
        speakerLabel: "Interviewee",
        kind: "speech",
        isBookmarked: true,
      },
    ],
    bookmarks: [
      { id: "bm-f1", time: 8.2, note: "Stealth screen feedback" },
      { id: "bm-f2", time: 136.5, note: "MCP transcript search use case" },
    ],
  },
  {
    id: "sample-night-check",
    title: "Acoustic Room Check (Sample)",
    createdAt: "2026-12-25T23:05:00+08:00",
    duration: 150,
    localeIdentifier: "en-US",
    isSample: true,
    deviceName: "iPad Pro 13-inch (Sample)",
    activitySamples: buildEnvelope(
      150,
      140,
      [
        { start: 18, end: 27, kind: "motion", energy: 0.58 },
        { start: 64, end: 76, kind: "motion", energy: 0.64 },
        { start: 94, end: 114, kind: "speech", energy: 0.77 },
        { start: 131, end: 139, kind: "motion", energy: 0.49 },
      ],
      4.4
    ),
    transcript: [
      {
        id: "n-1",
        startTime: 18.0,
        endTime: 26.8,
        text: "[Ambient movement — hallway footsteps and distant elevator chime detected]",
        confidence: 0.85,
        speakerLabel: "Room Sensor",
        kind: "motion",
        isBookmarked: false,
      },
      {
        id: "n-2",
        startTime: 64.2,
        endTime: 75.5,
        text: "[Ambient movement — HVAC compressor kick-in + desk vibration spike]",
        confidence: 0.88,
        speakerLabel: "Room Sensor",
        kind: "motion",
        isBookmarked: true,
      },
      {
        id: "n-3",
        startTime: 94.0,
        endTime: 113.6,
        text: "Voice calibration check at three meters from the iPad microphone. Background noise floor holds around minus fifty-four decibels.",
        confidence: 0.96,
        speakerLabel: "Calibration Note",
        kind: "speech",
        isBookmarked: false,
      },
      {
        id: "n-4",
        startTime: 131.0,
        endTime: 138.8,
        text: "[Ambient movement — door latch closing cleanly]",
        confidence: 0.83,
        speakerLabel: "Room Sensor",
        kind: "motion",
        isBookmarked: false,
      },
    ],
    bookmarks: [{ id: "bm-n1", time: 64.2, note: "HVAC spike timestamp" }],
  },
]
