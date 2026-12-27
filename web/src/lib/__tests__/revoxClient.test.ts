import { afterEach, describe, expect, it, vi } from "vitest"

import { ReVoxLanClient } from "@/lib/revoxClient"

describe("ReVoxLanClient", () => {
  const originalFetch = globalThis.fetch

  afterEach(() => {
    globalThis.fetch = originalFetch
  })

  it("fetches status and recordings with optional PIN header", async () => {
    const fetchMock = vi.fn(async (url: string | URL, init?: RequestInit) => {
      const target = String(url)
      expect((init?.headers as Record<string, string>)["X-ReVox-Token"]).toBe(
        "4821"
      )
      if (target.endsWith("/api/status")) {
        return new Response(
          JSON.stringify({
            deviceName: "iPhone Duo",
            isRecording: false,
          }),
          { status: 200 }
        )
      }
      return new Response(JSON.stringify([{ id: "s1", title: "Session 1" }]), {
        status: 200,
      })
    })
    globalThis.fetch = fetchMock as unknown as typeof fetch

    const client = new ReVoxLanClient({
      baseUrl: "http://192.168.1.42:8421/",
      pin: " 4821 ",
    })
    const status = await client.fetchStatus()
    expect(status.deviceName).toBe("iPhone Duo")

    const recordings = await client.fetchRecordings()
    expect(recordings).toHaveLength(1)
  })

  it("sends POST remote commands and handles HTTP errors", async () => {
    const fetchMock = vi.fn(async (url: string | URL) => {
      if (String(url).includes("/fail")) {
        return new Response("err", { status: 401 })
      }
      return new Response(JSON.stringify({ ok: true, action: "start" }), {
        status: 200,
      })
    })
    globalThis.fetch = fetchMock as unknown as typeof fetch

    const client = new ReVoxLanClient({
      baseUrl: "http://192.168.1.42:8421",
      pin: "",
    })
    const res = await client.sendCommand("/api/record/start", { stealth: true })
    expect(res).toEqual({ ok: true, action: "start" })

    await expect(client.sendCommand("/api/fail")).rejects.toThrow("HTTP 401")
  })

  it("pairs with Passkey without PIN and uses the ephemeral session token", async () => {
    const fetchMock = vi.fn(async (url: string | URL, init?: RequestInit) => {
      const target = String(url)
      if (target.endsWith("/api/pair/passkey")) {
        return new Response(
          JSON.stringify({
            ok: true,
            token: "ephemeral-passkey-token-xyz",
            authMethod: "passkey",
            deviceName: "Andrew's iPhone 15 Pro",
          }),
          { status: 200 }
        )
      }
      expect((init?.headers as Record<string, string>)["X-ReVox-Token"]).toBe(
        "ephemeral-passkey-token-xyz"
      )
      return new Response(
        JSON.stringify({
          deviceName: "Andrew's iPhone 15 Pro",
          isRecording: false,
        }),
        { status: 200 }
      )
    })
    globalThis.fetch = fetchMock as unknown as typeof fetch

    const client = new ReVoxLanClient({
      baseUrl: "http://192.168.1.42:8421",
    })
    const pair = await client.pairWithPasskey("ReVox Studio", "cred-123")
    expect(pair.ok).toBe(true)
    expect(pair.token).toBe("ephemeral-passkey-token-xyz")

    const status = await client.fetchStatus()
    expect(status.deviceName).toBe("Andrew's iPhone 15 Pro")
  })
})
