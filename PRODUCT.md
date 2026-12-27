# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Stack

Native SwiftUI (Universal iOS / iPadOS / iPhone Duo app, iOS 17+ / iOS 27 SDK) paired with a static Vite + React + TypeScript + shadcn/ui Webapp Remote deployable to GitHub Pages, with vendored WebMCP modules (`mcp.html` + `./web/*.mjs`) verified by `ai-proxy doctor`.

## Users

People who record spoken sessions in real-world rooms—interviews, meetings, lectures, field notes, and personal memos—who need an unobtrusive, reliable recorder on iPhone, iPad, or iPhone Duo and want to review, search, seek to speech moments, or remotely control recording from a desktop browser or local AI assistant via MCP Pages.

## Product Purpose

ReVox is a Google Recorder-inspired voice recorder and remote studio across iOS and the web. It captures long-form audio discreetly in dark-screen and background modes, transcribes speech on-device, visualizes acoustic/speech activity on a seekable timeline so listeners jump straight to active speech or ambient movement, and exposes safe remote recording, playback, search, and transcript controls over LAN and MCP Pages.

## Positioning

Discreet, offline-first mobile capture (blackout anti-accidental-touch screen + background audio session + on-device speech transcription + visual activity/VAD seek timeline) paired with a zero-backend static Webapp Remote & MCP Pages endpoint (`mcp.html`) that bridges to the iOS device over local Wi-Fi/Bonjour—while remaining fully usable standalone in the browser with local Web Audio recording and demo sessions when no phone is connected.

## Operating Context

- **Mobile capture (iPhone, iPad, iPhone Duo)**: Used on a conference table, in a lecture hall, or in a pocket where bright screens draw unwanted attention. Needs true blackout / low-glare stealth screen with deliberate unlock gesture, continuous background/lock-screen recording (`UIBackgroundModes: audio`), adaptive layouts for iPhone compact, iPad multi-column, and iPhone Duo dual-pane / unfolded postures.
- **Desktop review & remote control (Webapp Remote)**: Used on a laptop/desktop on the same LAN (or standalone via browser mic / imported audio) to inspect the speech/sound activity timeline, scrub directly to speech peaks, search transcripts, export notes, and start/stop/bookmark recording on the paired iOS device.
- **AI workflow (MCP Pages via `ai-proxy`)**: Opened in a browser tab alongside local AI tools (Claude Code / Antigravity) via `ai-proxy` so the user's assistant can query recordings, search transcripts, jump to activity spikes, and—when explicitly requested by the user—trigger remote recording/bookmark actions through `navigator.modelContext`.

## Capabilities and Constraints

- **iOS Offline-First Transcription**: Apple Speech (`SFSpeechRecognizer`, supporting `zh-TW` and `en-US` with `requiresOnDeviceRecognition` when available) plus real-time RMS/dB & VAD activity envelope saved alongside audio (`.m4a` + JSON metadata/envelope/transcript segments).
- **Visual Activity Timeline**: Continuously samples amplitude + speech/movement activity buckets so the timeline visibly highlights where speech or distinct sound events occur, enabling one-tap/click seeking to active regions and transcript timestamps.
- **Stealth Dark-Screen & Background Recording**: Full-black OLED-friendly dim/stealth overlay during recording with minimal unobtrusive status indicator and deliberate hold/slide unlock to prevent accidental stops; continues recording when screen locks or app enters background.
- **LAN/Bonjour Bridge**: Embedded lightweight HTTP + WebSocket server inside the iOS app advertising `_revox._tcp` over Bonjour (with optional pairing PIN/token) so the static Webapp Remote can control the phone on LAN; graceful fallback to browser-local Web Audio capture + sample sessions when disconnected.
- **MCP Pages Compliance**: Zero backend required for the static site; vendored `./web/*.mjs` modules via `ai-proxy vendor`; never store `mcp-key` in `localStorage`/`sessionStorage`/`IndexedDB`/`document.cookie`; accurate `readOnlyHint`/`destructiveHint` annotations; `AbortSignal` support; passes `ai-proxy doctor`.
- **Webapp UI Constraints**: Built with shadcn/ui (strict adherence to semantic tokens, component composition, accessibility) and Impeccable craft standards.

## Brand Commitments

- **Name**: ReVox (`https://github.com/yongjhih/revox.git`).
- **Discretion & Calm**: The mobile recorder must never look flashy or draw attention during stealth capture; visual clarity serves fast scanning of speech activity and transcripts.

## Evidence on Hand

- Greenfield repository (`yongjhih/revox`). No pre-existing recordings, customer testimonials, or benchmarks exist; sample demonstration sessions in the standalone webapp must be clearly labeled as demo/sample recordings.

## Product Principles

1. **Discreet capture, effortless recall**: Recording disappears into the background and dark screen; finding the 12 seconds that matter takes one glance at the activity timeline.
2. **Offline-first, zero-backend trust**: Audio and transcripts stay on the user's device and LAN by default; MCP Pages runs client-side in the user's browser tab without cloud lock-in.
3. **Adaptive to every Apple posture**: iPhone one-handed capture, iPad split studio view, and iPhone Duo dual-pane layouts feel native to iOS HIG—never ported web chrome.
4. **Honest remote state**: LAN connection status, active recording state, permissions, and demo-vs-live device mode are always unmistakable and keyboard/screen-reader accessible.
