---
name: ReVox
description: Discreet voice recorder remote studio and universal iOS recorder built on the Lined Script Ledger visual system.
colors:
  slate-blue: "#2c5e8a"
  slate-blue-dark: "#5695cc"
  signal-vermilion: "#d63a2f"
  signal-vermilion-dark: "#e54b40"
  amber-ochre: "#c87a19"
  amber-ochre-dark: "#df9230"
  live-emerald: "#257a54"
  script-paper: "#f5f3ee"
  folio-card: "#faf8f4"
  ledger-wash: "#eae6dc"
  selection-wash: "#e3edf5"
  obsidian-rail: "#15181e"
  rail-accent: "#232934"
  track-canvas: "#161a22"
  quiet-floor: "#384152"
  slate-ink: "#15181e"
  muted-slate: "#4e5665"
  hairline-stone: "#d8d3c8"
  studio-night: "#111318"
  studio-ink: "#eceae3"
typography:
  title:
    fontFamily: "Geist Variable, -apple-system, BlinkMacSystemFont, SF Pro Text, sans-serif"
    fontSize: "1.125rem"
    fontWeight: 600
    lineHeight: 1.3
    letterSpacing: "-0.02em"
  body:
    fontFamily: "Geist Variable, -apple-system, BlinkMacSystemFont, SF Pro Text, sans-serif"
    fontSize: "0.875rem"
    fontWeight: 400
    lineHeight: 1.6
  label:
    fontFamily: "Geist Variable, -apple-system, BlinkMacSystemFont, SF Pro Text, sans-serif"
    fontSize: "0.75rem"
    fontWeight: 600
    lineHeight: 1.35
  timecode:
    fontFamily: "ui-monospace, SF Mono, SFMono-Regular, Menlo, Monaco, Consolas, monospace"
    fontSize: "0.75rem"
    fontWeight: 500
    lineHeight: 1.4
    fontFeature: "tnum"
rounded:
  sm: "4px"
  md: "6px"
  lg: "7px"
  xl: "10px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "24px"
components:
  button-primary:
    backgroundColor: "{colors.slate-blue}"
    textColor: "{colors.folio-card}"
    rounded: "{rounded.lg}"
    padding: "6px 12px"
  button-capture:
    backgroundColor: "{colors.signal-vermilion}"
    textColor: "#ffffff"
    rounded: "{rounded.lg}"
    padding: "6px 12px"
  button-outline:
    backgroundColor: "{colors.script-paper}"
    textColor: "{colors.slate-ink}"
    rounded: "{rounded.lg}"
    padding: "6px 12px"
  timeline-canvas:
    backgroundColor: "{colors.track-canvas}"
    textColor: "{colors.studio-ink}"
    rounded: "{rounded.md}"
    height: "112px"
---

# Design System: ReVox

## Overview

**Creative North Star: "Lined Script Ledger"**

ReVox pairs the calm restraint of a documentary film editor's lined script with the precision of a discreet field recorder. Across the static shadcn/ui Webapp Remote and the native SwiftUI Universal iOS/iPadOS/iPhone Duo app, visual emphasis belongs strictly to acoustic truth: where speech begins, where ambient room movement spikes, and which transcript line is active.

Decorative card grids, neon studio glow, and boxed-panel clutter are rejected in favor of high-contrast tonal planes, flat color-coded acoustic bands, and tabular timecode alignment. On mobile, capture disappears completely behind a pure OLED black stealth screen until deliberately unlocked.

**Key Characteristics:**
- Deep obsidian-slate navigation rail paired with a warm script-paper primary stage (and optional Dark Studio mode).
- Flat, unmodulated acoustic region colors separating speech, ambient movement, and quiet floor on one dark timeline canvas.
- Synchronized vertical lined transcript rows with tabular margin timecodes and 4px activity seams.
- Native Apple HIG conformance on iPhone, iPad, and iPhone Duo—never ported web chrome.

## Colors

The palette commits to tinted neutrals paired with three functional signal hues that never compete for decoration.

### Primary
- **Slate Blue** (`#2c5e8a` light / `#5695cc` dark): Active transcript selection, bookmark pins, MCP links, and primary playback action.

### Secondary
- **Signal Vermilion** (`#d63a2f` light / `#e54b40` dark): Reserved exclusively for active recording controls, live capture tally, and detected speech bursts on the timeline and transcript seam.
- **Amber Ochre** (`#c87a19` light / `#df9230` dark): Marks non-speech ambient movement spikes (doors, chairs, footsteps, room acoustics) so listeners distinguish motion from spoken dialogue at a glance.

### Tertiary
- **Live Emerald** (`#257a54` light / `#38a877` dark): Indicates active LAN bridge / Bonjour `_revox._tcp` device connectivity.

### Neutral
- **Obsidian Rail** (`#15181e`): Persistent left sessions rail on desktop, scoped with `.rail-surface` semantic tokens so controls inside the rail inherit dark-surface borders and light foreground ink automatically.
- **Script Paper** (`#f5f3ee`) & **Folio Card** (`#faf8f4`): Primary reading surface and elevated sheet controls in light mode.
- **Track Canvas** (`#161a22`) & **Quiet Floor** (`#384152`): Dedicated high-contrast acoustic timeline bed so vermilion speech and amber movement bars read unmistakably in both light and dark themes.
- **Slate Ink** (`#15181e`), **Muted Slate** (`#4e5665`), and **Hairline Stone** (`#d8d3c8`): Primary copy, secondary metadata, and structural dividers (>6.5:1 body contrast).
- **Studio Night** (`#111318`) & **Studio Ink** (`#eceae3`): Optional low-glare Dark Studio web theme.

### Named Rules
- **The Three-Band Acoustic Rule.** Signal Vermilion means speech or active capture; Amber Ochre means ambient movement; Slate Blue means selection or MCP control. Never repurpose these three hues for decorative badges or marketing accents.
- **The Pure-Black Stealth Rule.** On iOS stealth blackout mode, background is `#000000` with status indicators capped at <=32% opacity so the phone emits near-zero table glare.

## Typography

**Display & UI Font:** Geist Variable (self-hosted via `@fontsource-variable/geist`, fallback `-apple-system, BlinkMacSystemFont, SF Pro Text, sans-serif`; San Francisco on native iOS).
**Timecode / Data Font:** System Monospace (`ui-monospace, SF Mono, Menlo, Consolas, monospace`) with `font-variant-numeric: tabular-nums` (`.tabular-tc` / `.monospacedDigit()`).

**Character:** Workhorse precision that stays invisible during long bilingual (Traditional Chinese + English) transcript review while keeping timecodes locked in vertical columns.

### Hierarchy
- **Title** (600, `1.125rem`, `1.3` line-height, `-0.02em` tracking): Top workspace session title and brand wordmark.
- **Body** (400, `0.875rem`, `1.6` line-height, max measure `68ch`): Synchronized transcript utterances and inspector prose.
- **Label** (600, `0.75rem`, `1.35` line-height): Speaker tags, section titles, and compact control labels.
- **Timecode** (500, `0.75rem`, tabular numerals): Margin timestamps, duration counters, dB hover readouts, and peak intervals.

### Named Rules
- **The Tabular Timecode Rule.** Every timestamp, duration, and acoustic level uses tabular monospace numerals so scrubbing and live counters never jitter horizontally.
- **The No-Eyebrow Rule.** Section and screen headings carry their own hierarchy without uppercase kicker labels above them.

## Layout

- **Webapp Remote (Desktop `>=1280px`)**: Three-region Operate shell — fixed `288px` Obsidian Rail on the left, full-width Lined Activity Track spanning the top of the main stage, and a split workspace below (`1fr` Transcript Ledger + `320px` Peaks/Remote/MCP Inspector).
- **Webapp Remote (Tablet / Mobile `<1280px`)**: Rail and Inspector collapse into accessible shadcn `Sheet` drawers triggered from the top bar; the Lined Activity Track and Transcript Ledger retain full width with zero horizontal overflow (`min-w-0` + `overflow-hidden`).
- **iOS Universal Adaptive Shell**:
  - **iPhone & folded iPhone Duo (`compact`)**: Native `TabView` (`Record`, `Library`, `Remote`) with >=44x44pt touch targets and safe-area respect.
  - **iPad & unfolded iPhone Duo (`regular` or width `>=680pt`)**: Native `NavigationSplitView` pairing the Recordings sidebar with the full Activity Timeline + Transcript Detail studio.

## Elevation & Depth

ReVox is flat and tonal by default. Hierarchy comes from surface contrast (`Obsidian Rail` vs `Script Paper` vs `Track Canvas`) and `1px` `Hairline Stone` structural rules rather than drop shadows. Floating overlays (`Dialog`, `Sheet`, `Select`, `Tooltip`) rely solely on shadcn's built-in subtle shadow and stacking layers without custom z-index overrides.

## Shapes

Controlled, utilitarian corners (`0.45rem` / ~7px base radius on web, `10–12pt` continuous corners on iOS) keep controls tactile without feeling playful. Timeline bars use crisp rectangular silhouettes (`0–2px` caps) so onset boundaries align cleanly with time ticks.

## Components

### Buttons
- **Shape:** `7px` radius (`rounded-lg` derived from `--radius: 0.45rem`).
- **Primary:** Slate Blue fill (`#2c5e8a`) with near-white text for primary playback and connection actions.
- **Capture / Destructive:** Solid Signal Vermilion fill (`#d63a2f`) with pure white text (`#ffffff`) for starting/stopping recording.
- **Outline / Secondary:** Script Paper fill with `1px` Hairline Stone border on the light stage; Obsidian Rail fill with `#282e3a` border inside `.rail-surface`.

### Lined Activity Track (Signature Component)
- High-DPI `<canvas>` on web (`SwiftUI Canvas` on iOS) mounted over `#161a22` dark track bed.
- Top `4px` flat span bar encodes continuous speech/movement regions; vertical energy bars render amplitude bucket-by-bucket; `2px` Slate Blue vertical rules pin bookmarks; white needle tracks the playhead; continuous bottom tick-rail prints evenly spaced timecodes.
- Supports click/drag scrubbing, ARIA `role="slider"` keyboard seeking (`ArrowLeft`/`ArrowRight`, `[`/`]`, `Space`), activity filtering (`All` / `Speech` / `Movement`), `Skip Silence`, and `content-visibility: auto` off-screen pause optimization.

### Lined Transcript Ledger
- Three-column grid (`68px` clickable tabular timecode | `4px` activity-colored vertical seam | `minmax(0, 1fr)` utterance capped at `68ch` + bookmark icon button).
- Active playback segment receives `#e3edf5` (`--selection-wash`) background and switches its vertical seam to Slate Blue.

### Stealth Blackout Cover (iOS Native)
- Full-screen pure black (`#000000`) with `.statusBarHidden(true)` and `.persistentSystemOverlays(.hidden)`.
- Single low-opacity breathing indicator dot (or optional dim standby clock), double-tap silent haptic bookmark, and `1.4s` continuous hold-to-unlock ring.

## Do's and Don'ts

### Do:
- **Do** use semantic CSS variables (`bg-background`, `bg-speech`, `bg-motion`, `text-muted-foreground`) and `.rail-surface` scoping rather than raw Tailwind palette classes or manual `dark:` overrides.
- **Do** label sample/demo recordings explicitly with a `Sample` badge whenever no live device recording is present.
- **Do** keep `mcp-key` strictly out of `localStorage`, `sessionStorage`, `IndexedDB`, and cookies in `mcp.html`.
- **Do** maintain >=44x44pt touch targets and Dynamic Type styles across iPhone, iPad, and iPhone Duo views.

### Don't:
- **Don't** wrap transcript lines or activity peaks in nested decorative cards or add gradients to waveform bars.
- **Don't** use Signal Vermilion or Amber Ochre for non-acoustic UI decoration.
- **Don't** disable the iOS left-edge swipe back gesture or hide recording/stealth status from assistive technologies.
