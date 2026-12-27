import { describe, expect, it } from "vitest"

import { analyzeMonoPcm } from "@/lib/callAudioAnalyzer"

function synthesizeCallAudio(sampleRate = 16000): Float32Array {
  // 6 seconds: 0-1s quiet, 1-2.5s male caller (125Hz), 2.5-3.5s quiet, 3.5-5s female callee (220Hz), 5-6s quiet
  const total = sampleRate * 6
  const out = new Float32Array(total)
  for (let i = 0; i < total; i += 1) {
    const t = i / sampleRate
    if (t >= 1.0 && t < 2.5) {
      out[i] = 0.55 * Math.sin(2 * Math.PI * 125 * t)
    } else if (t >= 3.5 && t < 5.0) {
      out[i] = 0.55 * Math.sin(2 * Math.PI * 220 * t)
    } else {
      out[i] = 0.002 * Math.sin(2 * Math.PI * 60 * t)
    }
  }
  return out
}

describe("callAudioAnalyzer", () => {
  it("extracts real speech activity timeline and separates Caller/Callee speakers from PCM", () => {
    expect(analyzeMonoPcm([], 16000).duration).toBe(0)

    const pcm = synthesizeCallAudio(16000)
    const result = analyzeMonoPcm(pcm, 16000, 60)

    expect(result.duration).toBeCloseTo(6.0, 1)
    expect(result.activitySamples).toHaveLength(60)
    expect(
      result.activitySamples.some((s) => s.kind === "speech")
    ).toBe(true)
    expect(
      result.activitySamples.some((s) => s.kind === "quiet")
    ).toBe(true)

    // Caller (125Hz male) and Callee (220Hz female) separated into Speaker A and Speaker B
    expect(result.speakers).toHaveLength(2)
    expect(result.speakers.map((s) => s.voiceEstimate).sort()).toEqual([
      "female",
      "male",
    ])
  })
})
