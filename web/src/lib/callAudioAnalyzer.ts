import { computeActivitySpikes, formatTimecode } from "@/lib/sampleSessions"
import { VoiceDiarizer, estimatePitchHz } from "@/lib/voiceDiarizer"
import { reconcileVoicePeople } from "@/lib/voicePersonRegistry"
import type {
  ActivityKind,
  ActivitySample,
  RecordingSession,
  SpeakerProfile,
  TranscriptSegment,
} from "@/types/revox"

export interface MonoPcmAnalysis {
  duration: number
  activitySamples: ActivitySample[]
  speakers: SpeakerProfile[]
}

/**
 * Pure PCM acoustic analyzer: computes real RMS/peak dBFS activity timeline (speech / motion / quiet)
 * and runs on-device autocorrelation F0 VoiceDiarizer to separate Caller/Callee speakers.
 */
export function analyzeMonoPcm(
  samples: Float32Array | number[],
  sampleRate: number,
  bucketCount = 140
): MonoPcmAnalysis {
  const totalSamples = samples.length
  if (totalSamples === 0 || sampleRate < 8000) {
    return { duration: 0, activitySamples: [], speakers: [] }
  }

  const duration = totalSamples / sampleRate
  const buckets = Math.max(
    20,
    Math.min(bucketCount, Math.floor(totalSamples / 64) || 20)
  )
  const chunkSize = Math.max(1, Math.floor(totalSamples / buckets))

  const metrics: Array<{
    time: number
    rmsDb: number
    peakDb: number
    zcr: number
    start: number
    len: number
  }> = []

  for (let b = 0; b < buckets; b += 1) {
    const start = b * chunkSize
    const end = Math.min(totalSamples, start + chunkSize)
    const len = end - start
    if (len <= 0) continue

    let sumSq = 0
    let peak = 0
    let zc = 0
    let prev = samples[start]
    for (let i = start; i < end; i += 1) {
      const v = samples[i]
      const a = Math.abs(v)
      if (a > peak) peak = a
      sumSq += v * v
      if ((v >= 0 && prev < 0) || (v < 0 && prev >= 0)) zc += 1
      prev = v
    }

    const rms = Math.sqrt(sumSq / len)
    const rmsDb = Math.max(-60, 20 * Math.log10(Math.max(rms, 1e-6)))
    const peakDb = Math.max(-60, 20 * Math.log10(Math.max(peak, 1e-6)))
    const zcr = zc / len
    metrics.push({ time: start / sampleRate, rmsDb, peakDb, zcr, start, len })
  }

  const sortedRms = metrics.map((m) => m.rmsDb).sort((a, b) => a - b)
  const floorIdx = Math.min(
    sortedRms.length - 1,
    Math.max(0, Math.floor(sortedRms.length * 0.2))
  )
  const noiseFloorDb =
    sortedRms.length > 0 ? Math.min(-32, sortedRms[floorIdx]) : -52

  const diarizer = new VoiceDiarizer()
  const bucketDuration = duration / Math.max(1, metrics.length)
  const activitySamples: ActivitySample[] = []

  for (let idx = 0; idx < metrics.length; idx += 1) {
    const m = metrics[idx]
    const snr = m.rmsDb - noiseFloorDb
    const level = Math.min(1, Math.max(0.05, (m.rmsDb + 60) / 54))

    let kind: ActivityKind = "quiet"
    if (snr > 12 && m.zcr >= 0.01 && m.zcr <= 0.35) {
      kind = "speech"
    } else if (snr > 6.5 || (m.peakDb - m.rmsDb > 11 && snr > 4.5)) {
      kind = "motion"
    }

    let speakerId: string | null = null
    if (kind === "speech") {
      const sliceLen = Math.min(m.len, 2048)
      const frame = new Float32Array(sliceLen)
      for (let i = 0; i < sliceLen; i += 1) {
        frame[i] = samples[m.start + i]
      }
      const pitch = estimatePitchHz(frame, sampleRate)
      if (pitch !== null) {
        const spk = diarizer.observe({
          pitchHz: pitch,
          brightness: m.zcr,
          duration: bucketDuration,
        })
        speakerId = spk.id
      }
    }

    activitySamples.push({
      id: idx,
      time: Number(m.time.toFixed(2)),
      rmsDb: Number(m.rmsDb.toFixed(1)),
      peakDb: Number(m.peakDb.toFixed(1)),
      level: Number(level.toFixed(3)),
      kind,
      speakerId,
    })
  }

  return {
    duration: Number(duration.toFixed(1)),
    activitySamples,
    speakers: diarizer.currentSpeakers(),
  }
}

/**
 * Decodes an uploaded Phone Call audio file (.m4a, .wav, .mp3, .webm) in the browser using Web Audio API
 * and produces a complete playable ReVox RecordingSession with real timeline & diarized speakers.
 */
export async function importCallAudioFileInBrowser(options: {
  file: File
  title?: string
  lockWithPasskey?: boolean
}): Promise<RecordingSession> {
  const arrayBuffer = await options.file.arrayBuffer()
  const AudioCtx =
    window.AudioContext ||
    (window as unknown as { webkitAudioContext: typeof AudioContext })
      .webkitAudioContext
  const ctx = new AudioCtx()
  let decoded: AudioBuffer
  try {
    decoded = await ctx.decodeAudioData(arrayBuffer.slice(0))
  } finally {
    await ctx.close().catch(() => undefined)
  }

  const mono = decoded.getChannelData(0)
  const analysis = analyzeMonoPcm(mono, decoded.sampleRate)
  const audioObjectUrl = URL.createObjectURL(options.file)
  const sessionId = `call-${Date.now()}`

  const spikes = computeActivitySpikes(
    sessionId,
    analysis.activitySamples,
    Math.max(1, analysis.duration)
  )

  const transcript: TranscriptSegment[] = spikes
    .slice(0, 24)
    .map((spike, idx) => {
      const spk = analysis.speakers.find((s) => s.id === spike.speakerId)
      return {
        id: `call-seg-${idx}`,
        startTime: spike.startTime,
        endTime: spike.endTime,
        text:
          spike.kind === "speech"
            ? `Detected call speech segment (${formatTimecode(spike.startTime)}–${formatTimecode(spike.endTime)}) — click to play.`
            : "[Call line / room ambient sound spike]",
        confidence: 0.9,
        speakerId: spk?.id ?? null,
        speakerLabel:
          spk?.displayName ?? (spike.kind === "speech" ? "Caller" : "Line Audio"),
        voiceEstimate: spk?.voiceEstimate ?? null,
        pitchHz: spk?.averagePitchHz ?? null,
        kind: spike.kind,
        isBookmarked: false,
      }
    })

  const baseName = options.file.name.replace(/\.[^.]+$/, "")
  const session: RecordingSession = {
    id: sessionId,
    title: options.title?.trim() || baseName || "Phone Call Recording",
    createdAt: new Date().toISOString(),
    duration: Math.max(1, analysis.duration),
    audioFileName: options.file.name,
    audioObjectUrl,
    localeIdentifier: "zh-TW",
    isSample: false,
    deviceName: "Phone Call Import",
    sourceKind: "phone_call",
    isPasskeyProtected: Boolean(options.lockWithPasskey),
    passkeyCredentialId: null,
    speakers: analysis.speakers,
    activitySamples: analysis.activitySamples,
    transcript,
    bookmarks: [],
  }

  return reconcileVoicePeople([session]).sessions[0]
}
