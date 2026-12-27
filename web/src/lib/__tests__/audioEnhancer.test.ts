import { describe, expect, it } from "vitest"

import {
  buildCaptureAudioConstraints,
  formatCaptureModeLabel,
  getPlaybackDspSpec,
} from "@/lib/audioEnhancer"

describe("audioEnhancer", () => {
  it("builds proper capture constraints for Voice Focus, Standard, and Spatial Audio", () => {
    const voice = buildCaptureAudioConstraints("voice_isolation")
    expect(voice.noiseSuppression).toBe(true)
    expect(voice.echoCancellation).toBe(true)
    expect(voice.autoGainControl).toBe(true)

    const spatial = buildCaptureAudioConstraints("spatial_audio")
    expect(spatial.noiseSuppression).toBe(false)
    expect(spatial.channelCount).toEqual({ ideal: 2 })

    const standard = buildCaptureAudioConstraints("standard")
    expect(standard.noiseSuppression).toBe(false)
    expect(formatCaptureModeLabel("spatial_audio")).toBe("Spatial Audio")
    expect(formatCaptureModeLabel("voice_isolation")).toBe("Voice Focus")
  })

  it("produces distinct DSP filter curves for Voice Focus, Denoise, and Spatial 3D", () => {
    const original = getPlaybackDspSpec("original")
    expect(original.midGainDb).toBe(0)
    expect(original.spatialEnabled).toBe(false)

    const voiceFocus = getPlaybackDspSpec("voice_focus")
    expect(voiceFocus.highPassHz).toBeGreaterThanOrEqual(100)
    expect(voiceFocus.midGainDb).toBeGreaterThan(0)

    const denoise = getPlaybackDspSpec("noise_reduction")
    expect(denoise.highPassHz).toBeGreaterThan(voiceFocus.highPassHz)
    expect(denoise.lowPassHz).toBeLessThan(voiceFocus.lowPassHz)

    const spatial = getPlaybackDspSpec("spatial_stage")
    expect(spatial.spatialEnabled).toBe(true)
  })
})
