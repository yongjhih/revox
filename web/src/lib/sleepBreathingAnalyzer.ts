import type {
  ActivitySample,
  BreathingPauseEvent,
  RecordingSession,
  SleepBreathingSummary,
  SnoreEvent,
  SnoreIntensity,
} from "@/types/revox"

export interface SnoreFrame {
  time: number
  duration: number
  rmsDb: number
  peakDb: number
  lowBandRatio: number
  zcr: number
  isSnoreCandidate: boolean
}

/**
 * Real-time & offline acoustic Snoring and Breathing-Pause (>=10s apnea-indicator) analyzer.
 * Wellness acoustic indicator only — not a medical diagnosis.
 */
export class SleepBreathingAnalyzer {
  private frames: SnoreFrame[] = []
  private noiseFloorDb = -54

  reset(): void {
    this.frames = []
    this.noiseFloorDb = -54
  }

  observe(
    samples: Float32Array | number[],
    sampleRate: number,
    timestamp: number
  ): SnoreFrame {
    const n = samples.length
    if (n === 0 || sampleRate < 8000) {
      const empty: SnoreFrame = {
        time: timestamp,
        duration: 0.2,
        rmsDb: -60,
        peakDb: -60,
        lowBandRatio: 0,
        zcr: 0,
        isSnoreCandidate: false,
      }
      this.frames.push(empty)
      return empty
    }

    const dur = n / sampleRate
    let mean = 0
    for (let i = 0; i < n; i += 1) mean += samples[i]
    mean /= n

    let sumSq = 0
    let peak = 0
    let zc = 0
    let prev = samples[0] - mean
    for (let i = 0; i < n; i += 1) {
      const x = samples[i] - mean
      const a = Math.abs(x)
      if (a > peak) peak = a
      sumSq += x * x
      if ((x >= 0 && prev < 0) || (x < 0 && prev >= 0)) zc += 1
      prev = x
    }

    const rms = Math.sqrt(sumSq / n)
    const rmsDb = Math.max(-60, 20 * Math.log10(Math.max(rms, 1e-6)))
    const peakDb = Math.max(-60, 20 * Math.log10(Math.max(peak, 1e-6)))
    const zcr = zc / n
    const lowBandRatio = computeLowBandRatio(samples, mean, sumSq, sampleRate)

    if (this.frames.length === 0) {
      this.noiseFloorDb = Math.min(-36, Math.max(-58, rmsDb))
    } else if (rmsDb < this.noiseFloorDb) {
      this.noiseFloorDb = this.noiseFloorDb * 0.78 + rmsDb * 0.22
    } else if (rmsDb < this.noiseFloorDb + 3.5) {
      this.noiseFloorDb = Math.min(-35, this.noiseFloorDb * 0.97 + rmsDb * 0.03)
    }

    const snr = rmsDb - this.noiseFloorDb
    const isSnore =
      snr >= 7 && rmsDb > -44 && lowBandRatio >= 0.48 && zcr <= 0.14

    const frame: SnoreFrame = {
      time: timestamp,
      duration: dur,
      rmsDb: Number(rmsDb.toFixed(1)),
      peakDb: Number(peakDb.toFixed(1)),
      lowBandRatio,
      zcr,
      isSnoreCandidate: isSnore,
    }
    this.frames.push(frame)
    return frame
  }

  buildSummary(totalDuration: number): SleepBreathingSummary {
    const snores: SnoreEvent[] = []
    let activeStart: number | null = null
    let activeEnd = 0
    let activePeakDb = -60
    let lowBandSum = 0
    let activeCount = 0

    const flushSnore = () => {
      if (activeStart === null) return
      const dur = activeEnd - activeStart
      if (dur >= 0.45 && dur <= 5.0) {
        const intensity: SnoreIntensity =
          activePeakDb >= -14
            ? "loud"
            : activePeakDb >= -24
              ? "moderate"
              : "mild"
        snores.push({
          id: `snore-${snores.length}`,
          startTime: Number(activeStart.toFixed(1)),
          endTime: Number(activeEnd.toFixed(1)),
          peakDb: Number(activePeakDb.toFixed(1)),
          lowBandRatio: Number(
            (lowBandSum / Math.max(1, activeCount)).toFixed(2)
          ),
          intensity,
        })
      }
      activeStart = null
      activePeakDb = -60
      lowBandSum = 0
      activeCount = 0
    }

    for (const f of this.frames) {
      if (f.isSnoreCandidate) {
        if (activeStart !== null) {
          if (f.time - activeEnd <= 0.45) {
            activeEnd = f.time + f.duration
            activePeakDb = Math.max(activePeakDb, f.peakDb)
            lowBandSum += f.lowBandRatio
            activeCount += 1
          } else {
            flushSnore()
            activeStart = f.time
            activeEnd = f.time + f.duration
            activePeakDb = f.peakDb
            lowBandSum = f.lowBandRatio
            activeCount = 1
          }
        } else {
          activeStart = f.time
          activeEnd = f.time + f.duration
          activePeakDb = f.peakDb
          lowBandSum = f.lowBandRatio
          activeCount = 1
        }
      } else if (activeStart !== null && f.time - activeEnd > 0.45) {
        flushSnore()
      }
    }
    flushSnore()

    const pauses: BreathingPauseEvent[] = []
    for (let i = 0; i < snores.length - 1; i += 1) {
      const prevSnore = snores[i]
      const nextSnore = snores[i + 1]
      const gapStart = prevSnore.endTime
      const gapEnd = nextSnore.startTime
      const gapDuration = gapEnd - gapStart
      if (gapDuration < 10 || gapDuration > 90) continue

      const gapFrames = this.frames.filter(
        (f) => f.time >= gapStart + 0.4 && f.time <= gapEnd - 0.4
      )
      const quietFrames = gapFrames.filter(
        (f) => f.rmsDb < this.noiseFloorDb + 6.5
      )
      const quietRatio =
        gapFrames.length === 0 ? 1 : quietFrames.length / gapFrames.length
      if (quietRatio < 0.8) continue

      const recoveryWindow = this.frames.filter(
        (f) => f.time >= gapEnd - 0.3 && f.time <= gapEnd + 2.5
      )
      const recoveryPeak = recoveryWindow.reduce(
        (acc, f) => Math.max(acc, f.peakDb),
        nextSnore.peakDb
      )
      const hasRecoveryGasp =
        recoveryPeak >= -16 ||
        recoveryPeak - this.noiseFloorDb >= 28 ||
        nextSnore.intensity === "loud"

      pauses.push({
        id: `pause-${pauses.length}`,
        startTime: Number(gapStart.toFixed(1)),
        endTime: Number(gapEnd.toFixed(1)),
        durationSeconds: Number(gapDuration.toFixed(1)),
        followedByRecoveryGasp: hasRecoveryGasp,
        recoveryPeakDb: Number(recoveryPeak.toFixed(1)),
        severity: hasRecoveryGasp ? "elevated" : "notice",
      })
    }

    const totalSnoreSeconds = snores.reduce(
      (acc, s) => acc + Math.max(0, s.endTime - s.startTime),
      0
    )
    const longestPauseSeconds = pauses.reduce(
      (acc, p) => Math.max(acc, p.durationSeconds),
      0
    )
    const hours = Math.max(totalDuration / 3600, 1 / 60)
    const pausesPerHour =
      totalDuration >= 60
        ? Number((pauses.length / hours).toFixed(1))
        : pauses.length

    return {
      snoreEvents: snores,
      breathingPauses: pauses,
      totalSnoreSeconds: Number(totalSnoreSeconds.toFixed(1)),
      longestPauseSeconds: Number(longestPauseSeconds.toFixed(1)),
      pausesPerHour,
    }
  }
}

export function analyzeSleepBreathingPcm(
  samples: Float32Array | number[],
  sampleRate: number
): SleepBreathingSummary {
  const analyzer = new SleepBreathingAnalyzer()
  const step = Math.max(160, Math.floor(sampleRate * 0.2))
  for (let idx = 0; idx < samples.length; idx += step) {
    const end = Math.min(samples.length, idx + step)
    const slice =
      samples instanceof Float32Array
        ? samples.subarray(idx, end)
        : samples.slice(idx, end)
    analyzer.observe(slice, sampleRate, idx / sampleRate)
  }
  return analyzer.buildSummary(samples.length / Math.max(1, sampleRate))
}

/**
 * Fallback on-demand timeline scanner for recordings without a local PCM blob
 * (e.g. remote LAN summaries or sample sessions).
 */
export function analyzeSleepBreathingFromSamples(
  samples: ActivitySample[],
  duration: number
): SleepBreathingSummary {
  if (!samples.length) {
    return {
      snoreEvents: [],
      breathingPauses: [],
      totalSnoreSeconds: 0,
      longestPauseSeconds: 0,
      pausesPerHour: 0,
    }
  }
  const step = samples.length > 1 ? Math.max(0.2, samples[1].time - samples[0].time) : 0.5
  const snores: SnoreEvent[] = []
  let activeStart: number | null = null
  let activeEnd = 0
  let activePeak = -60

  const flush = () => {
    if (activeStart === null) return
    const dur = activeEnd - activeStart
    if (dur >= 0.45 && dur <= 5.5) {
      const intensity: SnoreIntensity =
        activePeak >= -14 ? "loud" : activePeak >= -24 ? "moderate" : "mild"
      snores.push({
        id: `snore-tl-${snores.length}`,
        startTime: Number(activeStart.toFixed(1)),
        endTime: Number(activeEnd.toFixed(1)),
        peakDb: Number(activePeak.toFixed(1)),
        lowBandRatio: 0.65,
        intensity,
      })
    }
    activeStart = null
    activePeak = -60
  }

  for (const s of samples) {
    if (s.kind === "motion" && s.rmsDb > -42) {
      if (activeStart === null) {
        activeStart = s.time
        activeEnd = s.time + step
        activePeak = s.peakDb
      } else if (s.time - activeEnd <= 0.6) {
        activeEnd = s.time + step
        activePeak = Math.max(activePeak, s.peakDb)
      } else {
        flush()
        activeStart = s.time
        activeEnd = s.time + step
        activePeak = s.peakDb
      }
    } else if (activeStart !== null && s.time - activeEnd > 0.6) {
      flush()
    }
  }
  flush()

  const pauses: BreathingPauseEvent[] = []
  for (let i = 0; i < snores.length - 1; i += 1) {
    const gapStart = snores[i].endTime
    const gapEnd = snores[i + 1].startTime
    const gapDur = gapEnd - gapStart
    if (gapDur < 10 || gapDur > 90) continue
    const inGap = samples.filter(
      (s) => s.time >= gapStart + 0.4 && s.time <= gapEnd - 0.4
    )
    const quietRatio =
      inGap.length === 0
        ? 1
        : inGap.filter((s) => s.kind === "quiet").length / inGap.length
    if (quietRatio < 0.8) continue
    const nextPeak = snores[i + 1].peakDb
    const hasGasp = nextPeak >= -16 || snores[i + 1].intensity === "loud"
    pauses.push({
      id: `pause-tl-${pauses.length}`,
      startTime: Number(gapStart.toFixed(1)),
      endTime: Number(gapEnd.toFixed(1)),
      durationSeconds: Number(gapDur.toFixed(1)),
      followedByRecoveryGasp: hasGasp,
      recoveryPeakDb: nextPeak,
      severity: hasGasp ? "elevated" : "notice",
    })
  }

  const totalSnoreSeconds = snores.reduce(
    (acc, s) => acc + Math.max(0, s.endTime - s.startTime),
    0
  )
  const longestPauseSeconds = pauses.reduce(
    (acc, p) => Math.max(acc, p.durationSeconds),
    0
  )
  const hours = Math.max(duration / 3600, 1 / 60)
  const pausesPerHour =
    duration >= 60 ? Number((pauses.length / hours).toFixed(1)) : pauses.length

  return {
    snoreEvents: snores,
    breathingPauses: pauses,
    totalSnoreSeconds: Number(totalSnoreSeconds.toFixed(1)),
    longestPauseSeconds: Number(longestPauseSeconds.toFixed(1)),
    pausesPerHour,
  }
}

/**
 * On-demand post-recording browser scan: decodes real PCM when `audioObjectUrl` is available,
 * otherwise runs timeline-based scan on `activitySamples`.
 */
export async function scanSessionSleepBreathing(
  session: RecordingSession
): Promise<SleepBreathingSummary> {
  if (session.audioObjectUrl && typeof window !== "undefined") {
    const AudioCtx =
      window.AudioContext ||
      (window as unknown as { webkitAudioContext?: typeof AudioContext })
        .webkitAudioContext
    if (AudioCtx) {
      try {
        const res = await fetch(session.audioObjectUrl)
        const buf = await res.arrayBuffer()
        const ctx = new AudioCtx()
        try {
          const decoded = await ctx.decodeAudioData(buf.slice(0))
          return analyzeSleepBreathingPcm(
            decoded.getChannelData(0),
            decoded.sampleRate
          )
        } finally {
          await ctx.close().catch(() => undefined)
        }
      } catch {
        // Fall through cleanly to timeline-based scan
      }
    }
  }
  return analyzeSleepBreathingFromSamples(
    session.activitySamples,
    session.duration
  )
}

export function computeLowBandRatio(
  samples: Float32Array | number[],
  mean: number,
  totalEnergy: number,
  sampleRate: number
): number {
  if (totalEnergy <= 1e-10) return 0
  const fc = Math.min(450, sampleRate * 0.2)
  const w0 = (2 * Math.PI * fc) / sampleRate
  const cosW0 = Math.cos(w0)
  const alpha = Math.sin(w0) / Math.SQRT2
  const a0 = 1 + alpha
  const b0 = ((1 - cosW0) / 2) / a0
  const b1 = (1 - cosW0) / a0
  const b2 = ((1 - cosW0) / 2) / a0
  const a1 = (-2 * cosW0) / a0
  const a2 = (1 - alpha) / a0

  let x1 = 0
  let x2 = 0
  let y1 = 0
  let y2 = 0
  let lowEnergy = 0
  for (let i = 0; i < samples.length; i += 1) {
    const x0 = samples[i] - mean
    const y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
    lowEnergy += y0 * y0
    x2 = x1
    x1 = x0
    y2 = y1
    y1 = y0
  }
  return Math.min(1, Math.max(0, lowEnergy / totalEnergy))
}
