import { formatVoiceGenderLabel } from "@/lib/voiceDiarizer"
import type {
  PersonRecordingMatch,
  RecordingSession,
  VoiceGenderEstimate,
  VoicePerson,
} from "@/types/revox"

export const CROSS_RECORDING_SEMITONE_THRESHOLD = 2.2

function registersCompatible(
  a: VoiceGenderEstimate,
  b: VoiceGenderEstimate
): boolean {
  if (a === b) return true
  return a === "neutral" || b === "neutral"
}

function maxPersonNumber(people: VoicePerson[]): number {
  let maxVal = 0
  for (const p of people) {
    const n = Number(p.id.replace(/^person-/, ""))
    if (Number.isFinite(n) && n > maxVal) maxVal = n
  }
  return maxVal
}

/**
 * Reconciles per-recording Speaker A/B/C clusters into cross-recording VoicePerson identities.
 * Preserves user-renamed person names across all recordings where that voice appears.
 */
export function reconcileVoicePeople(
  sessions: RecordingSession[],
  existingPeople: VoicePerson[] = []
): { sessions: RecordingSession[]; people: VoicePerson[] } {
  const people: VoicePerson[] = existingPeople.map((p) => ({
    ...p,
    sessionIds: [],
    totalSpeakingSeconds: 0,
    totalSegments: 0,
  }))

  let nextNumericId = Math.max(people.length, maxPersonNumber(people)) + 1

  const updatedSessions = sessions.map((session) => {
    const localToPerson = new Map<string, VoicePerson>()
    const usedInSession = new Set<string>()

    const nextSpeakers = (session.speakers ?? []).map((spk) => {
      if (spk.averagePitchHz < 75) return spk

      let matchedIndex = -1
      if (spk.personId && !usedInSession.has(spk.personId)) {
        matchedIndex = people.findIndex((p) => p.id === spk.personId)
      }

      if (matchedIndex < 0) {
        let bestIdx = -1
        let bestDist = Number.POSITIVE_INFINITY
        for (let i = 0; i < people.length; i += 1) {
          const person = people[i]
          if (usedInSession.has(person.id)) continue
          if (!registersCompatible(spk.voiceEstimate, person.voiceEstimate)) {
            continue
          }
          const dist = Math.abs(
            12 * Math.log2(spk.averagePitchHz / Math.max(person.meanPitchHz, 1))
          )
          if (dist < bestDist) {
            bestDist = dist
            bestIdx = i
          }
        }
        if (bestIdx >= 0 && bestDist <= CROSS_RECORDING_SEMITONE_THRESHOLD) {
          matchedIndex = bestIdx
        }
      }

      let resolvedPerson: VoicePerson
      if (matchedIndex >= 0) {
        const p = people[matchedIndex]
        const prevWeight = Math.max(1, p.sessionIds.length)
        p.meanPitchHz =
          Math.round(
            ((p.meanPitchHz * prevWeight + spk.averagePitchHz) /
              (prevWeight + 1)) *
              10
          ) / 10
        if (!p.sessionIds.includes(session.id)) {
          p.sessionIds.push(session.id)
        }
        p.totalSpeakingSeconds =
          Math.round((p.totalSpeakingSeconds + spk.speakingSeconds) * 10) / 10
        p.totalSegments += spk.segmentCount
        if (session.createdAt > p.lastSeenAt) {
          p.lastSeenAt = session.createdAt
        }
        resolvedPerson = p
      } else {
        const num = nextNumericId
        nextNumericId += 1
        resolvedPerson = {
          id: `person-${num}`,
          code: `P${num}`,
          name: `Person ${num}`,
          voiceEstimate: spk.voiceEstimate,
          meanPitchHz: spk.averagePitchHz,
          meanBrightness:
            spk.voiceEstimate === "female"
              ? 0.14
              : spk.voiceEstimate === "male"
                ? 0.07
                : 0.1,
          sessionIds: [session.id],
          totalSpeakingSeconds: spk.speakingSeconds,
          totalSegments: spk.segmentCount,
          lastSeenAt: session.createdAt,
        }
        people.push(resolvedPerson)
      }

      usedInSession.add(resolvedPerson.id)
      localToPerson.set(spk.id, resolvedPerson)

      const defaultName = `Person ${resolvedPerson.code.slice(1)}`
      return {
        ...spk,
        personId: resolvedPerson.id,
        displayName:
          resolvedPerson.name !== defaultName
            ? resolvedPerson.name
            : spk.displayName,
      }
    })

    const nextTranscript = session.transcript.map((seg) => {
      const person = seg.speakerId ? localToPerson.get(seg.speakerId) : undefined
      if (!person) return seg
      const defaultName = `Person ${person.code.slice(1)}`
      return {
        ...seg,
        personId: person.id,
        speakerLabel:
          person.name !== defaultName ? person.name : seg.speakerLabel,
      }
    })

    return {
      ...session,
      speakers: nextSpeakers,
      transcript: nextTranscript,
    }
  })

  const activePeople = people
    .filter((p) => p.sessionIds.length > 0)
    .sort((a, b) => {
      if (a.sessionIds.length !== b.sessionIds.length) {
        return b.sessionIds.length - a.sessionIds.length
      }
      return b.totalSpeakingSeconds - a.totalSpeakingSeconds
    })

  return { sessions: updatedSessions, people: activePeople }
}

export function findRecordingsByPerson(
  personId: string,
  sessions: RecordingSession[]
): PersonRecordingMatch[] {
  const matches: PersonRecordingMatch[] = []
  for (const session of sessions) {
    const spk = (session.speakers ?? []).find((s) => s.personId === personId)
    if (!spk) continue
    const firstSeg = session.transcript.find(
      (t) => t.personId === personId || t.speakerId === spk.id
    )
    const firstSample = session.activitySamples.find(
      (a) => a.speakerId === spk.id
    )
    matches.push({
      id: `${personId}-${session.id}`,
      sessionId: session.id,
      sessionTitle: session.title,
      speakerId: spk.id,
      speakingSeconds: spk.speakingSeconds,
      firstTimestamp: firstSeg?.startTime ?? firstSample?.time ?? 0,
      isPasskeyProtected: Boolean(session.isPasskeyProtected),
    })
  }
  return matches
}

export function searchVoicePeople(
  query: string,
  people: VoicePerson[]
): VoicePerson[] {
  const q = query.trim().toLowerCase()
  if (!q) return people
  return people.filter(
    (p) =>
      p.name.toLowerCase().includes(q) ||
      p.code.toLowerCase().includes(q) ||
      p.id.toLowerCase().includes(q) ||
      p.voiceEstimate.toLowerCase().includes(q) ||
      formatVoiceGenderLabel(p.voiceEstimate).toLowerCase().includes(q)
  )
}
