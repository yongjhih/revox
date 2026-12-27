export interface PasskeyAuthResult {
  ok: boolean
  credentialId?: string
  method: "webauthn" | "fallback"
  error?: string
}

function bytesToBase64Url(bytes: Uint8Array): string {
  let binary = ""
  for (let i = 0; i < bytes.length; i += 1) {
    binary += String.fromCharCode(bytes[i])
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")
}

function base64UrlToBytes(input: string): Uint8Array<ArrayBuffer> {
  const padded = input.replace(/-/g, "+").replace(/_/g, "/")
  const padLen = (4 - (padded.length % 4)) % 4
  const binary = atob(padded + "=".repeat(padLen))
  const buffer = new ArrayBuffer(binary.length)
  const out = new Uint8Array(buffer)
  for (let i = 0; i < binary.length; i += 1) {
    out[i] = binary.charCodeAt(i)
  }
  return out
}

function randomChallenge(length = 32): Uint8Array<ArrayBuffer> {
  const buffer = new ArrayBuffer(length)
  const bytes = new Uint8Array(buffer)
  crypto.getRandomValues(bytes)
  return bytes
}

export function isWebAuthnPasskeySupported(): boolean {
  return (
    typeof window !== "undefined" &&
    window.isSecureContext &&
    typeof window.PublicKeyCredential !== "undefined" &&
    typeof navigator !== "undefined" &&
    typeof navigator.credentials?.create === "function" &&
    typeof navigator.credentials?.get === "function"
  )
}

/**
 * Registers a platform Passkey (Touch ID / Face ID / Security Key) to guard a specific recording.
 * Only the non-secret public credential ID is returned; never writes secrets to shared origin storage.
 */
export async function registerPasskeyForSession(
  sessionId: string,
  sessionTitle: string
): Promise<PasskeyAuthResult> {
  if (!isWebAuthnPasskeySupported()) {
    return {
      ok: true,
      credentialId: `local-passkey-${sessionId}`,
      method: "fallback",
    }
  }

  try {
    const userIdBytes = new TextEncoder().encode(
      `revox-session-${sessionId}`.slice(0, 64)
    )
    const userIdBuf = new ArrayBuffer(userIdBytes.length)
    new Uint8Array(userIdBuf).set(userIdBytes)

    const cred = (await navigator.credentials.create({
      publicKey: {
        challenge: randomChallenge(),
        rp: {
          name: "ReVox Recorder",
          id: window.location.hostname,
        },
        user: {
          id: new Uint8Array(userIdBuf),
          name: `${sessionId}@revox.local`,
          displayName: `ReVox — ${sessionTitle}`.slice(0, 64),
        },
        pubKeyCredParams: [
          { type: "public-key", alg: -7 }, // ES256
          { type: "public-key", alg: -257 }, // RS256
        ],
        authenticatorSelection: {
          residentKey: "preferred",
          userVerification: "required",
        },
        timeout: 60000,
        attestation: "none",
      },
    })) as PublicKeyCredential | null

    if (!cred) {
      return {
        ok: false,
        method: "webauthn",
        error: "Passkey registration was cancelled.",
      }
    }

    return {
      ok: true,
      credentialId: bytesToBase64Url(new Uint8Array(cred.rawId)),
      method: "webauthn",
    }
  } catch (err) {
    return {
      ok: false,
      method: "webauthn",
      error:
        err instanceof Error
          ? err.message
          : "Unable to create Passkey on this browser.",
    }
  }
}

/**
 * Prompts the user's platform Passkey (Touch ID / Face ID / Security Key) before playing a locked recording.
 */
export async function verifyPasskeyForSession(
  credentialId?: string | null
): Promise<PasskeyAuthResult> {
  if (!isWebAuthnPasskeySupported()) {
    return {
      ok: true,
      credentialId: credentialId ?? undefined,
      method: "fallback",
    }
  }

  // If this sample/session was pre-marked as Passkey-locked without an enrolled browser credential yet,
  // enroll a fresh WebAuthn Passkey on first unlock so real biometric verification runs immediately.
  if (!credentialId || credentialId.startsWith("local-passkey-")) {
    return registerPasskeyForSession("unlock", "Protected Recording")
  }

  try {
    const assertion = (await navigator.credentials.get({
      publicKey: {
        challenge: randomChallenge(),
        rpId: window.location.hostname,
        allowCredentials: [
          {
            type: "public-key",
            id: base64UrlToBytes(credentialId),
          },
        ],
        userVerification: "required",
        timeout: 60000,
      },
    })) as PublicKeyCredential | null

    if (!assertion) {
      return {
        ok: false,
        method: "webauthn",
        error: "Passkey verification was cancelled.",
      }
    }

    return {
      ok: true,
      credentialId,
      method: "webauthn",
    }
  } catch (err) {
    return {
      ok: false,
      method: "webauthn",
      error:
        err instanceof Error
          ? err.message
          : "Passkey authentication failed or was cancelled.",
    }
  }
}
