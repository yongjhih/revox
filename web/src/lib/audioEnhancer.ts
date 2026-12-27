import type { AudioCaptureMode, PlaybackEnhancementMode } from "@/types/revox"

/**
 * Builds standard MediaTrackConstraints matching ReVox's Voice Focus, Standard,
 * and Spatial Audio (stereo 2-channel) capture profiles.
 */
export function buildCaptureAudioConstraints(
  mode: AudioCaptureMode
): MediaTrackConstraints {
  switch (mode) {
    case "voice_isolation":
      return {
        echoCancellation: true,
        noiseSuppression: true,
        autoGainControl: true,
        channelCount: 1,
      }
    case "spatial_audio":
      return {
        echoCancellation: false,
        noiseSuppression: false,
        autoGainControl: false,
        channelCount: { ideal: 2 },
      }
    case "standard":
    default:
      return {
        echoCancellation: false,
        noiseSuppression: false,
        autoGainControl: true,
        channelCount: 1,
      }
  }
}

export function formatCaptureModeLabel(mode?: AudioCaptureMode): string {
  switch (mode) {
    case "voice_isolation":
      return "Voice Focus"
    case "spatial_audio":
      return "Spatial Audio"
    case "standard":
    default:
      return "Standard"
  }
}

export interface DspProfileSpec {
  highPassHz: number
  midFreqHz: number
  midGainDb: number
  lowPassHz: number
  spatialEnabled: boolean
  compressorThresholdDb: number
}

export function getPlaybackDspSpec(
  mode: PlaybackEnhancementMode
): DspProfileSpec {
  switch (mode) {
    case "voice_focus":
      return {
        highPassHz: 120,
        midFreqHz: 2600,
        midGainDb: 5.5,
        lowPassHz: 7600,
        spatialEnabled: false,
        compressorThresholdDb: -24,
      }
    case "noise_reduction":
      return {
        highPassHz: 165,
        midFreqHz: 480,
        midGainDb: -3.5,
        lowPassHz: 5600,
        spatialEnabled: false,
        compressorThresholdDb: -22,
      }
    case "spatial_stage":
      return {
        highPassHz: 90,
        midFreqHz: 3000,
        midGainDb: 2.5,
        lowPassHz: 18000,
        spatialEnabled: true,
        compressorThresholdDb: -18,
      }
    case "original":
    default:
      return {
        highPassHz: 20,
        midFreqHz: 1000,
        midGainDb: 0,
        lowPassHz: 20000,
        spatialEnabled: false,
        compressorThresholdDb: -6,
      }
  }
}

/**
 * Real-time Web Audio API playback enhancement graph:
 * HTMLAudioElement -> HighPass -> Peaking EQ -> LowPass -> DynamicsCompressor -> HRTF 3D Panner -> Destination
 */
export class PlaybackAudioEnhancer {
  private ctx: AudioContext | null = null
  private source: MediaElementAudioSourceNode | null = null
  private highPass: BiquadFilterNode | null = null
  private midEq: BiquadFilterNode | null = null
  private lowPass: BiquadFilterNode | null = null
  private compressor: DynamicsCompressorNode | null = null
  private panner: PannerNode | null = null
  private attachedEl: HTMLAudioElement | null = null

  attach(audioEl: HTMLAudioElement): void {
    if (this.attachedEl === audioEl && this.ctx) return
    const AudioCtx =
      window.AudioContext ||
      (window as unknown as { webkitAudioContext?: typeof AudioContext })
        .webkitAudioContext
    if (!AudioCtx) return

    try {
      const ctx = new AudioCtx()
      const source = ctx.createMediaElementSource(audioEl)
      const highPass = ctx.createBiquadFilter()
      highPass.type = "highpass"

      const midEq = ctx.createBiquadFilter()
      midEq.type = "peaking"
      midEq.Q.value = 1.1

      const lowPass = ctx.createBiquadFilter()
      lowPass.type = "lowpass"

      const compressor = ctx.createDynamicsCompressor()
      compressor.ratio.value = 3.5

      const panner = ctx.createPanner()
      panner.panningModel = "HRTF"
      panner.distanceModel = "inverse"
      panner.positionZ.value = -1

      source
        .connect(highPass)
        .connect(midEq)
        .connect(lowPass)
        .connect(compressor)
        .connect(panner)
        .connect(ctx.destination)

      this.ctx = ctx
      this.source = source
      this.highPass = highPass
      this.midEq = midEq
      this.lowPass = lowPass
      this.compressor = compressor
      this.panner = panner
      this.attachedEl = audioEl
    } catch {
      // Graceful no-op if browser forbids duplicate MediaElementAudioSourceNode
    }
  }

  applyMode(mode: PlaybackEnhancementMode, speakerId?: string | null): void {
    if (!this.ctx || !this.highPass || !this.midEq || !this.lowPass || !this.compressor || !this.panner) {
      return
    }
    if (this.ctx.state === "suspended") {
      this.ctx.resume().catch(() => undefined)
    }
    const spec = getPlaybackDspSpec(mode)
    const now = this.ctx.currentTime
    this.highPass.frequency.setTargetAtTime(spec.highPassHz, now, 0.03)
    this.midEq.frequency.setTargetAtTime(spec.midFreqHz, now, 0.03)
    this.midEq.gain.setTargetAtTime(spec.midGainDb, now, 0.03)
    this.lowPass.frequency.setTargetAtTime(spec.lowPassHz, now, 0.03)
    this.compressor.threshold.setTargetAtTime(spec.compressorThresholdDb, now, 0.03)

    if (spec.spatialEnabled) {
      const x =
        speakerId === "A"
          ? -1.1
          : speakerId === "B"
            ? 1.1
            : speakerId === "C"
              ? 0.0
              : -0.5
      this.panner.positionX.setTargetAtTime(x, now, 0.08)
      this.panner.positionY.setTargetAtTime(0.1, now, 0.08)
      this.panner.positionZ.setTargetAtTime(-1.2, now, 0.08)
    } else {
      this.panner.positionX.setTargetAtTime(0, now, 0.05)
      this.panner.positionY.setTargetAtTime(0, now, 0.05)
      this.panner.positionZ.setTargetAtTime(-1, now, 0.05)
    }
  }

  dispose(): void {
    this.source?.disconnect()
    this.ctx?.close().catch(() => undefined)
    this.ctx = null
    this.source = null
    this.attachedEl = null
  }
}
