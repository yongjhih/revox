import { describe, expect, it } from "vitest"

import { AcousticActivityClassifier } from "@/lib/activityClassifier"
import { parseTimedTranscriptText } from "@/lib/youtubeInput"

describe("AcousticActivityClassifier & real Google Keynote VTT", () => {
  it("separates quiet floor, harmonic voiced speech, and percussive ambient movement", () => {
    const sr = 16000
    const len = Math.floor(sr * 0.2)
    const classifier = new AcousticActivityClassifier()

    const quiet = new Float32Array(len)
    for (let i = 0; i < len; i += 1) quiet[i] = Math.sin(i * 0.3) * 0.001
    expect(classifier.classify(quiet, sr).kind).toBe("quiet")

    const voiced = new Float32Array(len)
    for (let i = 0; i < len; i += 1) {
      const t = i / sr
      voiced[i] =
        0.28 * Math.sin(2 * Math.PI * 190 * t) +
        0.16 * Math.sin(2 * Math.PI * 570 * t) +
        0.1 * Math.sin(2 * Math.PI * 1140 * t)
    }
    const speechDec = classifier.classify(voiced, sr)
    expect(speechDec.kind).toBe("speech")
    expect(speechDec.voicing).toBeGreaterThan(0.7)
    expect(speechDec.pitchHz).not.toBeNull()

    for (let k = 0; k < 4; k += 1) classifier.classify(quiet, sr)
    expect(classifier.classify(quiet, sr).kind).toBe("quiet")

    let seed = 99n
    const knock = new Float32Array(len)
    for (let i = 0; i < Math.floor(0.025 * sr); i += 1) {
      seed = (seed * 6364136223846793005n + 1n) & 0xffffffffffffffffn
      const rand = Number((seed >> 33n) & 0x7fffffffn) / 0x7fffffff
      const env = Math.exp(-i / (0.006 * sr))
      knock[i] = (rand * 2 - 1) * 0.6 * env
    }
    expect(classifier.classify(knock, sr).kind).toBe("motion")
  })

  it("parses real Google I/O Keynote VTT with HTML entities and mid-cue speaker markers", () => {
    const vtt = `WEBVTT
Kind: captions
Language: en

00:00:00.000 --> 00:00:01.520
[Cheers and Applause].
&gt;&gt;WOMAN: Google’s ambitions in&nbsp;

00:00:01.520 --> 00:00:03.880
artificial intelligence.
&gt;&gt;MAN: Google launches Gemini,&nbsp;

00:01:47.480 --> 00:01:56.098
&gt;&gt;SUNDAR PICHAI:&nbsp;&nbsp;Hi, everyone.
Good morning.&nbsp;`

    const segs = parseTimedTranscriptText(vtt)
    expect(
      segs.some((s) => s.kind === "motion" && s.text.includes("Applause"))
    ).toBe(true)
    expect(
      segs.some(
        (s) => s.speakerLabel === "Woman" && s.voiceEstimate === "female"
      )
    ).toBe(true)
    expect(
      segs.some(
        (s) =>
          s.speakerLabel === "Man" &&
          s.voiceEstimate === "male" &&
          s.text.includes("Gemini")
      )
    ).toBe(true)
    expect(
      segs.some(
        (s) =>
          s.speakerLabel === "Sundar Pichai" && s.text.includes("Hi, everyone.")
      )
    ).toBe(true)
    expect(
      segs.some((s) => s.text.includes("&gt;") || s.text.includes("&nbsp;"))
    ).toBe(false)
  })
})
