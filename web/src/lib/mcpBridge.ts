import {
  clusterPlaces,
  findRecordingsByPlace,
  formatLocationLabel,
  searchPlaces,
} from "@/lib/placeRegistry"
import { computeActivitySpikes, formatTimecode } from "@/lib/sampleSessions"
import { analyzeSleepBreathingFromSamples } from "@/lib/sleepBreathingAnalyzer"
import { summarizeParticipants } from "@/lib/voiceDiarizer"
import {
  findRecordingsByPerson,
  reconcileVoicePeople,
  searchVoicePeople,
} from "@/lib/voicePersonRegistry"
import type { RecordingSession, VoicePerson } from "@/types/revox"

export const REVOX_MCP_CHANNEL = "revox-mcp-bridge"

export interface McpBridgeRequest {
  type: "revox:mcp-request"
  requestId: string
  tool: string
  input: Record<string, unknown>
}

export interface McpBridgeResponse {
  type: "revox:mcp-response"
  requestId: string
  ok: boolean
  result?: unknown
  error?: string
}

export interface McpBridgeHandlers {
  getSessions: () => RecordingSession[]
  getPeople?: () => VoicePerson[]
  getActiveSessionId: () => string
  getPlaybackTime: () => number
  isSessionLocked?: (session: RecordingSession) => boolean
  getStatus: () => {
    mode: string
    isRecording: boolean
    isPaused: boolean
    isStealthActive: boolean
    deviceName: string
    lanUrl: string
  }
  seekTo: (sessionId: string, timeSeconds: number) => boolean
  controlRecording: (
    action: "start" | "stop" | "pause" | "resume" | "toggle_stealth",
    options?: { title?: string; stealth?: boolean }
  ) => Promise<Record<string, unknown>>
  addBookmark: (
    sessionId: string,
    timeSeconds: number,
    note: string
  ) => { id: string; time: number; note: string } | null
  importYouTubeUrl?: (
    url: string,
    options?: { title?: string; transcriptText?: string }
  ) => Promise<Record<string, unknown>>
  onToolExecuted: (tool: string, summary: string) => void
}

export function attachReVoxMcpBridge(handlers: McpBridgeHandlers): () => void {
  if (typeof BroadcastChannel === "undefined") {
    return () => undefined
  }

  const channel = new BroadcastChannel(REVOX_MCP_CHANNEL)

  channel.onmessage = async (event: MessageEvent<McpBridgeRequest>) => {
    const msg = event.data
    if (!msg || msg.type !== "revox:mcp-request" || !msg.requestId) return

    const respond = (payload: Omit<McpBridgeResponse, "type" | "requestId">) => {
      const response: McpBridgeResponse = {
        type: "revox:mcp-response",
        requestId: msg.requestId,
        ...payload,
      }
      channel.postMessage(response)
    }

    const checkLocked = (session: RecordingSession) =>
      handlers.isSessionLocked
        ? handlers.isSessionLocked(session)
        : Boolean(session.isPasskeyProtected)

    try {
      const sessions = handlers.getSessions()
      const input = msg.input ?? {}

      switch (msg.tool) {
        case "list_recordings": {
          const items = sessions.map((s) => {
            const spikes = computeActivitySpikes(
              s.id,
              s.activitySamples,
              s.duration
            )
            const participants = summarizeParticipants(s.speakers ?? [])
            return {
              id: s.id,
              title: s.title,
              createdAt: s.createdAt,
              duration: s.duration,
              durationFormatted: formatTimecode(s.duration),
              deviceName: s.deviceName,
              audioCaptureMode: s.audioCaptureMode ?? "standard",
              channelCount: s.channelCount ?? 1,
              location: s.location
                ? {
                    label: formatLocationLabel(s.location),
                    placeName: s.location.placeName,
                    locality: s.location.locality,
                    latitude: s.location.latitude,
                    longitude: s.location.longitude,
                  }
                : null,
              isSample: s.isSample,
              isPasskeyProtected: Boolean(s.isPasskeyProtected),
              isLocked: checkLocked(s),
              participantCount: participants.totalSpeakers,
              participantSummary: participants.conciseLabel,
              locale: s.localeIdentifier,
              transcriptSegments: s.transcript.length,
              speechBursts: spikes.filter((x) => x.kind === "speech").length,
              motionSpikes: spikes.filter((x) => x.kind === "motion").length,
              bookmarks: s.bookmarks.length,
            }
          })
          handlers.onToolExecuted(
            "list_recordings",
            `Returned ${items.length} sessions`
          )
          respond({
            ok: true,
            result: {
              status: handlers.getStatus(),
              activeSessionId: handlers.getActiveSessionId(),
              recordings: items,
            },
          })
          break
        }

        case "list_people": {
          const query = String(input.query ?? "").trim()
          const allPeople =
            handlers.getPeople?.() ?? reconcileVoicePeople(sessions).people
          const matched = searchVoicePeople(query, allPeople)
          handlers.onToolExecuted(
            "list_people",
            `Returned ${matched.length} cross-recording voice profiles`
          )
          respond({
            ok: true,
            result: {
              query,
              totalPeople: matched.length,
              people: matched.map((p) => ({
                id: p.id,
                code: p.code,
                name: p.name,
                voiceEstimate: p.voiceEstimate,
                meanPitchHz: p.meanPitchHz,
                sessionCount: p.sessionIds.length,
                sessionIds: p.sessionIds,
                totalSpeakingSeconds: p.totalSpeakingSeconds,
              })),
            },
          })
          break
        }

        case "find_recordings_by_person": {
          const query = String(input.person ?? input.query ?? "").trim()
          const reconciled = handlers.getPeople
            ? { sessions, people: handlers.getPeople() }
            : reconcileVoicePeople(sessions)
          const matchedPeople = searchVoicePeople(query, reconciled.people)
          const person = matchedPeople[0]
          if (!person) {
            respond({
              ok: true,
              result: { query, found: false, recordings: [] },
            })
            return
          }
          const matches = findRecordingsByPerson(person.id, reconciled.sessions)
          const enriched = matches.map((m) => {
            const session = reconciled.sessions.find(
              (s) => s.id === m.sessionId
            )
            const locked = session ? checkLocked(session) : m.isPasskeyProtected
            const excerpts =
              !locked && session
                ? session.transcript
                    .filter(
                      (t) =>
                        t.personId === person.id || t.speakerId === m.speakerId
                    )
                    .slice(0, 3)
                    .map((t) => ({
                      timecode: formatTimecode(t.startTime, true),
                      startTime: t.startTime,
                      text: t.text,
                    }))
                : []
            return {
              ...m,
              firstTimecode: formatTimecode(m.firstTimestamp, true),
              locked,
              requiresPasskey: locked,
              excerpts,
            }
          })
          handlers.onToolExecuted(
            "find_recordings_by_person",
            `${person.name} -> ${enriched.length} recordings`
          )
          respond({
            ok: true,
            result: {
              query,
              found: true,
              person: {
                id: person.id,
                code: person.code,
                name: person.name,
                voiceEstimate: person.voiceEstimate,
                meanPitchHz: person.meanPitchHz,
              },
              recordings: enriched,
            },
          })
          break
        }

        case "list_places": {
          const query = String(input.query ?? "").trim()
          const allPlaces = clusterPlaces(sessions)
          const matched = searchPlaces(query, allPlaces)
          handlers.onToolExecuted(
            "list_places",
            `Returned ${matched.length} recording places`
          )
          respond({
            ok: true,
            result: {
              query,
              totalPlaces: matched.length,
              places: matched.map((p) => ({
                id: p.id,
                placeName: p.placeName,
                locality: p.locality,
                country: p.country ?? null,
                latitude: p.latitude,
                longitude: p.longitude,
                sessionCount: p.sessionIds.length,
                sessionIds: p.sessionIds,
                totalDuration: p.totalDuration,
              })),
            },
          })
          break
        }

        case "find_recordings_by_place": {
          const query = String(input.place ?? input.query ?? "").trim()
          const found = findRecordingsByPlace(query, sessions)
          if (!found.place) {
            respond({
              ok: true,
              result: { query, found: false, recordings: [] },
            })
            return
          }
          handlers.onToolExecuted(
            "find_recordings_by_place",
            `${found.place.placeName} -> ${found.recordings.length} recordings`
          )
          respond({
            ok: true,
            result: {
              query,
              found: true,
              place: found.place,
              recordings: found.recordings.map((s) => ({
                sessionId: s.id,
                title: s.title,
                duration: s.duration,
                durationFormatted: formatTimecode(s.duration),
                audioCaptureMode: s.audioCaptureMode ?? "standard",
                locked: checkLocked(s),
                participantSummary: summarizeParticipants(s.speakers ?? [])
                  .conciseLabel,
              })),
            },
          })
          break
        }

        case "get_speakers_summary": {
          const targetId =
            typeof input.sessionId === "string" && input.sessionId
              ? input.sessionId
              : handlers.getActiveSessionId()
          const session = sessions.find((s) => s.id === targetId)
          if (!session) {
            respond({ ok: false, error: `Session not found: ${targetId}` })
            return
          }
          const summary = summarizeParticipants(session.speakers ?? [])
          const totalSpeaking = (session.speakers ?? []).reduce(
            (acc, spk) => acc + spk.speakingSeconds,
            0
          )
          handlers.onToolExecuted(
            "get_speakers_summary",
            `${summary.totalSpeakers} speakers in ${session.title}`
          )
          respond({
            ok: true,
            result: {
              sessionId: session.id,
              title: session.title,
              isPasskeyProtected: Boolean(session.isPasskeyProtected),
              summary,
              speakers: (session.speakers ?? []).map((spk) => ({
                ...spk,
                speakingSharePct:
                  totalSpeaking > 0
                    ? Math.round((spk.speakingSeconds / totalSpeaking) * 100)
                    : 0,
              })),
            },
          })
          break
        }

        case "get_recording_details": {
          const targetId =
            typeof input.sessionId === "string" && input.sessionId
              ? input.sessionId
              : handlers.getActiveSessionId()
          const session = sessions.find((s) => s.id === targetId)
          if (!session) {
            respond({ ok: false, error: `Session not found: ${targetId}` })
            return
          }
          if (checkLocked(session)) {
            handlers.onToolExecuted(
              "get_recording_details",
              `Blocked (Passkey locked): ${session.title}`
            )
            respond({
              ok: true,
              result: {
                id: session.id,
                title: session.title,
                locked: true,
                requiresPasskey: true,
                participantSummary: summarizeParticipants(
                  session.speakers ?? []
                ),
                message:
                  "This recording is protected by a Passkey. Unlock it interactively in ReVox before AI transcript access.",
              },
            })
            return
          }
          const spikes = computeActivitySpikes(
            session.id,
            session.activitySamples,
            session.duration
          )
          handlers.onToolExecuted(
            "get_recording_details",
            `Inspected ${session.title}`
          )
          respond({
            ok: true,
            result: {
              id: session.id,
              title: session.title,
              duration: session.duration,
              deviceName: session.deviceName,
              isSample: session.isSample,
              speakers: session.speakers,
              participantSummary: summarizeParticipants(session.speakers ?? []),
              bookmarks: session.bookmarks,
              activitySpikes: spikes,
              transcript: session.transcript,
            },
          })
          break
        }

        case "search_transcripts": {
          const query = String(input.query ?? "").trim().toLowerCase()
          const matches: Array<{
            sessionId: string
            sessionTitle: string
            segmentId: string
            startTime: number
            timecode: string
            speakerId?: string | null
            speakerLabel: string
            voiceEstimate?: string | null
            kind: string
            text: string
          }> = []
          let skippedLockedCount = 0

          for (const s of sessions) {
            if (checkLocked(s)) {
              skippedLockedCount += 1
              continue
            }
            for (const seg of s.transcript) {
              if (
                !query ||
                seg.text.toLowerCase().includes(query) ||
                seg.speakerLabel.toLowerCase().includes(query)
              ) {
                matches.push({
                  sessionId: s.id,
                  sessionTitle: s.title,
                  segmentId: seg.id,
                  startTime: seg.startTime,
                  timecode: formatTimecode(seg.startTime, true),
                  speakerId: seg.speakerId ?? null,
                  speakerLabel: seg.speakerLabel,
                  voiceEstimate: seg.voiceEstimate ?? null,
                  kind: seg.kind,
                  text: seg.text,
                })
              }
            }
          }
          handlers.onToolExecuted(
            "search_transcripts",
            `Query "${query || "*"}" -> ${matches.length} hits`
          )
          respond({
            ok: true,
            result: {
              query,
              count: matches.length,
              skippedLockedSessions: skippedLockedCount,
              matches,
            },
          })
          break
        }

        case "get_activity_spikes": {
          const targetId =
            typeof input.sessionId === "string" && input.sessionId
              ? input.sessionId
              : handlers.getActiveSessionId()
          const kindFilter =
            input.kind === "speech" || input.kind === "motion"
              ? input.kind
              : "all"
          const session = sessions.find((s) => s.id === targetId)
          if (!session) {
            respond({ ok: false, error: `Session not found: ${targetId}` })
            return
          }
          const spikes = computeActivitySpikes(
            session.id,
            session.activitySamples,
            session.duration
          ).filter((sp) => kindFilter === "all" || sp.kind === kindFilter)

          handlers.onToolExecuted(
            "get_activity_spikes",
            `${spikes.length} ${kindFilter} spikes in ${session.title}`
          )
          respond({
            ok: true,
            result: {
              sessionId: session.id,
              title: session.title,
              kindFilter,
              spikes: spikes.map((sp) => ({
                ...sp,
                startTimecode: formatTimecode(sp.startTime, true),
                endTimecode: formatTimecode(sp.endTime, true),
              })),
            },
          })
          break
        }

        case "seek_playback": {
          const targetId =
            typeof input.sessionId === "string" && input.sessionId
              ? input.sessionId
              : handlers.getActiveSessionId()
          const targetSession = sessions.find((s) => s.id === targetId)
          if (targetSession && checkLocked(targetSession)) {
            respond({
              ok: true,
              result: {
                locked: true,
                requiresPasskey: true,
                sessionId: targetId,
                message:
                  "Unlock this Passkey-protected recording in ReVox before seeking or playing.",
              },
            })
            return
          }
          const time = Number(input.timeSeconds ?? 0)
          const ok = handlers.seekTo(targetId, time)
          if (!ok) {
            respond({ ok: false, error: `Unable to seek session ${targetId}` })
            return
          }
          handlers.onToolExecuted(
            "seek_playback",
            `Seeked to ${formatTimecode(time, true)}`
          )
          respond({
            ok: true,
            result: {
              sessionId: targetId,
              timeSeconds: time,
              timecode: formatTimecode(time, true),
            },
          })
          break
        }

        case "control_recording": {
          const action = String(input.action ?? "") as
            | "start"
            | "stop"
            | "pause"
            | "resume"
            | "toggle_stealth"
          const result = await handlers.controlRecording(action, {
            title: typeof input.title === "string" ? input.title : undefined,
            stealth:
              typeof input.stealth === "boolean" ? input.stealth : undefined,
          })
          handlers.onToolExecuted("control_recording", `Action: ${action}`)
          respond({ ok: true, result })
          break
        }

        case "add_bookmark": {
          const targetId =
            typeof input.sessionId === "string" && input.sessionId
              ? input.sessionId
              : handlers.getActiveSessionId()
          const time =
            typeof input.timeSeconds === "number"
              ? input.timeSeconds
              : handlers.getPlaybackTime()
          const note =
            typeof input.note === "string" && input.note.trim()
              ? input.note.trim()
              : "Marked via MCP"
          const marker = handlers.addBookmark(targetId, time, note)
          if (!marker) {
            respond({ ok: false, error: `Session not found: ${targetId}` })
            return
          }
          handlers.onToolExecuted(
            "add_bookmark",
            `Bookmarked ${formatTimecode(marker.time, true)}`
          )
          respond({ ok: true, result: marker })
          break
        }

        case "get_sleep_breathing_report": {
          const targetId =
            typeof input.sessionId === "string" && input.sessionId
              ? input.sessionId
              : handlers.getActiveSessionId()
          const session = sessions.find((s) => s.id === targetId)
          if (!session) {
            respond({ ok: false, error: `Session not found: ${targetId}` })
            return
          }
          if (checkLocked(session)) {
            respond({
              ok: true,
              result: {
                sessionId: session.id,
                title: session.title,
                locked: true,
                requiresPasskey: true,
              },
            })
            return
          }
          const report =
            session.sleepReport ??
            analyzeSleepBreathingFromSamples(
              session.activitySamples,
              session.duration
            )
          handlers.onToolExecuted(
            "get_sleep_breathing_report",
            `${report.snoreEvents.length} snores, ${report.breathingPauses.length} pauses`
          )
          respond({
            ok: true,
            result: {
              sessionId: session.id,
              title: session.title,
              disclaimer:
                "Wellness acoustic indicator only — not a medical sleep apnea diagnosis.",
              ...report,
            },
          })
          break
        }

        case "import_youtube_url": {
          const url = String(input.url ?? "").trim()
          if (!url) {
            respond({ ok: false, error: "Missing required url parameter" })
            return
          }
          if (!handlers.importYouTubeUrl) {
            respond({ ok: false, error: "YouTube importer is unavailable" })
            return
          }
          const result = await handlers.importYouTubeUrl(url, {
            title: typeof input.title === "string" ? input.title : undefined,
            transcriptText:
              typeof input.transcriptText === "string"
                ? input.transcriptText
                : undefined,
          })
          handlers.onToolExecuted("import_youtube_url", `Imported ${url}`)
          respond({ ok: true, result })
          break
        }

        default:
          respond({ ok: false, error: `Unknown tool: ${msg.tool}` })
      }
    } catch (error) {
      respond({
        ok: false,
        error: error instanceof Error ? error.message : String(error),
      })
    }
  }

  return () => {
    channel.close()
  }
}
