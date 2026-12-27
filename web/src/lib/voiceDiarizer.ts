import type {
  ParticipantSummary,
  SpeakerProfile,
  VoiceGenderEstimate,
} from "@/types/revox"

export interface AcousticObservation {
  pitchHz: number
  brightness: number
  duration: number
}

interface ClusterState {
  id: string
  meanPitchHz: number
  meanBrightness: number
  totalDuration: number
  observationCount: number
}

export function formatVoiceGenderLabel(estimate: VoiceGenderEstimate): string {
  switch (estimate) {
    case "male":
      return "男聲"
    case "female":
      return "女聲"
    default:
      return "中性"
  }
}

export function classifyVoiceEstimate(pitchHz: number): VoiceGenderEstimate {
  if (!Number.isFinite(pitchHz) || pitchHz < 75 || pitchHz > 340) {
    return "neutral"
  }
  if (pitchHz < 165) return "male"
  if (pitchHz > 185) return "female"
  return "neutral"
}

export function estimatePitchHz(
  samples: Float32Array | number[],
  sampleRate: number
): number | null {
  if (samples.length < 512 || sampleRate < 8000) return null
  const n = Math.min(samples.length, 2048)

  let mean = 0
  for (let i = 0; i < n; i += 1) mean += samples[i]
  mean /= n

  const centered = new Float64Array(n)
  let energy = 0
  for (let i = 0; i < n; i += 1) {
    const v = samples[i] - mean
    centered[i] = v
    energy += v * v
  }
  if (energy <= 1e-5) return null

  const minLag = Math.max(8, Math.floor(sampleRate / 340))
  const maxLag = Math.min(Math.floor(n / 2), Math.floor(sampleRate / 75))
  if (minLag >= maxLag) return null

  let bestLag = -1
  let bestCorr = 0

  for (let lag = minLag; lag <= maxLag; lag += 1) {
    let num = 0
    let denomA = 0
    let denomB = 0
    const limit = n - lag
    for (let i = 0; i < limit; i += 1) {
      const a = centered[i]
      const b = centered[i + lag]
      num += a * b
      denomA += a * a
      denomB += b * b
    }
    const denom = Math.sqrt(denomA * denomB)
    if (denom <= 1e-9) continue
    const corr = num / denom
    if (corr > bestCorr) {
      bestCorr = corr
      bestLag = lag
    }
  }

  if (bestLag <= 0 || bestCorr < 0.45) return null
  const freq = sampleRate / bestLag
  return freq >= 75 && freq <= 340 ? Number(freq.toFixed(1)) : null
}

export function speakerLetter(index: number): string {
  const clamped = Math.max(0, Math.min(index, 25))
  return String.fromCharCode(65 + clamped)
}

export function summarizeParticipants(
  speakers: SpeakerProfile[]
): ParticipantSummary {
  const maleCount = speakers.filter((s) => s.voiceEstimate === "male").length
  const femaleCount = speakers.filter(
    (s) => s.voiceEstimate === "female"
  ).length
  const neutralCount = speakers.filter(
    (s) => s.voiceEstimate === "neutral"
  ).length
  const totalSpeakers = speakers.length

  if (totalSpeakers === 0) {
    return {
      totalSpeakers: 0,
      maleCount: 0,
      femaleCount: 0,
      neutralCount: 0,
      conciseLabel: "No speakers detected",
    }
  }

  const parts: string[] = []
  if (maleCount > 0) parts.push(`男 ${maleCount}`)
  if (femaleCount > 0) parts.push(`女 ${femaleCount}`)
  if (neutralCount > 0) parts.push(`中性 ${neutralCount}`)
  const breakdown = parts.length > 0 ? `（${parts.join(" · ")}）` : ""

  return {
    totalSpeakers,
    maleCount,
    femaleCount,
    neutralCount,
    conciseLabel: `${totalSpeakers} 位參與者${breakdown}`,
  }
}

export class VoiceDiarizer {
  private clusters: ClusterState[] = []
  private readonly maxSpeakers: number

  constructor(maxSpeakers = 12) {
    this.maxSpeakers = Math.max(1, Math.min(maxSpeakers, 26))
  }

  reset(): void {
    this.clusters = []
  }

  observe(obs: AcousticObservation): SpeakerProfile {
    const pitch = Math.min(Math.max(obs.pitchHz, 80), 330)
    const brightness = Math.min(Math.max(obs.brightness, 0), 1)
    const duration = Math.max(0.1, obs.duration)

    let bestIndex = -1
    let bestDistance = Number.POSITIVE_INFINITY

    for (let i = 0; i < this.clusters.length; i += 1) {
      const c = this.clusters[i]
      const semitoneDiff = Math.abs(
        12 * Math.log2(pitch / Math.max(c.meanPitchHz, 1))
      )
      const brightnessDiff = Math.abs(brightness - c.meanBrightness) * 10
      const distance = semitoneDiff + brightnessDiff * 0.45
      if (distance < bestDistance) {
        bestDistance = distance
        bestIndex = i
      }
    }

    if (
      bestIndex >= 0 &&
      (bestDistance <= 2.8 || this.clusters.length >= this.maxSpeakers)
    ) {
      const c = this.clusters[bestIndex]
      const n = c.observationCount
      c.meanPitchHz = (c.meanPitchHz * n + pitch) / (n + 1)
      c.meanBrightness = (c.meanBrightness * n + brightness) / (n + 1)
      c.totalDuration += duration
      c.observationCount += 1
      return this.toProfile(c)
    }

    const created: ClusterState = {
      id: speakerLetter(this.clusters.length),
      meanPitchHz: pitch,
      meanBrightness: brightness,
      totalDuration: duration,
      observationCount: 1,
    }
    this.clusters.push(created)
    return this.toProfile(created)
  }

  currentSpeakers(): SpeakerProfile[] {
    return this.clusters.map((c) => this.toProfile(c))
  }

  private toProfile(c: ClusterState): SpeakerProfile {
    return {
      id: c.id,
      displayName: `Speaker ${c.id}`,
      voiceEstimate: classifyVoiceEstimate(c.meanPitchHz),
      averagePitchHz: Math.round(c.meanPitchHz * 10) / 10,
      speakingSeconds: Math.round(c.totalDuration * 10) / 10,
      segmentCount: c.observationCount,
    }
  }
}
