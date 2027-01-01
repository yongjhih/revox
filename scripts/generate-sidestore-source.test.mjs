import assert from "node:assert/strict"
import fs from "node:fs"
import os from "node:os"
import path from "node:path"
import test from "node:test"
import {
  buildSideStoreSource,
  computeFileMetadata,
  extractPrivacyPermissionsFromPlist,
} from "./generate-sidestore-source.mjs"

test("extracts all NS*UsageDescription keys from ios/ReVox/Info.plist", () => {
  const plistPath = path.resolve("ios/ReVox/Info.plist")
  const xml = fs.readFileSync(plistPath, "utf8")
  const privacy = extractPrivacyPermissionsFromPlist(xml)

  assert.ok(privacy.NSMicrophoneUsageDescription)
  assert.ok(privacy.NSSpeechRecognitionUsageDescription)
  assert.ok(privacy.NSFaceIDUsageDescription)
  assert.ok(privacy.NSLocalNetworkUsageDescription)
  assert.ok(privacy.NSLocationWhenInUseUsageDescription)
  assert.equal(Object.keys(privacy).length, 5)
})

test("builds a schema-valid SideStore source and preserves rolling version history", () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "revox-sidestore-"))
  const fakeIpa = path.join(tmpDir, "ReVox.ipa")
  fs.writeFileSync(fakeIpa, Buffer.from("PK\x03\x04revox-test-ipa"))

  try {
    const { size, sha256 } = computeFileMetadata(fakeIpa)
    assert.equal(size, 18)
    assert.equal(sha256.length, 64)

    const prev = buildSideStoreSource({
      version: "1.0.1",
      buildVersion: "1",
      date: "2026-12-28T00:00:00Z",
      downloadURL:
        "https://github.com/yongjhih/revox/releases/download/v1.0.1/ReVox.ipa",
      size: 1234,
      sha256: "a".repeat(64),
      privacyPermissions: { NSMicrophoneUsageDescription: "Mic" },
    })

    const next = buildSideStoreSource({
      version: "1.0.2",
      buildVersion: "2",
      date: "2027-01-02T00:00:00Z",
      downloadURL:
        "https://github.com/yongjhih/revox/releases/download/sidestore-latest/ReVox.ipa",
      size,
      sha256,
      releaseNotes: "Added Voice Memos Share Sheet import",
      privacyPermissions: { NSMicrophoneUsageDescription: "Mic" },
      previousSource: prev,
    })

    assert.equal(next.name, "ReVox")
    assert.equal(next.apps.length, 1)
    assert.equal(next.apps[0].bundleIdentifier, "io.github.yongjhih.revox")
    assert.equal(next.apps[0].versions.length, 2)
    assert.equal(next.apps[0].versions[0].version, "1.0.2")
    assert.equal(next.apps[0].versions[0].buildVersion, "2")
    assert.equal(next.apps[0].versions[0].size, size)
    assert.equal(next.apps[0].versions[0].sha256, sha256)
    assert.equal(next.apps[0].versions[1].version, "1.0.1")
    assert.deepEqual(next.apps[0].appPermissions.entitlements, [])
    assert.equal(next.apps[0].appPermissions.privacy.NSMicrophoneUsageDescription, "Mic")
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true })
  }
})
