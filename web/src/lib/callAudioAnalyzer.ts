import { AcousticActivityClassifier } from "@/lib/activityClassifier"
import { computeActivitySpikes, formatTimecode } from "@/lib/sampleSessions"
import { analyzeSleepBreathingPcm } from "@/lib/sleepBreathingAnalyzer"
import { VoiceDiarizer } from "@/lib/voiceDiarizer"
import { reconcileVoicePeople } from "@/lib/voicePersonRegistry"
import type {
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
  const bucketDuration = duration / Math.max(1, buckets)

  // Pre-estimate quiet noise floor from the 15th percentile RMS
  const rmsValues: number[] = []
  for (let b = 0; b < buckets; b += 1) {
    const start = b * chunkSize
    const end = Math.min(totalSamples, start + chunkSize)
    const len = end - start
    if (len <= 0) continue
    let sumSq = 0
    for (let i = start; i < end; i += 1) {
      const v = samples[i]
      sumSq += v * v
    }
    rmsValues.push(
      Math.max(-60, 20 * Math.log10(Math.max(Math.sqrt(sumSq / len), 1e-6)))
    )
  }
  rmsValues.sort((a, b) => a - b)
  const floorIdx = Math.min(
    Math.max(0, rmsValues.length - 1),
    Math.floor(rmsValues.length * 0.15)
  )
  const initialFloor =
    rmsValues.length > 0 ? Math.min(-34, rmsValues[floorIdx]) : -52

  const classifier = new AcousticActivityClassifier(initialFloor)
  const diarizer = new VoiceDiarizer()
  const activitySamples: ActivitySample[] = []

  for (let b = 0; b < buckets; b += 1) {
    const start = b * chunkSize
    const end = Math.min(totalSamples, start + chunkSize)
    const len = end - start
    if (len <= 0) continue

    const slice =
      samples instanceof Float32Array
        ? samples.subarray(start, end)
        : samples.slice(start, end)
    const decision = classifier.classify(slice, sampleRate)

    let speakerId: string | null = null
    if (decision.kind === "speech" && decision.pitchHz !== null) {
      const spk = diarizer.observe({
        pitchHz: decision.pitchHz,
        brightness: decision.zcr,
        duration: bucketDuration,
      })
      speakerId = spk.id
    }

    activitySamples.push({
      id: activitySamples.length,
      time: Number((start / sampleRate).toFixed(2)),
      rmsDb: decision.rmsDb,
      peakDb: decision.peakDb,
      level: decision.level,
      kind: decision.kind,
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
  const sleepSummary = analyzeSleepBreathingPcm(mono, decoded.sampleRate)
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
    sleepReport:
      sleepSummary.snoreEvents.length > 0 ||
      sleepSummary.breathingPauses.length > 0
        ? sleepSummary
        : null,
    isPasskeyProtected: Boolean(options.lockWithPasskey),
    passkeyCredentialId: null,
    speakers: analysis.speakers,
    activitySamples: analysis.activitySamples,
    transcript,
    bookmarks: [],
  }

  return reconcileVoicePeople([session]).sessions[0]
}
