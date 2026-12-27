import { afterEach, describe, expect, it, vi } from "vitest"

import {
  REVOX_MCP_CHANNEL,
  attachReVoxMcpBridge,
  type McpBridgeRequest,
  type McpBridgeResponse,
} from "@/lib/mcpBridge"
import { SAMPLE_SESSIONS } from "@/lib/sampleSessions"

class FakeBroadcastChannel {
  static channels = new Map<string, Set<FakeBroadcastChannel>>()
  name: string
  onmessage: ((event: MessageEvent) => void) | null = null

  constructor(name: string) {
    this.name = name
    const group = FakeBroadcastChannel.channels.get(name) ?? new Set()
    group.add(this)
    FakeBroadcastChannel.channels.set(name, group)
  }

  postMessage(data: unknown) {
    const group = FakeBroadcastChannel.channels.get(this.name)
    if (!group) return
    for (const peer of group) {
      if (peer === this) continue
      peer.onmessage?.({ data } as MessageEvent)
    }
  }

  close() {
    FakeBroadcastChannel.channels.get(this.name)?.delete(this)
  }
}

describe("attachReVoxMcpBridge", () => {
  const originalBC = globalThis.BroadcastChannel

  afterEach(() => {
    FakeBroadcastChannel.channels.clear()
    globalThis.BroadcastChannel = originalBC
  })

  function setupBridge() {
    globalThis.BroadcastChannel =
      FakeBroadcastChannel as unknown as typeof BroadcastChannel

    const seekSpy = vi.fn(() => true)
    const controlSpy = vi.fn(async (action: string) => ({ ok: true, action }))
    const bookmarkSpy = vi.fn((_sid: string, time: number, note: string) => ({
      id: "bm-test",
      time,
      note,
    }))
    const logSpy = vi.fn()

    const cleanup = attachReVoxMcpBridge({
      getSessions: () => SAMPLE_SESSIONS,
      getActiveSessionId: () => SAMPLE_SESSIONS[0].id,
      getPlaybackTime: () => 58,
      getStatus: () => ({
        mode: "standalone",
        isRecording: false,
        isPaused: false,
        isStealthActive: false,
        deviceName: "Browser Local Studio",
        lanUrl: "http://192.168.1.42:8421",
      }),
      seekTo: seekSpy,
      controlRecording: controlSpy,
      addBookmark: bookmarkSpy,
      onToolExecuted: logSpy,
    })

    const client = new FakeBroadcastChannel(REVOX_MCP_CHANNEL)

    const invoke = (tool: string, input: Record<string, unknown> = {}) =>
      new Promise<McpBridgeResponse>((resolve) => {
        const requestId = `req-${Math.random()}`
        client.onmessage = (event: MessageEvent<McpBridgeResponse>) => {
          if (event.data?.requestId === requestId) {
            resolve(event.data)
          }
        }
        const req: McpBridgeRequest = {
          type: "revox:mcp-request",
          requestId,
          tool,
          input,
        }
        client.postMessage(req)
      })

    return { cleanup, client, invoke, seekSpy, controlSpy, bookmarkSpy, logSpy }
  }

  it("handles read-only list, details, search, and activity spike tools", async () => {
    const { cleanup, client, invoke, logSpy } = setupBridge()

    const listRes = await invoke("list_recordings")
    expect(listRes.ok).toBe(true)
    expect(
      (listRes.result as { recordings: unknown[] }).recordings.length
    ).toBe(SAMPLE_SESSIONS.length)

    const detailsRes = await invoke("get_recording_details", {
      sessionId: SAMPLE_SESSIONS[0].id,
    })
    expect(detailsRes.ok).toBe(true)
    expect((detailsRes.result as { id: string }).id).toBe(SAMPLE_SESSIONS[0].id)

    const missingRes = await invoke("get_recording_details", {
      sessionId: "does-not-exist",
    })
    expect(missingRes.ok).toBe(false)

    const searchRes = await invoke("search_transcripts", { query: "暗屏" })
    expect(searchRes.ok).toBe(true)
    expect((searchRes.result as { count: number }).count).toBeGreaterThan(0)

    const spikesRes = await invoke("get_activity_spikes", { kind: "motion" })
    expect(spikesRes.ok).toBe(true)
    const spikes = (spikesRes.result as { spikes: Array<{ kind: string }> })
      .spikes
    expect(spikes.length).toBeGreaterThan(0)
    expect(spikes.every((s) => s.kind === "motion")).toBe(true)

    expect(logSpy).toHaveBeenCalledTimes(4)
    client.close()
    cleanup()
  })

  it("handles state-changing seek, control, bookmark, and unknown tools", async () => {
    const { cleanup, client, invoke, seekSpy, controlSpy, bookmarkSpy } =
      setupBridge()

    const seekRes = await invoke("seek_playback", { timeSeconds: 78.4 })
    expect(seekRes.ok).toBe(true)
    expect(seekSpy).toHaveBeenCalledWith(SAMPLE_SESSIONS[0].id, 78.4)

    const ctrlRes = await invoke("control_recording", {
      action: "toggle_stealth",
      stealth: true,
    })
    expect(ctrlRes.ok).toBe(true)
    expect(controlSpy).toHaveBeenCalledWith("toggle_stealth", {
      title: undefined,
      stealth: true,
    })

    const bmRes = await invoke("add_bookmark", { note: "Important cue" })
    expect(bmRes.ok).toBe(true)
    expect(bookmarkSpy).toHaveBeenCalledWith(
      SAMPLE_SESSIONS[0].id,
      58,
      "Important cue"
    )

    const unknownRes = await invoke("nonexistent_tool")
    expect(unknownRes.ok).toBe(false)

    // Passkey-protected recording (sample-field-taipei) is blocked from leaking transcript or seeking when locked
    const lockedDetails = await invoke("get_recording_details", {
      sessionId: "sample-field-taipei",
    })
    expect(lockedDetails.ok).toBe(true)
    expect((lockedDetails.result as { locked: boolean }).locked).toBe(true)

    const lockedSeek = await invoke("seek_playback", {
      sessionId: "sample-field-taipei",
      timeSeconds: 12,
    })
    expect(lockedSeek.ok).toBe(true)
    expect((lockedSeek.result as { locked: boolean }).locked).toBe(true)

    // Speaker summary read-only tool
    const speakersRes = await invoke("get_speakers_summary", {
      sessionId: SAMPLE_SESSIONS[0].id,
    })
    expect(speakersRes.ok).toBe(true)
    expect(
      (speakersRes.result as { summary: { totalSpeakers: number } }).summary
        .totalSpeakers
    ).toBe(3)

    // Cross-recording people & person-based recording search tools
    const peopleRes = await invoke("list_people")
    expect(peopleRes.ok).toBe(true)
    expect(
      (peopleRes.result as { totalPeople: number }).totalPeople
    ).toBeGreaterThanOrEqual(3)

    const byPersonRes = await invoke("find_recordings_by_person", {
      person: "Person 1",
    })
    expect(byPersonRes.ok).toBe(true)
    const foundRecs = (
      byPersonRes.result as {
        found: boolean
        recordings: Array<{ sessionId: string; locked: boolean }>
      }
    )
    expect(foundRecs.found).toBe(true)
    expect(foundRecs.recordings.length).toBeGreaterThanOrEqual(2)
    expect(
      foundRecs.recordings.some(
        (r) => r.sessionId === "sample-field-taipei" && r.locked
      )
    ).toBe(true)

    client.close()
    cleanup()
  })
})
