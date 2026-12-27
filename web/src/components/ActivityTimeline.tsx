import * as React from "react"
import {
  BookmarkPlusIcon,
  FastForwardIcon,
  PauseIcon,
  PlayIcon,
  SkipBackIcon,
  SkipForwardIcon,
} from "lucide-react"

import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import {
  Select,
  SelectContent,
  SelectGroup,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import { Switch } from "@/components/ui/switch"
import { ToggleGroup, ToggleGroupItem } from "@/components/ui/toggle-group"
import {
  Tooltip,
  TooltipContent,
  TooltipTrigger,
} from "@/components/ui/tooltip"
import { formatTimecode } from "@/lib/sampleSessions"
import type {
  ActivityKind,
  ActivitySample,
  ActivitySpike,
  BookmarkMarker,
} from "@/types/revox"

export type ActivityFilter = "all" | "speech" | "motion"

interface ActivityTimelineProps {
  samples: ActivitySample[]
  spikes: ActivitySpike[]
  bookmarks: BookmarkMarker[]
  duration: number
  currentTime: number
  isPlaying: boolean
  isRecordingLive?: boolean
  skipSilence: boolean
  playbackRate: string
  activityFilter: ActivityFilter
  onSeek: (seconds: number) => void
  onTogglePlay: () => void
  onJumpPrev: () => void
  onJumpNext: () => void
  onToggleSkipSilence: (next: boolean) => void
  onChangeRate: (rate: string) => void
  onChangeFilter: (filter: ActivityFilter) => void
  onAddBookmark: () => void
}

const SPEED_ITEMS = [
  { label: "0.75x", value: "0.75" },
  { label: "1.0x", value: "1" },
  { label: "1.25x", value: "1.25" },
  { label: "1.5x", value: "1.5" },
  { label: "2.0x", value: "2" },
]

export function ActivityTimeline({
  samples,
  spikes,
  bookmarks,
  duration,
  currentTime,
  isPlaying,
  isRecordingLive = false,
  skipSilence,
  playbackRate,
  activityFilter,
  onSeek,
  onTogglePlay,
  onJumpPrev,
  onJumpNext,
  onToggleSkipSilence,
  onChangeRate,
  onChangeFilter,
  onAddBookmark,
}: ActivityTimelineProps) {
  const containerRef = React.useRef<HTMLDivElement | null>(null)
  const canvasRef = React.useRef<HTMLCanvasElement | null>(null)
  const isDraggingRef = React.useRef(false)
  const [isSkippedByBrowser, setIsSkippedByBrowser] = React.useState(false)
  const [hoverInfo, setHoverInfo] = React.useState<{
    xPercent: number
    time: number
    kind: ActivityKind
    rmsDb: number
  } | null>(null)

  // Pause canvas redraws when browser skips off-screen rendering (content-visibility: auto)
  React.useEffect(() => {
    const el = containerRef.current
    if (!el) return
    const handleVisibility = (event: Event) => {
      const skipped = (event as Event & { skipped?: boolean }).skipped ?? false
      setIsSkippedByBrowser(skipped)
    }
    el.addEventListener("contentvisibilityautostatechange", handleVisibility)
    return () => {
      el.removeEventListener(
        "contentvisibilityautostatechange",
        handleVisibility
      )
    }
  }, [])

  const drawTimeline = React.useCallback(() => {
    if (isSkippedByBrowser) return
    const canvas = canvasRef.current
    if (!canvas) return
    const rect = canvas.getBoundingClientRect()
    if (rect.width <= 0 || rect.height <= 0) return

    const dpr = Math.min(window.devicePixelRatio || 1, 2)
    const width = Math.floor(rect.width * dpr)
    const height = Math.floor(rect.height * dpr)
    if (canvas.width !== width || canvas.height !== height) {
      canvas.width = width
      canvas.height = height
    }

    const ctx = canvas.getContext("2d")
    if (!ctx) return
    ctx.save()
    ctx.scale(dpr, dpr)

    const styles = getComputedStyle(document.documentElement)
    const speechColor =
      styles.getPropertyValue("--activity-speech").trim() || "#d63a2f"
    const motionColor =
      styles.getPropertyValue("--activity-motion").trim() || "#c87a19"
    const quietColor =
      styles.getPropertyValue("--activity-quiet").trim() || "#384152"
    const playheadColor =
      styles.getPropertyValue("--activity-playhead").trim() || "#f5f3ee"
    const primaryColor =
      styles.getPropertyValue("--primary").trim() || "#2c5e8a"
    const trackMuted =
      styles.getPropertyValue("--track-muted").trim() || "#939cad"

    const w = rect.width
    const h = rect.height
    const padX = 14
    const topBandY = 8
    const plotTop = 20
    const plotBottom = h - 22
    const plotH = Math.max(24, plotBottom - plotTop)
    const plotW = Math.max(10, w - padX * 2)

    ctx.clearRect(0, 0, w, h)

    // Subtle horizontal reference rule at speech threshold
    ctx.strokeStyle = "rgba(255,255,255,0.08)"
    ctx.lineWidth = 1
    ctx.beginPath()
    ctx.moveTo(padX, plotTop + plotH * 0.42)
    ctx.lineTo(w - padX, plotTop + plotH * 0.42)
    ctx.stroke()

    const safeDuration = Math.max(duration, 1)

    // Top continuous activity-band extent strip (flat region coding)
    for (const spike of spikes) {
      if (activityFilter !== "all" && spike.kind !== activityFilter) continue
      const x1 = padX + (spike.startTime / safeDuration) * plotW
      const x2 = padX + (spike.endTime / safeDuration) * plotW
      ctx.fillStyle = spike.kind === "speech" ? speechColor : motionColor
      ctx.fillRect(x1, topBandY, Math.max(3, x2 - x1), 4)
    }

    // Flat acoustic energy bars
    const count = samples.length
    if (count > 0) {
      const step = plotW / count
      const barW = Math.max(2, step - 1.4)
      for (let i = 0; i < count; i += 1) {
        const sample = samples[i]
        const x = padX + i * step
        const barH = Math.max(4, sample.level * plotH)
        const y = plotBottom - barH

        const dimmed =
          (activityFilter === "speech" && sample.kind !== "speech") ||
          (activityFilter === "motion" && sample.kind !== "motion")

        if (sample.kind === "speech") {
          ctx.fillStyle = speechColor
        } else if (sample.kind === "motion") {
          ctx.fillStyle = motionColor
        } else {
          ctx.fillStyle = quietColor
        }
        ctx.globalAlpha = dimmed ? 0.22 : 1
        ctx.fillRect(x, y, barW, barH)
      }
      ctx.globalAlpha = 1
    }

    // Bookmark notches along top track rail
    for (const bm of bookmarks) {
      const bx = padX + (bm.time / safeDuration) * plotW
      ctx.fillStyle = primaryColor
      ctx.fillRect(bx - 1, topBandY - 2, 2, plotBottom - topBandY + 2)
      ctx.beginPath()
      ctx.arc(bx, topBandY + 2, 3.5, 0, Math.PI * 2)
      ctx.fill()
    }

    // Hover crosshair
    if (hoverInfo) {
      const hx = padX + (hoverInfo.xPercent / 100) * plotW
      ctx.strokeStyle = trackMuted
      ctx.setLineDash([3, 3])
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(hx, topBandY)
      ctx.lineTo(hx, plotBottom)
      ctx.stroke()
      ctx.setLineDash([])
    }

    // Playhead needle
    const px = padX + Math.min(1, Math.max(0, currentTime / safeDuration)) * plotW
    ctx.fillStyle = playheadColor
    ctx.fillRect(px - 1, 2, 2, plotBottom + 2)
    ctx.beginPath()
    ctx.moveTo(px - 5, 2)
    ctx.lineTo(px + 5, 2)
    ctx.lineTo(px, 8)
    ctx.closePath()
    ctx.fill()

    ctx.restore()
  }, [
    activityFilter,
    bookmarks,
    currentTime,
    duration,
    hoverInfo,
    isSkippedByBrowser,
    samples,
    spikes,
  ])

  React.useEffect(() => {
    drawTimeline()
    const observer = new ResizeObserver(() => drawTimeline())
    if (canvasRef.current) observer.observe(canvasRef.current)
    return () => observer.disconnect()
  }, [drawTimeline])

  const pointerToTime = (clientX: number) => {
    const canvas = canvasRef.current
    if (!canvas) return { time: 0, xPercent: 0 }
    const rect = canvas.getBoundingClientRect()
    const padX = 14
    const ratio = Math.min(
      1,
      Math.max(0, (clientX - rect.left - padX) / Math.max(1, rect.width - padX * 2))
    )
    return {
      time: ratio * Math.max(duration, 0.1),
      xPercent: ratio * 100,
    }
  }

  const updateHover = (clientX: number) => {
    const { time, xPercent } = pointerToTime(clientX)
    const idx =
      samples.length > 0
        ? Math.min(
            samples.length - 1,
            Math.floor((xPercent / 100) * samples.length)
          )
        : 0
    const s = samples[idx]
    setHoverInfo({
      xPercent,
      time,
      kind: s?.kind ?? "quiet",
      rmsDb: s?.rmsDb ?? -55,
    })
    return time
  }

  const handlePointerDown = (e: React.PointerEvent<HTMLCanvasElement>) => {
    isDraggingRef.current = true
    e.currentTarget.setPointerCapture(e.pointerId)
    const t = updateHover(e.clientX)
    onSeek(t)
  }

  const handlePointerMove = (e: React.PointerEvent<HTMLCanvasElement>) => {
    const t = updateHover(e.clientX)
    if (isDraggingRef.current) {
      onSeek(t)
    }
  }

  const handlePointerUp = () => {
    isDraggingRef.current = false
  }

  const handleKeyDown = (e: React.KeyboardEvent<HTMLDivElement>) => {
    const step = e.shiftKey ? 1 : 5
    if (e.key === "ArrowRight") {
      e.preventDefault()
      onSeek(Math.min(duration, currentTime + step))
    } else if (e.key === "ArrowLeft") {
      e.preventDefault()
      onSeek(Math.max(0, currentTime - step))
    } else if (e.key === " ") {
      e.preventDefault()
      onTogglePlay()
    } else if (e.key === "]") {
      e.preventDefault()
      onJumpNext()
    } else if (e.key === "[") {
      e.preventDefault()
      onJumpPrev()
    }
  }

  const speechCount = spikes.filter((s) => s.kind === "speech").length
  const motionCount = spikes.filter((s) => s.kind === "motion").length
  const tickFractions = [0, 0.2, 0.4, 0.6, 0.8, 1]

  return (
    <section
      ref={containerRef}
      aria-label="Visual acoustic activity seek timeline"
      className="timeline-visibility-guard flex min-w-0 max-w-full flex-col gap-3 border-b bg-secondary/55 px-4 py-4 md:px-6"
    >
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex flex-wrap items-center gap-4 text-xs text-muted-foreground">
          <span className="flex items-center gap-1.5">
            <span className="size-2.5 rounded-xs bg-speech" aria-hidden="true" />
            Active Speech ({speechCount})
          </span>
          <span className="flex items-center gap-1.5">
            <span className="size-2.5 rounded-xs bg-motion" aria-hidden="true" />
            Ambient Movement ({motionCount})
          </span>
          <span className="flex items-center gap-1.5">
            <span className="size-2.5 rounded-xs bg-quiet" aria-hidden="true" />
            Quiet Floor
          </span>
          {isRecordingLive ? (
            <Badge variant="destructive">Live Capture</Badge>
          ) : null}
        </div>

        <div className="flex items-center gap-3">
          {hoverInfo ? (
            <span className="tabular-tc text-xs text-muted-foreground">
              Hover {formatTimecode(hoverInfo.time, true)} · {hoverInfo.kind} ·{" "}
              {hoverInfo.rmsDb} dBFS
            </span>
          ) : null}
          <span className="tabular-tc text-base font-semibold tracking-tight text-foreground">
            {formatTimecode(currentTime, true)}
            <span className="text-muted-foreground">
              {" "}
              / {formatTimecode(duration, true)}
            </span>
          </span>
        </div>
      </div>

      <div
        role="slider"
        tabIndex={0}
        aria-label="Seek audio timeline"
        aria-valuemin={0}
        aria-valuemax={Math.round(duration)}
        aria-valuenow={Math.round(currentTime)}
        aria-valuetext={`${formatTimecode(currentTime, true)} of ${formatTimecode(duration, true)}`}
        onKeyDown={handleKeyDown}
        className="relative overflow-hidden rounded-md border border-sidebar-border bg-track focus-visible:ring-2 focus-visible:ring-ring focus-visible:outline-none"
      >
        <canvas
          ref={canvasRef}
          onPointerDown={handlePointerDown}
          onPointerMove={handlePointerMove}
          onPointerUp={handlePointerUp}
          onPointerLeave={() => {
            isDraggingRef.current = false
            setHoverInfo(null)
          }}
          className="block h-28 w-full cursor-crosshair touch-none"
        />
        <div className="pointer-events-none absolute inset-x-3.5 bottom-1.5 flex justify-between text-[11px] text-track-muted tabular-tc">
          {tickFractions.map((frac) => (
            <span key={frac}>{formatTimecode(duration * frac)}</span>
          ))}
        </div>
      </div>

      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap items-center gap-2">
          <Button onClick={onTogglePlay} size="sm">
            {isPlaying ? (
              <>
                <PauseIcon data-icon="inline-start" />
                Pause
              </>
            ) : (
              <>
                <PlayIcon data-icon="inline-start" />
                Play
              </>
            )}
          </Button>

          <Tooltip>
            <TooltipTrigger
              render={
                <Button variant="outline" size="sm" onClick={onJumpPrev} />
              }
            >
              <SkipBackIcon data-icon="inline-start" />
              Prev Spike
            </TooltipTrigger>
            <TooltipContent>Jump to previous speech or motion onset ([)</TooltipContent>
          </Tooltip>

          <Tooltip>
            <TooltipTrigger
              render={
                <Button variant="outline" size="sm" onClick={onJumpNext} />
              }
            >
              Next Spike
              <SkipForwardIcon data-icon="inline-end" />
            </TooltipTrigger>
            <TooltipContent>Jump to next speech or motion onset (])</TooltipContent>
          </Tooltip>

          <Button variant="outline" size="sm" onClick={onAddBookmark}>
            <BookmarkPlusIcon data-icon="inline-start" />
            Bookmark
          </Button>
        </div>

        <div className="flex flex-wrap items-center gap-3">
          <ToggleGroup
            value={[activityFilter]}
            onValueChange={(values) => {
              const first = values[0] as ActivityFilter | undefined
              if (first) onChangeFilter(first)
            }}
            size="sm"
            variant="outline"
            aria-label="Filter timeline activity visibility"
          >
            <ToggleGroupItem value="all">All</ToggleGroupItem>
            <ToggleGroupItem value="speech">Speech</ToggleGroupItem>
            <ToggleGroupItem value="motion">Movement</ToggleGroupItem>
          </ToggleGroup>

          <label className="flex cursor-pointer items-center gap-2 text-xs font-medium text-foreground">
            <Switch
              checked={skipSilence}
              onCheckedChange={onToggleSkipSilence}
              aria-label="Skip silent regions automatically"
            />
            <FastForwardIcon className="size-3.5 text-muted-foreground" />
            <span>Skip Silence</span>
          </label>

          <Select
            items={SPEED_ITEMS}
            value={playbackRate}
            onValueChange={(val) => {
              if (val) onChangeRate(val)
            }}
          >
            <SelectTrigger size="sm" aria-label="Playback speed">
              <SelectValue />
            </SelectTrigger>
            <SelectContent alignItemWithTrigger={false} side="bottom">
              <SelectGroup>
                {SPEED_ITEMS.map((item) => (
                  <SelectItem key={item.value} value={item.value}>
                    {item.label}
                  </SelectItem>
                ))}
              </SelectGroup>
            </SelectContent>
          </Select>
        </div>
      </div>
    </section>
  )
}
