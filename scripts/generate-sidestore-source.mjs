#!/usr/bin/env node
/**
 * Generate a SideStore / AltStore v2 compatible source JSON (`sidestore.json`)
 * directly from `ios/ReVox/Info.plist` and the built `ReVox.ipa`.
 *
 * Guarantees `appPermissions.privacy` matches `Info.plist` 1:1 so SideStore
 * never rejects the IPA on permission verification.
 */
import crypto from "node:crypto"
import fs from "node:fs"
import path from "node:path"
import { fileURLToPath } from "node:url"

const SITE_BASE = "https://yongjhih.github.io/revox"
const REPO_URL = "https://github.com/yongjhih/revox"
const BUNDLE_ID = "io.github.yongjhih.revox"
const MAX_HISTORY_VERSIONS = 10

function decodeXmlEntities(text) {
  return text
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
}

/**
 * Extract all `NS*UsageDescription` entries from an Apple XML Info.plist.
 */
export function extractPrivacyPermissionsFromPlist(plistXml) {
  const privacy = {}
  const pairRegex =
    /<key>\s*(NS[A-Za-z0-9]+UsageDescription)\s*<\/key>\s*<string>([\s\S]*?)<\/string>/g
  let match
  while ((match = pairRegex.exec(plistXml)) !== null) {
    const key = match[1].trim()
    const value = decodeXmlEntities(match[2].trim())
    if (key && value) {
      privacy[key] = value
    }
  }
  return privacy
}

export function computeFileMetadata(ipaPath) {
  const buffer = fs.readFileSync(ipaPath)
  const sha256 = crypto.createHash("sha256").update(buffer).digest("hex")
  return {
    size: buffer.length,
    sha256,
  }
}

export function buildSideStoreSource({
  version,
  buildVersion,
  date,
  downloadURL,
  size,
  sha256,
  releaseNotes,
  minOSVersion = "17.0",
  privacyPermissions,
  entitlements = [],
  previousSource = null,
}) {
  if (!version) throw new Error("Missing required --version")
  if (!downloadURL) throw new Error("Missing required --download-url")
  if (typeof size !== "number" || Number.isNaN(size) || size < 0) {
    throw new Error("Invalid IPA byte size")
  }

  const normalizedEntry = {
    version: String(version),
    buildVersion: String(buildVersion ?? "1"),
    date: date || new Date().toISOString(),
    localizedDescription:
      (releaseNotes || "").trim() ||
      "Latest ReVox build with discreet OLED stealth recording, on-device SpeechAnalyzer transcription, speaker avatars, and Voice Memos import.",
    downloadURL,
    size,
    minOSVersion,
    ...(sha256 ? { sha256 } : {}),
  }

  const previousVersions = Array.isArray(previousSource?.apps?.[0]?.versions)
    ? previousSource.apps[0].versions.filter(
        (v) =>
          v &&
          v.version &&
          !(
            v.version === normalizedEntry.version &&
            String(v.buildVersion ?? "") === normalizedEntry.buildVersion
          )
      )
    : []

  const versions = [normalizedEntry, ...previousVersions].slice(
    0,
    MAX_HISTORY_VERSIONS
  )

  return {
    $schema:
      "https://github.com/SideStore/sidestore-source-types/raw/main/schema.json",
    name: "ReVox",
    identifier: `${BUNDLE_ID}.source`,
    subtitle: "Discreet Voice Recorder & On-Device Transcription",
    description:
      "Official SideStore / AltStore source for ReVox — OLED dark-screen stealth recorder, on-device SpeechAnalyzer transcription, visual speech/movement timeline, speaker diarization & avatars, snore detection, Voice Memos import, and zero-backend Webapp Remote / MCP Pages.",
    iconURL: `${SITE_BASE}/icon-512.png`,
    website: `${SITE_BASE}/`,
    tintColor: "#d63a2f",
    featuredApps: [BUNDLE_ID],
    apps: [
      {
        name: "ReVox",
        bundleIdentifier: BUNDLE_ID,
        developerName: "yongjhih",
        subtitle: "Discreet stealth voice recorder with on-device transcripts",
        localizedDescription:
          "ReVox is a universal iPhone, iPad, and iPhone Duo voice recorder built for discreet capture and fast acoustic review.\n\nHighlights:\n• Pure-black OLED stealth recording & background / PiP capture\n• On-device SpeechAnalyzer transcription across 16+ languages with drag-priority multi-language re-scan\n• Pinch-to-zoom 3-band Speech / Movement / Quiet timeline & Skip Silence / Speech Only playback\n• Cross-recording Speaker Recognition with custom names, photo/emoji avatars, and habitual language context\n• Import audio/video files or share directly from Apple Voice Memos\n• Real-time AAC / ALAC compression presets & post-recording snore/apnea scanner\n• Optional Passkey / Face ID per-recording lock, place tagging, Webapp Remote (/app), and MCP Pages",
        iconURL: `${SITE_BASE}/icon-512.png`,
        tintColor: "#d63a2f",
        category: "utilities",
        screenshotURLs: [
          `${SITE_BASE}/media/ios-library.webp`,
          `${SITE_BASE}/media/ios-details.webp`,
          `${SITE_BASE}/media/ios-live.webp`,
          `${SITE_BASE}/media/ios-stealth.webp`,
          `${SITE_BASE}/media/ios-people.webp`,
        ],
        versions,
        appPermissions: {
          entitlements,
          privacy: privacyPermissions,
        },
      },
    ],
    news: [
      {
        title: `ReVox ${normalizedEntry.version} ready for SideStore`,
        identifier: `revox-release-${normalizedEntry.version}-${normalizedEntry.buildVersion}`,
        caption:
          "Install once in SideStore for automatic 7-day on-device refreshing and one-tap updates.",
        date: normalizedEntry.date,
        tintColor: "#d63a2f",
        imageURL: `${SITE_BASE}/media/ios-details.webp`,
        notify: false,
        url: `${REPO_URL}/releases/tag/sidestore-latest`,
        appID: BUNDLE_ID,
      },
    ],
  }
}

function parseArgs(argv) {
  const args = {}
  for (let i = 0; i < argv.length; i++) {
    const token = argv[i]
    if (!token.startsWith("--")) continue
    const key = token.slice(2)
    const next = argv[i + 1]
    if (!next || next.startsWith("--")) {
      args[key] = true
    } else {
      args[key] = next
      i++
    }
  }
  return args
}

function main() {
  const args = parseArgs(process.argv.slice(2))
  const plistPath = path.resolve(args.plist || "ios/ReVox/Info.plist")
  const plistXml = fs.readFileSync(plistPath, "utf8")
  const privacyPermissions = extractPrivacyPermissionsFromPlist(plistXml)

  if (Object.keys(privacyPermissions).length === 0) {
    throw new Error(`No NS*UsageDescription keys parsed from ${plistPath}`)
  }

  let size = args.size !== undefined ? Number(args.size) : 0
  let sha256 = args.sha256 || undefined

  if (args.ipa) {
    const meta = computeFileMetadata(path.resolve(args.ipa))
    size = meta.size
    sha256 = meta.sha256
  }

  let previousSource = null
  if (args.previous && fs.existsSync(path.resolve(args.previous))) {
    try {
      previousSource = JSON.parse(
        fs.readFileSync(path.resolve(args.previous), "utf8")
      )
    } catch {
      previousSource = null
    }
  }

  const source = buildSideStoreSource({
    version: args.version || "1.0.0",
    buildVersion: args.build || "1",
    date: args.date || new Date().toISOString(),
    downloadURL:
      args["download-url"] ||
      `${REPO_URL}/releases/download/sidestore-latest/ReVox.ipa`,
    size,
    sha256,
    releaseNotes: args["release-notes"] || "",
    minOSVersion: args["min-os"] || "17.0",
    privacyPermissions,
    entitlements: [],
    previousSource,
  })

  const json = `${JSON.stringify(source, null, 2)}\n`
  if (args.out) {
    const outPath = path.resolve(args.out)
    fs.mkdirSync(path.dirname(outPath), { recursive: true })
    fs.writeFileSync(outPath, json, "utf8")
    console.log(
      `Generated SideStore source: ${outPath} (v${source.apps[0].versions[0].version} build ${source.apps[0].versions[0].buildVersion}, ${Object.keys(privacyPermissions).length} privacy keys, ${size} bytes)`
    )
  } else {
    process.stdout.write(json)
  }
}

const isDirectRun =
  process.argv[1] &&
  path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)

if (isDirectRun) {
  main()
}
