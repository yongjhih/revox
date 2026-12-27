import { describe, expect, it } from "vitest"

import { SAMPLE_SESSIONS } from "@/lib/sampleSessions"
import {
  findRecordingsByPerson,
  reconcileVoicePeople,
  searchVoicePeople,
} from "@/lib/voicePersonRegistry"

describe("voicePersonRegistry (cross-recording speaker grouping)", () => {
  it("groups matching voices across distinct recordings into durable VoicePerson profiles", () => {
    const { sessions, people } = reconcileVoicePeople(SAMPLE_SESSIONS)

    // Sample 1 Speaker A (~122Hz male) + Sample 2 Speaker B (~129Hz male) should merge (~0.97 semitones)
    // Sample 1 Speaker B (~214Hz female) + Sample 2 Speaker A (~224Hz female) should merge (~0.79 semitones)
    expect(people.length).toBe(4)

    const multiSessionPeople = people.filter((p) => p.sessionIds.length === 2)
    expect(multiSessionPeople).toHaveLength(2)

    const maleRecurring = multiSessionPeople.find(
      (p) => p.voiceEstimate === "male"
    )
    const femaleRecurring = multiSessionPeople.find(
      (p) => p.voiceEstimate === "female"
    )
    expect(maleRecurring).toBeDefined()
    expect(femaleRecurring).toBeDefined()

    // Find recordings by recurring person
    const matches = findRecordingsByPerson(maleRecurring!.id, sessions)
    expect(matches).toHaveLength(2)
    expect(matches.map((m) => m.sessionId)).toContain("sample-arch-review")
    expect(matches.map((m) => m.sessionId)).toContain("sample-field-taipei")
  })

  it("propagates custom renamed person names across all matching sessions and supports search", () => {
    const first = reconcileVoicePeople(SAMPLE_SESSIONS)
    const target = first.people[0]
    const renamedSeed = first.people.map((p) =>
      p.id === target.id ? { ...p, name: "Alex Chen" } : p
    )

    const second = reconcileVoicePeople(first.sessions, renamedSeed)
    const alexMatches = searchVoicePeople("alex", second.people)
    expect(alexMatches).toHaveLength(1)
    expect(alexMatches[0].name).toBe("Alex Chen")

    const femaleMatches = searchVoicePeople("女聲", second.people)
    expect(femaleMatches.length).toBeGreaterThanOrEqual(1)

    // Verify renamed name propagated into transcript speaker labels
    const arch = second.sessions.find((s) => s.id === "sample-arch-review")!
    expect(arch.transcript.some((seg) => seg.speakerLabel === "Alex Chen")).toBe(
      true
    )
  })
})
