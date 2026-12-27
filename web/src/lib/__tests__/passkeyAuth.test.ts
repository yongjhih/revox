import { describe, expect, it } from "vitest"

import {
  isWebAuthnPasskeySupported,
  registerPasskeyForSession,
  verifyPasskeyForSession,
} from "@/lib/passkeyAuth"

describe("passkeyAuth", () => {
  it("detects non-browser node environment and falls back cleanly", async () => {
    expect(isWebAuthnPasskeySupported()).toBe(false)

    const reg = await registerPasskeyForSession("s1", "Private Interview")
    expect(reg.ok).toBe(true)
    expect(reg.method).toBe("fallback")
    expect(reg.credentialId).toBe("local-passkey-s1")

    const ver = await verifyPasskeyForSession(reg.credentialId)
    expect(ver.ok).toBe(true)
    expect(ver.method).toBe("fallback")
  })
})
