import { describe, expect, it } from "vitest"

import {
  VoiceDiarizer,
  classifyVoiceEstimate,
  estimatePitchHz,
  formatVoiceGenderLabel,
  speakerLetter,
  summarizeParticipants,
} from "@/lib/voiceDiarizer"

function makeSineWave(freqHz: number, sampleRate: number, count = 1024): Float32Array {
  const out = new Float32Array(count)
  for (let i = 0; i < count; i += 1) {
    out[i] = 0.6 * Math.sin((2 * Math.PI * freqHz * i) / sampleRate)
  }
  return out
}

describe("voiceDiarizer", () => {
  it("estimates fundamental pitch (F0) for male and female sine signals", () => {
    const malePitch = estimatePitchHz(makeSineWave(125, 16000), 16000)
    const femalePitch = estimatePitchHz(makeSineWave(220, 16000), 16000)
    expect(malePitch).not.toBeNull()
    expect(femalePitch).not.toBeNull()
    expect(Math.abs((malePitch ?? 0) - 125)).toBeLessThan(3)
    expect(Math.abs((femalePitch ?? 0) - 220)).toBeLessThan(4)
    expect(estimatePitchHz(new Float32Array(1024), 16000)).toBeNull()
  })

  it("classifies male, female, and neutral voice pitch bands", () => {
    expect(classifyVoiceEstimate(122)).toBe("male")
    expect(classifyVoiceEstimate(218)).toBe("female")
    expect(classifyVoiceEstimate(175)).toBe("neutral")
    expect(classifyVoiceEstimate(40)).toBe("neutral")
    expect(formatVoiceGenderLabel("male")).toBe("男聲")
    expect(formatVoiceGenderLabel("female")).toBe("女聲")
    expect(formatVoiceGenderLabel("neutral")).toBe("中性")
    expect(speakerLetter(0)).toBe("A")
    expect(speakerLetter(2)).toBe("C")
  })

  it("clusters distinct speakers into A, B, C and summarizes participants", () => {
    const diarizer = new VoiceDiarizer()
    const a1 = diarizer.observe({ pitchHz: 118, brightness: 0.06, duration: 4 })
    const a2 = diarizer.observe({ pitchHz: 122, brightness: 0.07, duration: 5 })
    const b1 = diarizer.observe({ pitchHz: 215, brightness: 0.14, duration: 6 })
    const c1 = diarizer.observe({ pitchHz: 174, brightness: 0.10, duration: 3 })

    expect(a1.id).toBe("A")
    expect(a2.id).toBe("A")
    expect(b1.id).toBe("B")
    expect(c1.id).toBe("C")

    const speakers = diarizer.currentSpeakers()
    expect(speakers).toHaveLength(3)
    expect(speakers[0].voiceEstimate).toBe("male")
    expect(speakers[1].voiceEstimate).toBe("female")
    expect(speakers[2].voiceEstimate).toBe("neutral")

    const summary = summarizeParticipants(speakers)
    expect(summary.totalSpeakers).toBe(3)
    expect(summary.maleCount).toBe(1)
    expect(summary.femaleCount).toBe(1)
    expect(summary.neutralCount).toBe(1)
    expect(summary.conciseLabel).toBe("3 位參與者（男 1 · 女 1 · 中性 1）")

    diarizer.reset()
    expect(diarizer.currentSpeakers()).toEqual([])
    expect(summarizeParticipants([]).conciseLabel).toBe("No speakers detected")
  })
})
