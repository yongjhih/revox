import { describe, expect, it } from "vitest"

import {
  SAMPLE_SESSIONS,
  computeActivityRatio,
  computeActivitySpikes,
  formatTimecode,
} from "@/lib/sampleSessions"
import type { ActivitySample } from "@/types/revox"

describe("sampleSessions utilities", () => {
  it("formats timecodes with and without tenths", () => {
    expect(formatTimecode(-4)).toBe("00:00")
    expect(formatTimecode(Number.NaN)).toBe("00:00")
    expect(formatTimecode(65.4)).toBe("01:05")
    expect(formatTimecode(65.4, true)).toBe("01:05.4")
    expect(formatTimecode(185.9, true)).toBe("03:05.9")
  })

  it("computes activity ratios accurately", () => {
    expect(computeActivityRatio([], "speech")).toBe(0)
    const samples: ActivitySample[] = [
      { id: 0, time: 0, rmsDb: -54, peakDb: -50, level: 0.1, kind: "quiet" },
      { id: 1, time: 1, rmsDb: -20, peakDb: -16, level: 0.8, kind: "speech" },
      { id: 2, time: 2, rmsDb: -19, peakDb: -15, level: 0.85, kind: "speech" },
      { id: 3, time: 3, rmsDb: -32, peakDb: -26, level: 0.45, kind: "motion" },
    ]
    expect(computeActivityRatio(samples, "speech")).toBe(50)
    expect(computeActivityRatio(samples, "motion")).toBe(25)
    expect(computeActivityRatio(samples, "quiet")).toBe(25)
  })

  it("extracts contiguous speech bursts and ambient movement spikes", () => {
    expect(computeActivitySpikes("empty", [], 10)).toEqual([])
    const samples: ActivitySample[] = [
      { id: 0, time: 0, rmsDb: -55, peakDb: -52, level: 0.08, kind: "quiet" },
      { id: 1, time: 2, rmsDb: -18, peakDb: -14, level: 0.82, kind: "speech" },
      { id: 2, time: 4, rmsDb: -16, peakDb: -12, level: 0.91, kind: "speech" },
      { id: 3, time: 6, rmsDb: -33, peakDb: -25, level: 0.54, kind: "motion" },
      { id: 4, time: 8, rmsDb: -54, peakDb: -51, level: 0.1, kind: "quiet" },
      { id: 5, time: 10, rmsDb: -21, peakDb: -17, level: 0.76, kind: "speech" },
    ]
    const spikes = computeActivitySpikes("s1", samples, 12)
    expect(spikes).toHaveLength(3)
    expect(spikes[0]).toMatchObject({
      kind: "speech",
      label: "Speech burst #1",
      startTime: 2,
      endTime: 6,
      peakLevel: 0.91,
    })
    expect(spikes[1]).toMatchObject({
      kind: "motion",
      label: "Ambient spike #1",
      startTime: 6,
      endTime: 8,
    })
    expect(spikes[2]).toMatchObject({
      kind: "speech",
      label: "Speech burst #2",
      startTime: 10,
      endTime: 12,
    })
  })

  it("ships clearly labeled sample sessions with transcripts and spikes", () => {
    expect(SAMPLE_SESSIONS.length).toBeGreaterThanOrEqual(3)
    for (const session of SAMPLE_SESSIONS) {
      expect(session.isSample).toBe(true)
      expect(session.title).toContain("(Sample)")
      expect(session.activitySamples.length).toBeGreaterThan(50)
      expect(session.transcript.length).toBeGreaterThan(0)
      const spikes = computeActivitySpikes(
        session.id,
        session.activitySamples,
        session.duration
      )
      expect(spikes.length).toBeGreaterThan(0)
    }
  })
})
