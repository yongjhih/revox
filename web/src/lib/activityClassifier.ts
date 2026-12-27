import type { ActivityKind } from "@/types/revox"

export interface FrameDecision {
  rmsDb: number
  peakDb: number
  level: number
  zcr: number
  voiceBandRatio: number
  voicing: number
  pitchHz: number | null
  kind: ActivityKind
}

/**
 * Real-world Voice Activity & Ambient Movement Detector (VAD) matching iOS AcousticActivityClassifier:
 * - Adaptive quiet noise floor (never creeps up during steady speech)
 * - 300–3400 Hz voice-band Biquad energy ratio
 * - Normalized autocorrelation harmonic voicing score (75–380 Hz)
 * - 550ms speech hangover so inter-syllable pauses don't flicker to movement/quiet
 */
export class AcousticActivityClassifier {
  private noiseFloorDb: number
  private speechHangoverRemaining = 0
  private motionHangoverRemaining = 0
  private observedFrames = 0

  constructor(initialNoiseFloorDb = -52) {
    this.noiseFloorDb = initialNoiseFloorDb
  }

  reset(initialNoiseFloorDb = -52): void {
    this.noiseFloorDb = initialNoiseFloorDb
    this.speechHangoverRemaining = 0
    this.motionHangoverRemaining = 0
    this.observedFrames = 0
  }

  classify(samples: Float32Array | number[], sampleRate: number): FrameDecision {
    const n = samples.length
    if (n === 0 || sampleRate < 8000) {
      return {
        rmsDb: -60,
        peakDb: -60,
        level: 0.04,
        zcr: 0,
        voiceBandRatio: 0,
        voicing: 0,
        pitchHz: null,
        kind: "quiet",
      }
    }

    const frameDuration = n / sampleRate
    let mean = 0
    for (let i = 0; i < n; i += 1) mean += samples[i]
    mean /= n

    let sumSq = 0
    let peak = 0
    let zeroCrossings = 0
    let prev = samples[0] - mean

    for (let i = 0; i < n; i += 1) {
      const x = samples[i] - mean
      const a = Math.abs(x)
      if (a > peak) peak = a
      sumSq += x * x
      if ((x >= 0 && prev < 0) || (x < 0 && prev >= 0)) zeroCrossings += 1
      prev = x
    }

    const rms = Math.sqrt(sumSq / n)
    const rmsDb = Math.max(-60, 20 * Math.log10(Math.max(rms, 1e-6)))
    const peakDb = Math.max(-60, 20 * Math.log10(Math.max(peak, 1e-6)))
    const crestFactor = peakDb - rmsDb
    const zcr = zeroCrossings / n

    const voiceBandRatio = computeVoiceBandRatio(samples, mean, sumSq, sampleRate)
    const { voicing, pitchHz } =
      rmsDb > -46
        ? computeVoicingAndPitch(samples, sampleRate)
        : { voicing: 0, pitchHz: null }

    this.observedFrames += 1
    if (this.observedFrames === 1) {
      this.noiseFloorDb = Math.min(-34, Math.max(-58, rmsDb))
    } else if (rmsDb < this.noiseFloorDb) {
      this.noiseFloorDb = this.noiseFloorDb * 0.72 + rmsDb * 0.28
    } else if (rmsDb < this.noiseFloorDb + 4.5 && voicing < 0.35) {
      this.noiseFloorDb = Math.min(-32, this.noiseFloorDb * 0.97 + rmsDb * 0.03)
    }

    const snr = rmsDb - this.noiseFloorDb
    const level = Math.min(1, Math.max(0.04, (rmsDb + 60) / 52))

    const strongHarmonicSpeech =
      snr >= 8 &&
      rmsDb > -44 &&
      (voicing >= 0.62 || (voicing >= 0.36 && voiceBandRatio >= 0.25)) &&
      zcr >= 0.008 &&
      zcr <= 0.38 &&
      crestFactor < 14

    const unvoicedFricativeSpeech =
      snr >= 10.5 &&
      rmsDb > -40 &&
      voiceBandRatio >= 0.45 &&
      zcr >= 0.02 &&
      zcr <= 0.42 &&
      crestFactor < 9.5

    const isTransientOrAmbient =
      (crestFactor >= 14 && snr >= 6 && rmsDb > -43) ||
      (crestFactor >= 10.5 && snr >= 6 && rmsDb > -43 && voicing < 0.38) ||
      (snr >= 8.5 && rmsDb > -41 && voicing < 0.3 && voiceBandRatio < 0.42)

    let kind: ActivityKind
    if (strongHarmonicSpeech || unvoicedFricativeSpeech) {
      kind = "speech"
      this.speechHangoverRemaining = 0.65
      this.motionHangoverRemaining = 0
    } else if (
      this.speechHangoverRemaining > 0 &&
      rmsDb > this.noiseFloorDb + 3 &&
      rmsDb > -48
    ) {
      kind = "speech"
      this.speechHangoverRemaining = Math.max(
        0,
        this.speechHangoverRemaining - frameDuration
      )
    } else {
      this.speechHangoverRemaining = Math.max(
        0,
        this.speechHangoverRemaining - frameDuration
      )
      if (isTransientOrAmbient) {
        kind = "motion"
        this.motionHangoverRemaining = 0.22
      } else if (
        this.motionHangoverRemaining > 0 &&
        snr >= 4.5 &&
        rmsDb > -45
      ) {
        kind = "motion"
        this.motionHangoverRemaining = Math.max(
          0,
          this.motionHangoverRemaining - frameDuration
        )
      } else {
        this.motionHangoverRemaining = 0
        kind = "quiet"
      }
    }

    return {
      rmsDb: Number(rmsDb.toFixed(1)),
      peakDb: Number(peakDb.toFixed(1)),
      level: Number(level.toFixed(3)),
      zcr,
      voiceBandRatio,
      voicing,
      pitchHz: kind === "speech" ? pitchHz : null,
      kind,
    }
  }
}

export function computeVoiceBandRatio(
  samples: Float32Array | number[],
  mean: number,
  totalEnergy: number,
  sampleRate: number
): number {
  if (totalEnergy <= 1e-10) return 0
  const fc = Math.min(850, sampleRate * 0.25)
  const q = 0.48
  const w0 = (2 * Math.PI * fc) / sampleRate
  const alpha = Math.sin(w0) / (2 * q)
  const cosW0 = Math.cos(w0)
  const a0 = 1 + alpha
  const b0 = alpha / a0
  const b2 = -alpha / a0
  const a1 = (-2 * cosW0) / a0
  const a2 = (1 - alpha) / a0

  let x1 = 0
  let x2 = 0
  let y1 = 0
  let y2 = 0
  let bandEnergy = 0
  for (let i = 0; i < samples.length; i += 1) {
    const x0 = samples[i] - mean
    const y0 = b0 * x0 + b2 * x2 - a1 * y1 - a2 * y2
    bandEnergy += y0 * y0
    x2 = x1
    x1 = x0
    y2 = y1
    y1 = y0
  }
  return Math.min(1, Math.max(0, bandEnergy / totalEnergy))
}

export function computeVoicingAndPitch(
  samples: Float32Array | number[],
  sampleRate: number
): { voicing: number; pitchHz: number | null } {
  const stride = Math.max(1, Math.round(sampleRate / 16000))
  const effRate = sampleRate / stride
  const maxPoints = Math.min(1024, Math.floor(samples.length / stride))
  if (maxPoints < 200) return { voicing: 0, pitchHz: null }

  // Center analysis window around the peak-energy sample and subtract LOCAL mean to prevent DC false voicing
  let peakIdx = Math.floor(samples.length / 2)
  let maxAbs = 0
  for (let i = 0; i < samples.length; i += 1) {
    const a = Math.abs(samples[i])
    if (a > maxAbs) {
      maxAbs = a
      peakIdx = i
    }
  }
  const span = maxPoints * stride
  const startSample = Math.min(
    Math.max(0, peakIdx - Math.floor(span / 2)),
    Math.max(0, samples.length - span)
  )
  const x = new Float64Array(maxPoints)
  let localMean = 0
  for (let i = 0; i < maxPoints; i += 1) {
    const v = samples[startSample + i * stride]
    x[i] = v
    localMean += v
  }
  localMean /= maxPoints
  let energy = 0
  for (let i = 0; i < maxPoints; i += 1) {
    x[i] -= localMean
    energy += x[i] * x[i]
  }
  if (energy <= 1e-6) return { voicing: 0, pitchHz: null }

  const minLag = Math.max(8, Math.floor(effRate / 480))
  const maxLag = Math.min(Math.floor(maxPoints / 2), Math.floor(effRate / 75))
  if (maxLag <= minLag) return { voicing: 0, pitchHz: null }

  let bestLag = 0
  let bestCorr = 0

  for (let lag = minLag; lag <= maxLag; lag += 1) {
    const limit = maxPoints - lag
    let dot = 0
    let e1 = 0
    let e2 = 0
    for (let i = 0; i < limit; i += 1) {
      const a = x[i]
      const b = x[i + lag]
      dot += a * b
      e1 += a * a
      e2 += b * b
    }
    const denom = Math.sqrt(e1 * e2)
    if (denom > 1e-9) {
      const corr = dot / denom
      if (corr > bestCorr) {
        bestCorr = corr
        bestLag = lag
      }
    }
  }

  return {
    voicing: Math.min(1, Math.max(0, bestCorr)),
    pitchHz: bestLag > 0 && bestCorr >= 0.35 ? effRate / bestLag : null,
  }
}
