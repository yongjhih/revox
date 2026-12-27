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
  let activeSpeaker: string | null = null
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
        speakerId: activeSpeaker,
        label: activeSpeaker
          ? `Speaker ${activeSpeaker} · #${speechIndex}`
          : `Speech burst #${speechIndex}`,
      })
    } else {
      motionIndex += 1
      spikes.push({
        id: `${sessionId}-spike-${spikes.length}`,
        startTime,
        endTime,
        peakLevel: peak,
        kind: "motion",
        speakerId: null,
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
        activeSpeaker = null
        peak = 0
      }
    } else if (!activeKind) {
      activeKind = sample.kind
      activeSpeaker = sample.speakerId ?? null
      startIdx = i
      peak = sample.level
    } else if (activeKind === sample.kind) {
      peak = Math.max(peak, sample.level)
      if (!activeSpeaker && sample.speakerId) {
        activeSpeaker = sample.speakerId
      }
    } else {
      flush(Math.max(startIdx, i - 1))
      activeKind = sample.kind
      activeSpeaker = sample.speakerId ?? null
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
  speakerId?: string | null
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
      const level = Math.min(
        0.98,
        Math.max(0.32, match.energy * (0.72 + wave * 0.34))
      )
      const rmsDb = -58 + level * 46
      samples.push({
        id: i,
        time: Number(t.toFixed(2)),
        rmsDb: Number(rmsDb.toFixed(1)),
        peakDb: Number((rmsDb + 4.5).toFixed(1)),
        level: Number(level.toFixed(3)),
        kind: match.kind,
        speakerId: match.speakerId ?? null,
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
        speakerId: null,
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
    audioCaptureMode: "voice_isolation",
    channelCount: 1,
    location: {
      latitude: 25.0339,
      longitude: 121.5645,
      placeName: "Xinyi District Office",
      locality: "Taipei",
      administrativeArea: "Taipei City",
      country: "Taiwan",
      capturedAt: "2026-12-27T10:14:00+08:00",
    },
    isPasskeyProtected: false,
    passkeyCredentialId: null,
    speakers: [
      {
        id: "A",
        displayName: "Speaker A",
        voiceEstimate: "male",
        averagePitchHz: 122,
        speakingSeconds: 61,
        segmentCount: 2,
      },
      {
        id: "B",
        displayName: "Speaker B",
        voiceEstimate: "female",
        averagePitchHz: 214,
        speakingSeconds: 35,
        segmentCount: 1,
      },
      {
        id: "C",
        displayName: "Speaker C",
        voiceEstimate: "male",
        averagePitchHz: 141,
        speakingSeconds: 26,
        segmentCount: 1,
      },
    ],
    activitySamples: buildEnvelope(
      210,
      140,
      [
        { start: 10, end: 36, kind: "speech", energy: 0.84, speakerId: "A" },
        { start: 44, end: 52, kind: "motion", energy: 0.48 },
        { start: 58, end: 94, kind: "speech", energy: 0.91, speakerId: "B" },
        { start: 109, end: 118, kind: "motion", energy: 0.52 },
        { start: 122, end: 158, kind: "speech", energy: 0.87, speakerId: "A" },
        { start: 171, end: 198, kind: "speech", energy: 0.78, speakerId: "C" },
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
        speakerId: "A",
        speakerLabel: "Speaker A",
        voiceEstimate: "male",
        pitchHz: 122,
        kind: "speech",
        isBookmarked: false,
      },
      {
        id: "seg-2",
        startTime: 44.2,
        endTime: 51.6,
        text: "[Ambient movement — conference room door & notebook pages turning before Q&A]",
        confidence: 0.82,
        speakerId: null,
        speakerLabel: "Room Sensor",
        voiceEstimate: null,
        pitchHz: null,
        kind: "motion",
        isBookmarked: false,
      },
      {
        id: "seg-3",
        startTime: 58.0,
        endTime: 93.4,
        text: "On the timeline, we separate active speech bursts in vermilion from non-speech ambient spikes in amber, and cluster voices into Speaker A, B, and C with pitch-based gender estimates.",
        confidence: 0.95,
        speakerId: "B",
        speakerLabel: "Speaker B",
        voiceEstimate: "female",
        pitchHz: 214,
        kind: "speech",
        isBookmarked: true,
      },
      {
        id: "seg-4",
        startTime: 109.5,
        endTime: 117.8,
        text: "[Ambient movement — whiteboard marker & chair movement detected at -31 dBFS]",
        confidence: 0.79,
        speakerId: null,
        speakerLabel: "Room Sensor",
        voiceEstimate: null,
        pitchHz: null,
        kind: "motion",
        isBookmarked: false,
      },
      {
        id: "seg-5",
        startTime: 122.1,
        endTime: 157.5,
        text: "遠端控制透過區域網路 Bonjour 橋接靜態 GitHub Pages Webapp，同時在 mcp.html 註冊 WebMCP 工具，讓本機 AI 助手透過 ai-proxy 查詢逐字稿並跳轉至關鍵時間點。",
        confidence: 0.94,
        speakerId: "A",
        speakerLabel: "Speaker A",
        voiceEstimate: "male",
        pitchHz: 124,
        kind: "speech",
        isBookmarked: true,
      },
      {
        id: "seg-6",
        startTime: 171.2,
        endTime: 197.4,
        text: "Sensitive recordings can be locked individually with a Passkey so clicking to listen requires Face ID, Touch ID, or a WebAuthn passkey before audio or transcripts unlock.",
        confidence: 0.97,
        speakerId: "C",
        speakerLabel: "Speaker C",
        voiceEstimate: "male",
        pitchHz: 141,
        kind: "speech",
        isBookmarked: false,
      },
    ],
    bookmarks: [
      { id: "bm-1", time: 58.0, note: "Speaker diarization + timeline spec" },
      { id: "bm-2", time: 171.2, note: "Per-recording Passkey authorization" },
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
    audioCaptureMode: "voice_isolation",
    channelCount: 1,
    location: {
      latitude: 25.0329,
      longitude: 121.5297,
      placeName: "Yongkang Cafe",
      locality: "Da'an, Taipei",
      administrativeArea: "Taipei City",
      country: "Taiwan",
      capturedAt: "2026-12-26T16:40:00+08:00",
    },
    isPasskeyProtected: true,
    passkeyCredentialId: null,
    speakers: [
      {
        id: "A",
        displayName: "Speaker A",
        voiceEstimate: "female",
        averagePitchHz: 224,
        speakingSeconds: 65,
        segmentCount: 2,
      },
      {
        id: "B",
        displayName: "Speaker B",
        voiceEstimate: "male",
        averagePitchHz: 129,
        speakingSeconds: 39,
        segmentCount: 1,
      },
    ],
    activitySamples: buildEnvelope(
      185,
      140,
      [
        { start: 8, end: 42, kind: "speech", energy: 0.79, speakerId: "A" },
        { start: 56, end: 64, kind: "motion", energy: 0.56 },
        { start: 78, end: 118, kind: "speech", energy: 0.89, speakerId: "B" },
        { start: 136, end: 168, kind: "speech", energy: 0.82, speakerId: "A" },
      ],
      2.7
    ),
    transcript: [
      {
        id: "f-1",
        startTime: 8.2,
        endTime: 41.5,
        text: "在咖啡廳訪談時，手機放在桌上完全暗屏加上長按解鎖非常關鍵，而且這份訪談涉及受訪者隱私，設成 Passkey 上鎖後點開聆聽前會先驗證。",
        confidence: 0.95,
        speakerId: "A",
        speakerLabel: "Speaker A",
        voiceEstimate: "female",
        pitchHz: 224,
        kind: "speech",
        isBookmarked: true,
      },
      {
        id: "f-2",
        startTime: 56.0,
        endTime: 63.8,
        text: "[Ambient movement — espresso steam & cup placed on wooden table]",
        confidence: 0.81,
        speakerId: null,
        speakerLabel: "Room Sensor",
        voiceEstimate: null,
        pitchHz: null,
        kind: "motion",
        isBookmarked: false,
      },
      {
        id: "f-3",
        startTime: 78.4,
        endTime: 117.2,
        text: "事後整理逐字稿時，我會先看總共幾個人發言，再篩選 Speaker A 或 Speaker B 直接跳到關鍵段落聆聽。",
        confidence: 0.94,
        speakerId: "B",
        speakerLabel: "Speaker B",
        voiceEstimate: "male",
        pitchHz: 129,
        kind: "speech",
        isBookmarked: false,
      },
      {
        id: "f-4",
        startTime: 136.5,
        endTime: 167.8,
        text: "如果能直接請本機 AI 用 MCP 搜尋未上鎖的訪談並列出每位發言者比例，整理速度會快很多。",
        confidence: 0.96,
        speakerId: "A",
        speakerLabel: "Speaker A",
        voiceEstimate: "female",
        pitchHz: 222,
        kind: "speech",
        isBookmarked: true,
      },
    ],
    bookmarks: [
      { id: "bm-f1", time: 8.2, note: "Passkey & stealth interview feedback" },
      { id: "bm-f2", time: 136.5, note: "MCP speaker summary use case" },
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
    audioCaptureMode: "spatial_audio",
    channelCount: 2,
    location: {
      latitude: 25.0341,
      longitude: 121.5642,
      placeName: "Xinyi District Office",
      locality: "Taipei",
      administrativeArea: "Taipei City",
      country: "Taiwan",
      capturedAt: "2026-12-25T23:05:00+08:00",
    },
    sleepReport: {
      snoreEvents: [
        {
          id: "sn-1",
          startTime: 18.0,
          endTime: 19.6,
          peakDb: -21.0,
          lowBandRatio: 0.72,
          intensity: "moderate",
        },
        {
          id: "sn-2",
          startTime: 23.0,
          endTime: 24.8,
          peakDb: -18.5,
          lowBandRatio: 0.75,
          intensity: "moderate",
        },
        {
          id: "sn-3",
          startTime: 39.2,
          endTime: 41.0,
          peakDb: -11.4,
          lowBandRatio: 0.79,
          intensity: "loud",
        },
      ],
      breathingPauses: [
        {
          id: "bp-1",
          startTime: 24.8,
          endTime: 39.2,
          durationSeconds: 14.4,
          followedByRecoveryGasp: true,
          recoveryPeakDb: -11.4,
          severity: "elevated",
        },
      ],
      totalSnoreSeconds: 5.2,
      longestPauseSeconds: 14.4,
      pausesPerHour: 24.0,
    },
    isPasskeyProtected: false,
    passkeyCredentialId: null,
    speakers: [
      {
        id: "A",
        displayName: "Speaker A",
        voiceEstimate: "neutral",
        averagePitchHz: 174,
        speakingSeconds: 20,
        segmentCount: 1,
      },
    ],
    activitySamples: buildEnvelope(
      150,
      140,
      [
        { start: 18, end: 27, kind: "motion", energy: 0.58 },
        { start: 64, end: 76, kind: "motion", energy: 0.64 },
        { start: 94, end: 114, kind: "speech", energy: 0.77, speakerId: "A" },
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
        speakerId: null,
        speakerLabel: "Room Sensor",
        voiceEstimate: null,
        pitchHz: null,
        kind: "motion",
        isBookmarked: false,
      },
      {
        id: "n-2",
        startTime: 64.2,
        endTime: 75.5,
        text: "[Ambient movement — HVAC compressor kick-in + desk vibration spike]",
        confidence: 0.88,
        speakerId: null,
        speakerLabel: "Room Sensor",
        voiceEstimate: null,
        pitchHz: null,
        kind: "motion",
        isBookmarked: true,
      },
      {
        id: "n-3",
        startTime: 94.0,
        endTime: 113.6,
        text: "Voice calibration check at three meters from the iPad microphone. Background noise floor holds around minus fifty-four decibels.",
        confidence: 0.96,
        speakerId: "A",
        speakerLabel: "Speaker A",
        voiceEstimate: "neutral",
        pitchHz: 174,
        kind: "speech",
        isBookmarked: false,
      },
      {
        id: "n-4",
        startTime: 131.0,
        endTime: 138.8,
        text: "[Ambient movement — door latch closing cleanly]",
        confidence: 0.83,
        speakerId: null,
        speakerLabel: "Room Sensor",
        voiceEstimate: null,
        pitchHz: null,
        kind: "motion",
        isBookmarked: false,
      },
    ],
    bookmarks: [{ id: "bm-n1", time: 64.2, note: "HVAC spike timestamp" }],
  },
]
