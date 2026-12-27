import { describe, expect, it } from "vitest"

import {
  inferSpeechLocaleFromUiLanguage,
  prioritizedSpeechLocales,
  resolveSpeechLocale,
  resolveUiLanguage,
  t,
} from "@/lib/i18n"
import {
  analyzeSleepBreathingFromSamples,
  analyzeSleepBreathingPcm,
} from "@/lib/sleepBreathingAnalyzer"

describe("i18n (en/zh-TW/zh-CN/ja/ko) & SleepBreathingAnalyzer", () => {
  it("auto-detects UI language and infers priority speech recognition locale", () => {
    expect(resolveUiLanguage("auto", ["zh-Hant-TW", "en-US"])).toBe("zh-TW")
    expect(resolveUiLanguage("auto", ["zh-Hans-CN"])).toBe("zh-CN")
    expect(resolveUiLanguage("auto", ["ja-JP"])).toBe("ja")
    expect(resolveUiLanguage("auto", ["ko-KR"])).toBe("ko")
    expect(resolveUiLanguage("auto", ["fr-FR", "en-GB"])).toBe("en")

    expect(inferSpeechLocaleFromUiLanguage("zh-TW")).toBe("zh-TW")
    expect(inferSpeechLocaleFromUiLanguage("zh-CN")).toBe("zh-CN")
    expect(inferSpeechLocaleFromUiLanguage("ja")).toBe("ja-JP")
    expect(inferSpeechLocaleFromUiLanguage("ko")).toBe("ko-KR")
    expect(inferSpeechLocaleFromUiLanguage("en")).toBe("en-US")

    expect(resolveSpeechLocale("auto", "auto", ["ko-KR"])).toBe("ko-KR")
    expect(resolveSpeechLocale("en-US", "zh-TW")).toBe("en-US")

    const ordered = prioritizedSpeechLocales("ja")
    expect(ordered[0]).toBe("ja-JP")
    expect(ordered).toHaveLength(5)

    for (const lang of ["en", "zh-TW", "zh-CN", "ja", "ko"] as const) {
      expect(t("sleep.title", lang).length).toBeGreaterThan(2)
      expect(t("lan.connect_passkey", lang).length).toBeGreaterThan(2)
    }
  })

  it("detects snoring episodes and >=10s apnea-like breathing pause with recovery gasp", () => {
    const sr = 16000
    const totalSec = 38
    const total = sr * totalSec
    const pcm = new Float32Array(total)

    let seed = 77n
    for (let i = 0; i < total; i += 1) {
      seed = (seed * 6364136223846793005n + 1n) & 0xffffffffffffffffn
      const rand = Number((seed >> 33n) & 0x7fffffffn) / 0x7fffffff
      pcm[i] = (rand * 2 - 1) * 0.0012
    }

    const addSnore = (
      startSec: number,
      durSec: number,
      amp: number,
      freqHz: number
    ) => {
      const start = Math.floor(startSec * sr)
      const count = Math.floor(durSec * sr)
      for (let i = 0; i < count && start + i < total; i += 1) {
        const tm = i / sr
        const env = Math.sin((Math.PI * i) / count)
        const wave =
          Math.sin(2 * Math.PI * freqHz * tm) * 0.75 +
          Math.sin(2 * Math.PI * freqHz * 2 * tm) * 0.25
        pcm[start + i] += wave * amp * env
      }
    }

    addSnore(2.0, 1.4, 0.14, 110)
    addSnore(6.0, 1.4, 0.16, 105)
    addSnore(10.0, 1.4, 0.15, 115)
    // 14.2s silent breathing pause (11.4s -> 25.6s) followed by loud recovery gasp
    addSnore(25.6, 1.8, 0.42, 125)
    addSnore(30.2, 1.4, 0.16, 110)

    const report = analyzeSleepBreathingPcm(pcm, sr)
    expect(report.snoreEvents.length).toBeGreaterThanOrEqual(4)
    expect(report.totalSnoreSeconds).toBeGreaterThan(5)
    expect(report.breathingPauses).toHaveLength(1)
    expect(report.breathingPauses[0].durationSeconds).toBeGreaterThanOrEqual(12)
    expect(report.breathingPauses[0].followedByRecoveryGasp).toBe(true)
    expect(report.breathingPauses[0].severity).toBe("elevated")
  })

  it("supports on-demand post-recording timeline fallback scan", () => {
    const samples = Array.from({ length: 80 }, (_, i) => {
      const time = i * 0.5
      const isSnore1 = time >= 4 && time <= 5.5
      const isSnore2 = time >= 20 && time <= 22
      return {
        id: i,
        time,
        rmsDb: isSnore2 ? -18 : isSnore1 ? -26 : -56,
        peakDb: isSnore2 ? -11 : isSnore1 ? -20 : -55,
        level: isSnore2 ? 0.8 : 0.1,
        kind: (isSnore1 || isSnore2 ? "motion" : "quiet") as "motion" | "quiet",
      }
    })
    const report = analyzeSleepBreathingFromSamples(samples, 40)
    expect(report.snoreEvents).toHaveLength(2)
    expect(report.breathingPauses).toHaveLength(1)
    expect(report.breathingPauses[0].followedByRecoveryGasp).toBe(true)
  })
})
