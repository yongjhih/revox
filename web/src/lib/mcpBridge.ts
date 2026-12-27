import { computeActivitySpikes, formatTimecode } from "@/lib/sampleSessions"
import type { RecordingSession } from "@/types/revox"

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
  getActiveSessionId: () => string
  getPlaybackTime: () => number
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
            return {
              id: s.id,
              title: s.title,
              createdAt: s.createdAt,
              duration: s.duration,
              durationFormatted: formatTimecode(s.duration),
              deviceName: s.deviceName,
              isSample: s.isSample,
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
            speakerLabel: string
            kind: string
            text: string
          }> = []

          for (const s of sessions) {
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
                  speakerLabel: seg.speakerLabel,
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
          respond({ ok: true, result: { query, count: matches.length, matches } })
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
