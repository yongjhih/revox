---
version: 1
slug: "web-src-app-tsx"
primary_target: "web/src/App.tsx"
related_targets: ["web/public/mcp.html"]
---

# Surface Brief — ReVox Webapp Remote & MCP Studio

- **Mode**: Operate
- **Scope**: Static Webapp Remote (`web/src/App.tsx`, `web/index.html`) + companion MCP Pages endpoint (`web/public/mcp.html`)
- **Audience & Job**: Desktop/laptop users reviewing recordings from their iPhone, iPad, or iPhone Duo (or local browser mic), scanning acoustic activity timelines to seek directly to speech or ambient movement, searching multilingual transcripts, and remotely controlling capture or AI-assistant workflows via MCP Pages.
- **Constraints**: Built with shadcn/ui semantic tokens and component composition; static GitHub Pages deployable with zero backend; strict MCP Pages security (`mcp-key` never in shared origin storage); demo recordings labeled clearly.

## Direction contract

THESIS: Acoustic speech and ambient-motion bands run as a lined documentary editor's track directly beside searchable transcript lines, refusing generic dark-grey DAW clones and boxed-card voice dashboards.

OWN-WORLD: Lined Script Ledger — obsidian-slate library rail (`#15181E`), warm script-paper workspace (`#F5F3EE`) paired with an optional dark studio surface (`#111318`), signal vermilion (`#D63A2F`) exclusively for active capture and speech bursts, amber-ochre (`#C87A19`) for ambient movement spikes, and slate-blue (`#2C5E8A`) for transcript selection and MCP status; tabular monospace timecodes paired with crisp workhorse UI sans and zero decorative card chrome.

STORY: Within three seconds the operator sees whether an iPhone/iPad/iPhone Duo is linked over LAN (or local demo/browser mode is active), spots every speech burst and ambient movement region along the flat-banded timeline, clicks any spike to seek both audio and transcript, and invokes or verifies MCP Pages control.

FIRST VIEWPORT: Fixed-width dark-slate left rail (`288px`) holding brand header, LAN/Demo state pill, Start Remote & Dark-Screen Stealth triggers, high-density scannable session roster (title, duration, speech-ratio badge, origin), and MCP Pages footer link. Right main stage stacks: compact top bar (session title, device/stealth status, MCP status, theme/LAN controls), full-width dark-canvas Lined Activity Track with flat speech/motion/quiet bands, tick-rail extent indicator, playhead, and transport strip (Play, Prev/Next Speech, Skip Silence, Speed, Bookmark), above a two-column split of vertical lined transcript rows (margin timecode + activity color seam + 65ch utterance) and a compact right inspector for Remote Device / Activity Peaks / MCP tool bridge.

FORM: Lined Script Ledger (Candidate 6 of 7, assigned by roll, raised with fixed-cell state marks & continuous tick-rail from `rw-timetable-slide-rack`, zero decorative card chrome from `digital-design-canon-metro-typographic-tiles`, flat region activity coding from `aww2-zoo-gardens-guide-map`, and high-density session rows from `pop-culture-shelf-character-goods-catalog`); seed:e8c5dc6e5dd1905a.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance.
