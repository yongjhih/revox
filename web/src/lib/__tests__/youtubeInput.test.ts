import { describe, expect, it } from "vitest"

import {
  YOUTUBE_TEST_PRESETS,
  buildYouTubeTestSession,
  parseTimedTranscriptText,
  parseYouTubeUrl,
} from "@/lib/youtubeInput"

describe("youtubeInput", () => {
  it("parses standard watch, youtu.be, shorts, live, embed, and bare IDs with timestamps", () => {
    expect(
      parseYouTubeUrl("https://www.youtube.com/watch?v=XEzRZ35urlk&t=1m30s")
    ).toMatchObject({
      videoId: "XEzRZ35urlk",
      startSeconds: 90,
      canonicalUrl: "https://www.youtube.com/watch?v=XEzRZ35urlk",
    })

    expect(parseYouTubeUrl("https://youtu.be/8S0FDjFBj8o?t=42")).toMatchObject({
      videoId: "8S0FDjFBj8o",
      startSeconds: 42,
    })

    expect(
      parseYouTubeUrl("https://www.youtube.com/shorts/dQw4w9WgXcQ")
    ).toMatchObject({
      videoId: "dQw4w9WgXcQ",
      startSeconds: 0,
    })

    expect(parseYouTubeUrl("dQw4w9WgXcQ")).toMatchObject({
      videoId: "dQw4w9WgXcQ",
    })

    expect(parseYouTubeUrl("https://example.com/not-youtube")).toBeNull()
    expect(parseYouTubeUrl("")).toBeNull()
  })

  it("parses inline, standalone YouTube transcript, and SRT/VTT caption blocks", () => {
    const inline = parseTimedTranscriptText(
      YOUTUBE_TEST_PRESETS[0].sampleTranscript
    )
    expect(inline.length).toBe(6)
    expect(inline[0]).toMatchObject({
      startTime: 0,
      kind: "motion",
    })
    expect(inline[1]).toMatchObject({
      startTime: 1,
      speakerLabel: "Woman",
      voiceEstimate: "female",
      kind: "speech",
    })
    expect(inline[2]).toMatchObject({
      startTime: 3,
      speakerLabel: "Man",
      voiceEstimate: "male",
      kind: "speech",
    })
    expect(inline[3]).toMatchObject({
      startTime: 107,
      speakerLabel: "Sundar Pichai",
      kind: "speech",
    })

    const srt = parseTimedTranscriptText(`1
00:00:04,500 --> 00:00:09,000
Speaker A: Testing SRT import

2
00:00:12,000 --> 00:00:15,000
[Door shuts]`)
    expect(srt).toHaveLength(2)
    expect(srt[0].startTime).toBe(4.5)
    expect(srt[0].text).toBe("Testing SRT import")
    expect(srt[1].kind).toBe("motion")
  })

  it("builds a complete YouTube test RecordingSession with activity timeline and speakers", () => {
    const parsed = parseYouTubeUrl(YOUTUBE_TEST_PRESETS[0].url)!
    const session = buildYouTubeTestSession({
      parsed,
      title: YOUTUBE_TEST_PRESETS[0].title,
      channelName: YOUTUBE_TEST_PRESETS[0].channel,
      durationSeconds: YOUTUBE_TEST_PRESETS[0].duration,
      transcriptText: YOUTUBE_TEST_PRESETS[0].sampleTranscript,
      isPasskeyProtected: true,
    })

    expect(session.youtubeVideoId).toBe("XEzRZ35urlk")
    expect(session.isPasskeyProtected).toBe(true)
    expect(session.activitySamples).toHaveLength(140)
    expect(session.speakers.map((s) => s.id)).toEqual(["A", "B", "C"])
    expect(session.speakers[0].personId).toBeTruthy()
  })
})
