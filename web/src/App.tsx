import * as React from "react"
import {
  CircleDotIcon,
  CpuIcon,
  DownloadIcon,
  EyeOffIcon,
  MenuIcon,
  MicIcon,
  MoonIcon,
  PauseIcon,
  PlayIcon,
  RadioIcon,
  SlidersHorizontalIcon,
  SquareIcon,
  SunIcon,
} from "lucide-react"

import {
  ActivityTimeline,
  type ActivityFilter,
} from "@/components/ActivityTimeline"
import { RemoteInspector } from "@/components/RemoteInspector"
import { TranscriptLedger } from "@/components/TranscriptLedger"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog"
import { ScrollArea } from "@/components/ui/scroll-area"
import { Separator } from "@/components/ui/separator"
import {
  Sheet,
  SheetContent,
  SheetDescription,
  SheetHeader,
  SheetTitle,
  SheetTrigger,
} from "@/components/ui/sheet"
import { TooltipProvider } from "@/components/ui/tooltip"
import { attachReVoxMcpBridge } from "@/lib/mcpBridge"
import { BrowserLocalRecorder, ReVoxLanClient } from "@/lib/revoxClient"
import {
  SAMPLE_SESSIONS,
  computeActivityRatio,
  computeActivitySpikes,
  formatTimecode,
} from "@/lib/sampleSessions"
import { cn } from "@/lib/utils"
import type {
  ActivityKind,
  ActivitySample,
  ConnectionMode,
  McpToolLogEntry,
  RecordingSession,
  TranscriptSegment,
} from "@/types/revox"

export function App() {
  const [sessions, setSessions] =
    React.useState<RecordingSession[]>(SAMPLE_SESSIONS)
  const [activeSessionId, setActiveSessionId] = React.useState<string>(
    SAMPLE_SESSIONS[0].id
  )
  const [isDarkTheme, setIsDarkTheme] = React.useState(false)

  // Playback state
  const [isPlaying, setIsPlaying] = React.useState(false)
  const [currentTime, setCurrentTime] = React.useState(58.0)
  const [playbackRate, setPlaybackRate] = React.useState("1")
  const [skipSilence, setSkipSilence] = React.useState(false)
  const [activityFilter, setActivityFilter] =
    React.useState<ActivityFilter>("all")
  const [searchQuery, setSearchQuery] = React.useState("")

  // Capture & remote state
  const [connectionMode, setConnectionMode] =
    React.useState<ConnectionMode>("standalone")
  const [connectionError, setConnectionError] = React.useState<string | null>(
    null
  )
  const [lanUrl, setLanUrl] = React.useState("http://192.168.1.42:8421")
  const [lanPin, setLanPin] = React.useState("")
  const [remoteDeviceName, setRemoteDeviceName] =
    React.useState("iPhone Duo (Sample)")

  const [isRecording, setIsRecording] = React.useState(false)
  const [isPaused, setIsPaused] = React.useState(false)
  const [isStealthActive, setIsStealthActive] = React.useState(false)
  const [liveElapsed, setLiveElapsed] = React.useState(0)
  const [liveLevel, setLiveLevel] = React.useState(0.08)
  const [liveActivity, setLiveActivity] = React.useState<ActivityKind>("quiet")
  const [liveSamples, setLiveSamples] = React.useState<ActivitySample[]>([])
  const [liveSegments, setLiveSegments] = React.useState<TranscriptSegment[]>(
    []
  )
  const [livePartialTranscript, setLivePartialTranscript] = React.useState("")
  const [captureError, setCaptureError] = React.useState<string | null>(null)
  const [mcpLogs, setMcpLogs] = React.useState<McpToolLogEntry[]>([])

  const audioElRef = React.useRef<HTMLAudioElement | null>(null)
  const lanClientRef = React.useRef<ReVoxLanClient | null>(null)
  const browserRecorderRef = React.useRef<BrowserLocalRecorder | null>(null)

  const activeSession = React.useMemo(
    () => sessions.find((s) => s.id === activeSessionId) ?? sessions[0],
    [sessions, activeSessionId]
  )

  const displayedSamples = isRecording ? liveSamples : activeSession.activitySamples
  const displayedDuration = isRecording
    ? Math.max(15, liveElapsed)
    : activeSession.duration
  const displayedTime = isRecording ? liveElapsed : currentTime
  const displayedSegments = isRecording
    ? liveSegments
    : activeSession.transcript

  const activeSpikes = React.useMemo(
    () =>
      computeActivitySpikes(
        activeSession.id,
        displayedSamples,
        displayedDuration
      ),
    [activeSession.id, displayedSamples, displayedDuration]
  )

  // Apply theme class
  React.useEffect(() => {
    document.documentElement.classList.toggle("dark", isDarkTheme)
  }, [isDarkTheme])

  // Sync HTMLAudioElement if active session has local recorded audioObjectUrl
  React.useEffect(() => {
    const audio = audioElRef.current
    if (!audio) return
    if (activeSession.audioObjectUrl) {
      audio.src = activeSession.audioObjectUrl
      audio.playbackRate = Number(playbackRate)
    } else {
      audio.removeAttribute("src")
    }
  }, [activeSession.audioObjectUrl, playbackRate])

  // Playback timer loop (real audio element OR synthetic playback for sample sessions)
  React.useEffect(() => {
    if (!isPlaying || isRecording) return
    const rate = Number(playbackRate) || 1
    const audio = audioElRef.current
    if (audio && activeSession.audioObjectUrl) {
      audio.playbackRate = rate
      audio.currentTime = currentTime
      audio.play().catch(() => undefined)
    }

    const interval = window.setInterval(() => {
      setCurrentTime((prev) => {
        let next =
          audio && activeSession.audioObjectUrl && !audio.paused
            ? audio.currentTime
            : prev + 0.1 * rate

        if (skipSilence && activeSession.activitySamples.length > 0) {
          const ratio = Math.min(
            1,
            Math.max(0, next / Math.max(0.1, activeSession.duration))
          )
          const idx = Math.min(
            activeSession.activitySamples.length - 1,
            Math.floor(ratio * activeSession.activitySamples.length)
          )
          if (activeSession.activitySamples[idx]?.kind === "quiet") {
            const nextSpike = activeSpikes.find((sp) => sp.startTime > next + 0.25)
            if (nextSpike && nextSpike.startTime - next > 1.2) {
              next = Math.max(0, nextSpike.startTime - 0.15)
              if (audio && activeSession.audioObjectUrl) {
                audio.currentTime = next
              }
            }
          }
        }

        if (next >= activeSession.duration) {
          setIsPlaying(false)
          audio?.pause()
          return activeSession.duration
        }
        return Number(next.toFixed(2))
      })
    }, 100)

    return () => {
      window.clearInterval(interval)
      audio?.pause()
    }
  }, [
    activeSession.activitySamples,
    activeSession.audioObjectUrl,
    activeSession.duration,
    activeSpikes,
    currentTime,
    isPlaying,
    isRecording,
    playbackRate,
    skipSilence,
  ])

  const appendMcpLog = React.useCallback(
    (tool: string, summary: string, origin: "mcp-page" | "remote-ui") => {
      const now = new Date().toLocaleTimeString([], {
        hour12: false,
        hour: "2-digit",
        minute: "2-digit",
        second: "2-digit",
      })
      setMcpLogs((prev) => [
        {
          id: `${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
          timestamp: now,
          tool,
          summary,
          origin,
        },
        ...prev.slice(0, 24),
      ])
    },
    []
  )

  const handleSeek = React.useCallback(
    (seconds: number, targetSessionId?: string) => {
      const session = targetSessionId
        ? sessions.find((s) => s.id === targetSessionId)
        : activeSession
      if (!session) return false
      if (targetSessionId && targetSessionId !== activeSessionId) {
        setActiveSessionId(targetSessionId)
        setIsPlaying(false)
      }
      const clamped = Math.min(Math.max(0, seconds), Math.max(0.1, session.duration))
      setCurrentTime(Number(clamped.toFixed(2)))
      if (audioElRef.current && session.audioObjectUrl) {
        audioElRef.current.currentTime = clamped
      }
      if (connectionMode === "lan" && lanClientRef.current) {
        lanClientRef.current
          .sendCommand("/api/seek", { sessionId: session.id, time: clamped })
          .catch(() => undefined)
      }
      return true
    },
    [activeSession, activeSessionId, connectionMode, sessions]
  )

  const handleJumpNext = React.useCallback(() => {
    const filtered = activeSpikes.filter(
      (s) => activityFilter === "all" || s.kind === activityFilter
    )
    const next = filtered.find((s) => s.startTime > currentTime + 0.35)
    if (next) {
      handleSeek(next.startTime)
    } else if (filtered[0]) {
      handleSeek(filtered[0].startTime)
    }
  }, [activeSpikes, activityFilter, currentTime, handleSeek])

  const handleJumpPrev = React.useCallback(() => {
    const filtered = activeSpikes.filter(
      (s) => activityFilter === "all" || s.kind === activityFilter
    )
    const prev = [...filtered]
      .reverse()
      .find((s) => s.startTime < currentTime - 0.8)
    if (prev) {
      handleSeek(prev.startTime)
    } else if (filtered[0]) {
      handleSeek(filtered[0].startTime)
    }
  }, [activeSpikes, activityFilter, currentTime, handleSeek])

  const handleAddBookmark = React.useCallback(
    (targetSessionId?: string, timeSeconds?: number, note?: string) => {
      const sid = targetSessionId ?? activeSession.id
      const t =
        typeof timeSeconds === "number"
          ? timeSeconds
          : isRecording
            ? liveElapsed
            : currentTime
      const label = note?.trim() || `Marked at ${formatTimecode(t, true)}`

      if (isRecording && browserRecorderRef.current) {
        const bm = browserRecorderRef.current.addBookmark(label)
        appendMcpLog("add_bookmark", `Live mark ${formatTimecode(bm.time, true)}`, "remote-ui")
        return bm
      }

      const marker = {
        id: `bm-${Date.now()}`,
        time: Number(t.toFixed(2)),
        note: label,
      }
      let found = false
      setSessions((prev) =>
        prev.map((s) => {
          if (s.id !== sid) return s
          found = true
          return { ...s, bookmarks: [...s.bookmarks, marker] }
        })
      )
      if (connectionMode === "lan" && lanClientRef.current) {
        lanClientRef.current
          .sendCommand("/api/bookmark", { sessionId: sid, time: t, note: label })
          .catch(() => undefined)
      }
      return found ? marker : marker
    },
    [
      activeSession.id,
      appendMcpLog,
      connectionMode,
      currentTime,
      isRecording,
      liveElapsed,
    ]
  )

  const handleToggleSegmentBookmark = React.useCallback(
    (segmentId: string) => {
      setSessions((prev) =>
        prev.map((s) => {
          if (s.id !== activeSession.id) return s
          return {
            ...s,
            transcript: s.transcript.map((seg) =>
              seg.id === segmentId
                ? { ...seg, isBookmarked: !seg.isBookmarked }
                : seg
            ),
          }
        })
      )
    },
    [activeSession.id]
  )

  const handleConnectLan = React.useCallback(async () => {
    setConnectionMode("connecting")
    setConnectionError(null)
    const client = new ReVoxLanClient({ baseUrl: lanUrl, pin: lanPin })
    try {
      const status = await client.fetchStatus()
      const remoteRecordings = await client.fetchRecordings()
      lanClientRef.current = client
      setRemoteDeviceName(status.deviceName)
      setIsRecording(status.isRecording)
      setIsPaused(status.isPaused)
      setIsStealthActive(status.isStealthActive)
      setLiveElapsed(status.elapsed)
      setLiveLevel(status.currentLevel)
      setConnectionMode("lan")
      if (remoteRecordings.length > 0) {
        setSessions(remoteRecordings)
        setActiveSessionId(remoteRecordings[0].id)
      }
      client.connectWebSocket(
        (snapshot) => {
          setIsRecording(snapshot.isRecording)
          setIsPaused(snapshot.isPaused)
          setIsStealthActive(snapshot.isStealthActive)
          setLiveElapsed(snapshot.elapsed)
          setLiveLevel(snapshot.currentLevel)
          setLiveActivity(snapshot.currentActivity)
          setLivePartialTranscript(snapshot.livePartialTranscript)
        },
        () => {
          setConnectionMode("standalone")
        }
      )
    } catch (err) {
      setConnectionMode("error")
      setConnectionError(
        err instanceof Error
          ? `${err.message}. Verify ReVox iOS Remote Server is enabled on the same Wi-Fi.`
          : "Unable to reach iOS LAN endpoint."
      )
    }
  }, [lanPin, lanUrl])

  const handleDisconnectLan = React.useCallback(() => {
    lanClientRef.current?.disconnect()
    lanClientRef.current = null
    setConnectionMode("standalone")
    setConnectionError(null)
  }, [])

  const handleToggleStealth = React.useCallback(
    async (enabled: boolean) => {
      setIsStealthActive(enabled)
      if (connectionMode === "lan" && lanClientRef.current) {
        try {
          await lanClientRef.current.sendCommand("/api/stealth", { enabled })
        } catch {
          // Keep optimistic UI state and let next WS frame reconcile
        }
      }
    },
    [connectionMode]
  )

  const handleControlRecording = React.useCallback(
    async (
      action: "start" | "stop" | "pause" | "resume" | "toggle_stealth",
      options?: { title?: string; stealth?: boolean }
    ): Promise<Record<string, unknown>> => {
      setCaptureError(null)

      if (action === "toggle_stealth") {
        const next =
          typeof options?.stealth === "boolean"
            ? options.stealth
            : !isStealthActive
        await handleToggleStealth(next)
        return { isStealthActive: next, mode: connectionMode }
      }

      if (connectionMode === "lan" && lanClientRef.current) {
        const pathMap = {
          start: "/api/record/start",
          stop: "/api/record/stop",
          pause: "/api/record/pause",
          resume: "/api/record/resume",
        }
        await lanClientRef.current.sendCommand(pathMap[action], {
          title: options?.title,
          stealth: options?.stealth ?? isStealthActive,
        })
        if (action === "stop") {
          const updated = await lanClientRef.current.fetchRecordings()
          if (updated.length > 0) {
            setSessions(updated)
            setActiveSessionId(updated[0].id)
          }
        }
        return { ok: true, action, mode: "lan" }
      }

      // Standalone local browser Web Audio capture
      if (action === "start") {
        if (isRecording) return { ok: true, alreadyRecording: true }
        setIsPlaying(false)
        setLiveSamples([])
        setLiveSegments([])
        setLiveElapsed(0)
        setLivePartialTranscript("")
        const rec = new BrowserLocalRecorder()
        try {
          await rec.start("zh-TW", {
            onTick: ({ elapsed, level, kind, sample, livePartial }) => {
              setLiveElapsed(elapsed)
              setLiveLevel(level)
              setLiveActivity(kind)
              setLivePartialTranscript(livePartial)
              setLiveSamples((prev) => [...prev.slice(-240), sample])
            },
            onSegment: (seg) => {
              setLiveSegments((prev) => [...prev, seg])
            },
          })
          browserRecorderRef.current = rec
          setIsRecording(true)
          setIsPaused(false)
          if (options?.stealth) setIsStealthActive(true)
          return { ok: true, action: "start", mode: "browser-mic" }
        } catch (err) {
          const msg =
            err instanceof Error
              ? err.message
              : "Browser microphone permission was denied."
          setCaptureError(msg)
          return { ok: false, error: msg }
        }
      }

      if (action === "pause" && browserRecorderRef.current) {
        browserRecorderRef.current.pause()
        setIsPaused(true)
        return { ok: true, action: "pause" }
      }

      if (action === "resume" && browserRecorderRef.current) {
        browserRecorderRef.current.resume()
        setIsPaused(false)
        return { ok: true, action: "resume" }
      }

      if (action === "stop" && browserRecorderRef.current) {
        const saved = await browserRecorderRef.current.stop(
          options?.title || ""
        )
        browserRecorderRef.current = null
        setIsRecording(false)
        setIsPaused(false)
        setLivePartialTranscript("")
        setSessions((prev) => [saved, ...prev])
        setActiveSessionId(saved.id)
        setCurrentTime(0)
        return {
          ok: true,
          action: "stop",
          sessionId: saved.id,
          duration: saved.duration,
        }
      }

      return { ok: true, action }
    },
    [connectionMode, handleToggleStealth, isRecording, isStealthActive]
  )

  // Wire up BroadcastChannel MCP bridge so mcp.html queries/controls this live studio
  React.useEffect(() => {
    return attachReVoxMcpBridge({
      getSessions: () => sessions,
      getActiveSessionId: () => activeSessionId,
      getPlaybackTime: () => currentTime,
      getStatus: () => ({
        mode: connectionMode,
        isRecording,
        isPaused,
        isStealthActive,
        deviceName:
          connectionMode === "lan" ? remoteDeviceName : "Browser Local Studio",
        lanUrl,
      }),
      seekTo: (sid, t) => handleSeek(t, sid),
      controlRecording: handleControlRecording,
      addBookmark: (sid, t, note) => handleAddBookmark(sid, t, note),
      onToolExecuted: (tool, summary) =>
        appendMcpLog(tool, summary, "mcp-page"),
    })
  }, [
    activeSessionId,
    appendMcpLog,
    connectionMode,
    currentTime,
    handleAddBookmark,
    handleControlRecording,
    handleSeek,
    isPaused,
    isRecording,
    isStealthActive,
    lanUrl,
    remoteDeviceName,
    sessions,
  ])

  const exportMarkdown = React.useMemo(() => {
    const lines = [
      `# ${activeSession.title}`,
      "",
      `- Device: ${activeSession.deviceName}`,
      `- Duration: ${formatTimecode(activeSession.duration, true)}`,
      `- Speech activity: ${computeActivityRatio(activeSession.activitySamples, "speech")}%`,
      "",
      "## Transcript",
      "",
      ...activeSession.transcript.map(
        (seg) =>
          `- **${formatTimecode(seg.startTime, true)}** (${seg.speakerLabel}): ${seg.text}`
      ),
    ]
    return lines.join("\n")
  }, [activeSession])

  const downloadExport = (format: "md" | "json") => {
    const content =
      format === "md" ? exportMarkdown : JSON.stringify(activeSession, null, 2)
    const mime = format === "md" ? "text/markdown" : "application/json"
    const blob = new Blob([content], { type: mime })
    const url = URL.createObjectURL(blob)
    const a = document.createElement("a")
    a.href = url
    a.download = `${activeSession.id}.${format}`
    a.click()
    URL.revokeObjectURL(url)
  }

  const railBody = (
    <div className="rail-surface flex h-full flex-col bg-sidebar text-sidebar-foreground">
      <div className="flex items-center justify-between border-b border-sidebar-border px-4 py-4">
        <div className="flex items-center gap-2.5">
          <span
            className={cn(
              "size-2.5 rounded-xs",
              isRecording
                ? "bg-speech"
                : connectionMode === "lan"
                  ? "bg-live"
                  : "bg-primary"
            )}
            aria-hidden="true"
          />
          <h1 className="text-lg font-semibold tracking-tight text-sidebar-foreground">
            ReVox
          </h1>
        </div>
        <Badge
          variant={connectionMode === "lan" ? "default" : "secondary"}
        >
          {connectionMode === "lan" ? "LAN Live" : "Local"}
        </Badge>
      </div>

      <div className="flex flex-col gap-2 border-b border-sidebar-border p-3">
        {isRecording ? (
          <div className="flex gap-2">
            <Button
              variant="destructive"
              size="sm"
              className="flex-1"
              onClick={() => handleControlRecording("stop")}
            >
              <SquareIcon data-icon="inline-start" />
              Stop ({formatTimecode(liveElapsed)})
            </Button>
            <Button
              variant="secondary"
              size="sm"
              onClick={() =>
                handleControlRecording(isPaused ? "resume" : "pause")
              }
              aria-label={isPaused ? "Resume recording" : "Pause recording"}
            >
              {isPaused ? <PlayIcon /> : <PauseIcon />}
            </Button>
          </div>
        ) : (
          <Button
            variant="destructive"
            size="sm"
            className="w-full justify-center"
            onClick={() => handleControlRecording("start")}
          >
            <CircleDotIcon data-icon="inline-start" />
            {connectionMode === "lan" ? "Start iOS Capture" : "Record Local Mic"}
          </Button>
        )}

        <Button
          variant="outline"
          size="sm"
          className="w-full justify-between"
          onClick={() => handleToggleStealth(!isStealthActive)}
        >
          <span className="flex items-center gap-2">
            <EyeOffIcon className="size-3.5" />
            Dark-Screen Stealth
          </span>
          <span className="tabular-tc text-[11px]">
            {isStealthActive ? "ON" : "OFF"}
          </span>
        </Button>
      </div>

      <ScrollArea className="min-h-0 flex-1">
        <div className="flex flex-col gap-1 p-2.5">
          {sessions.map((session) => {
            const isSelected = session.id === activeSession.id
            const speechPct = computeActivityRatio(
              session.activitySamples,
              "speech"
            )
            const motionPct = computeActivityRatio(
              session.activitySamples,
              "motion"
            )
            return (
              <button
                key={session.id}
                type="button"
                onClick={() => {
                  setActiveSessionId(session.id)
                  setIsPlaying(false)
                  setCurrentTime(0)
                }}
                className={cn(
                  "flex flex-col gap-1 rounded-md px-3 py-2.5 text-left transition-colors focus-visible:ring-2 focus-visible:ring-sidebar-ring focus-visible:outline-none",
                  isSelected
                    ? "bg-sidebar-accent text-sidebar-accent-foreground"
                    : "text-sidebar-foreground/80 hover:bg-sidebar-accent/60 hover:text-sidebar-foreground"
                )}
              >
                <div className="flex items-center justify-between gap-2">
                  <span className="truncate text-xs font-semibold">
                    {session.title}
                  </span>
                </div>
                <div className="flex items-center justify-between gap-2 text-[11px] text-sidebar-foreground/65 tabular-tc">
                  <span>{formatTimecode(session.duration)}</span>
                  <span>
                    {speechPct}% speech · {motionPct}% motion
                  </span>
                </div>
              </button>
            )
          })}
        </div>
      </ScrollArea>

      <div className="flex items-center justify-between border-t border-sidebar-border px-4 py-3 text-xs text-sidebar-foreground/75">
        <a
          href="mcp.html"
          className="flex items-center gap-1.5 font-medium underline-offset-4 hover:text-sidebar-foreground hover:underline"
        >
          <CpuIcon className="size-3.5" />
          MCP Page
        </a>
        <span className="tabular-tc text-[11px]">7 WebMCP tools</span>
      </div>
    </div>
  )

  return (
    <TooltipProvider>
      <div className="grid h-dvh w-full grid-cols-1 overflow-hidden bg-background text-foreground lg:grid-cols-[288px_1fr]">
        <audio ref={audioElRef} className="hidden" />

        {/* Persistent desktop obsidian-slate rail */}
        <nav aria-label="Recording sessions" className="hidden min-h-0 lg:block">
          {railBody}
        </nav>

        {/* Main Studio Stage */}
        <main className="flex min-h-0 min-w-0 max-w-full flex-col overflow-hidden">
          <header className="flex h-14 shrink-0 items-center justify-between gap-3 border-b bg-background px-4 md:px-6">
            <div className="flex min-w-0 items-center gap-2.5">
              <Sheet>
                <SheetTrigger
                  render={
                    <Button
                      variant="ghost"
                      size="icon-sm"
                      className="lg:hidden"
                      aria-label="Open sessions rail"
                    />
                  }
                >
                  <MenuIcon />
                </SheetTrigger>
                <SheetContent side="left" className="w-72 p-0">
                  <SheetHeader className="sr-only">
                    <SheetTitle>ReVox Sessions</SheetTitle>
                    <SheetDescription>
                      Switch recordings or control remote capture.
                    </SheetDescription>
                  </SheetHeader>
                  {railBody}
                </SheetContent>
              </Sheet>

              <h2 className="truncate text-lg font-semibold tracking-tight text-foreground">
                {isRecording ? "Live Recording Session" : activeSession.title}
              </h2>

              {activeSession.isSample && !isRecording ? (
                <Badge variant="outline">Sample</Badge>
              ) : null}
            </div>

            <div className="flex shrink-0 items-center gap-2">
              <Badge variant="secondary" className="hidden sm:inline-flex">
                <RadioIcon className="size-3" />
                {connectionMode === "lan"
                  ? remoteDeviceName
                  : activeSession.deviceName}
              </Badge>

              <Button
                size="sm"
                variant="outline"
                render={<a href="mcp.html" />}
                nativeButton={false}
                className="hidden md:inline-flex"
              >
                <CpuIcon data-icon="inline-start" />
                MCP Page
              </Button>

              <Dialog>
                <DialogTrigger
                  render={<Button size="sm" variant="outline" />}
                >
                  <DownloadIcon data-icon="inline-start" />
                  <span className="hidden sm:inline">Export</span>
                </DialogTrigger>
                <DialogContent>
                  <DialogHeader>
                    <DialogTitle>Export Recording &amp; Transcript</DialogTitle>
                    <DialogDescription>
                      Download the timestamped transcript as Markdown or full
                      activity-envelope JSON compatible with ReVox iOS.
                    </DialogDescription>
                  </DialogHeader>
                  <pre className="max-h-60 overflow-auto rounded-md border bg-secondary p-3 text-xs leading-relaxed text-foreground">
                    {exportMarkdown}
                  </pre>
                  <div className="flex justify-end gap-2">
                    <Button
                      variant="outline"
                      size="sm"
                      onClick={() => downloadExport("json")}
                    >
                      Download JSON
                    </Button>
                    <Button size="sm" onClick={() => downloadExport("md")}>
                      Download Markdown
                    </Button>
                  </div>
                </DialogContent>
              </Dialog>

              <Button
                size="icon-sm"
                variant="ghost"
                onClick={() => setIsDarkTheme((v) => !v)}
                aria-label={
                  isDarkTheme
                    ? "Switch to warm script-paper theme"
                    : "Switch to dark studio theme"
                }
              >
                {isDarkTheme ? <SunIcon /> : <MoonIcon />}
              </Button>

              <Sheet>
                <SheetTrigger
                  render={
                    <Button
                      size="icon-sm"
                      variant="outline"
                      className="xl:hidden"
                      aria-label="Open peaks, remote, and MCP inspector"
                    />
                  }
                >
                  <SlidersHorizontalIcon />
                </SheetTrigger>
                <SheetContent side="right" className="w-80 p-0">
                  <SheetHeader className="sr-only">
                    <SheetTitle>Inspector</SheetTitle>
                    <SheetDescription>
                      Activity spikes, LAN remote settings, and MCP Pages bridge.
                    </SheetDescription>
                  </SheetHeader>
                  <RemoteInspector
                    spikes={activeSpikes}
                    bookmarks={activeSession.bookmarks}
                    connectionMode={connectionMode}
                    connectionError={connectionError}
                    deviceName={remoteDeviceName}
                    lanUrl={lanUrl}
                    lanPin={lanPin}
                    isStealthActive={isStealthActive}
                    liveLevel={liveLevel}
                    mcpLogs={mcpLogs}
                    onLanUrlChange={setLanUrl}
                    onLanPinChange={setLanPin}
                    onConnectLan={handleConnectLan}
                    onDisconnectLan={handleDisconnectLan}
                    onToggleStealth={handleToggleStealth}
                    onSeek={(t) => handleSeek(t)}
                  />
                </SheetContent>
              </Sheet>
            </div>
          </header>

          {captureError ? (
            <div className="px-4 pt-3 md:px-6">
              <Alert variant="destructive">
                <MicIcon />
                <AlertTitle>Microphone Capture Blocked</AlertTitle>
                <AlertDescription>{captureError}</AlertDescription>
              </Alert>
            </div>
          ) : null}

          {isRecording ? (
            <div className="flex flex-wrap items-center justify-between gap-2 border-b bg-destructive/10 px-4 py-2 text-xs md:px-6">
              <div className="flex items-center gap-2 font-medium text-destructive">
                <CircleDotIcon className="size-3.5" />
                <span>
                  {isPaused ? "Capture Paused" : "Capturing Audio"} ·{" "}
                  {liveActivity.toUpperCase()}
                </span>
                {isStealthActive ? (
                  <Badge variant="outline">iOS Dark Screen Armed</Badge>
                ) : null}
              </div>
              <span className="tabular-tc text-muted-foreground">
                Input level {Math.round(liveLevel * 100)}%
              </span>
            </div>
          ) : null}

          <ActivityTimeline
            samples={displayedSamples}
            spikes={activeSpikes}
            bookmarks={activeSession.bookmarks}
            duration={displayedDuration}
            currentTime={displayedTime}
            isPlaying={isPlaying}
            isRecordingLive={isRecording}
            skipSilence={skipSilence}
            playbackRate={playbackRate}
            activityFilter={activityFilter}
            onSeek={(t) => handleSeek(t)}
            onTogglePlay={() => setIsPlaying((v) => !v)}
            onJumpPrev={handleJumpPrev}
            onJumpNext={handleJumpNext}
            onToggleSkipSilence={setSkipSilence}
            onChangeRate={setPlaybackRate}
            onChangeFilter={setActivityFilter}
            onAddBookmark={() => handleAddBookmark()}
          />

          <div className="grid min-h-0 flex-1 grid-cols-1 xl:grid-cols-[1fr_320px]">
            <TranscriptLedger
              segments={displayedSegments}
              livePartialTranscript={livePartialTranscript}
              currentTime={displayedTime}
              searchQuery={searchQuery}
              onSearchChange={setSearchQuery}
              onSeek={(t) => handleSeek(t)}
              onToggleSegmentBookmark={handleToggleSegmentBookmark}
            />

            <div className="hidden min-h-0 xl:block">
              <RemoteInspector
                spikes={activeSpikes}
                bookmarks={activeSession.bookmarks}
                connectionMode={connectionMode}
                connectionError={connectionError}
                deviceName={remoteDeviceName}
                lanUrl={lanUrl}
                lanPin={lanPin}
                isStealthActive={isStealthActive}
                liveLevel={liveLevel}
                mcpLogs={mcpLogs}
                onLanUrlChange={setLanUrl}
                onLanPinChange={setLanPin}
                onConnectLan={handleConnectLan}
                onDisconnectLan={handleDisconnectLan}
                onToggleStealth={handleToggleStealth}
                onSeek={(t) => handleSeek(t)}
              />
            </div>
          </div>

          <Separator className="sr-only" />
        </main>
      </div>
    </TooltipProvider>
  )
}

export default App
