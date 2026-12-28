import * as React from "react"
import {
  AudioLinesIcon,
  CircleDotIcon,
  CpuIcon,
  DownloadIcon,
  EyeOffIcon,
  GlobeIcon,
  KeyRoundIcon,
  LockIcon,
  LockOpenIcon,
  MapPinIcon,
  MenuIcon,
  MicIcon,
  MoonIcon,
  PauseIcon,
  PictureInPicture2Icon,
  PlayIcon,
  RadioIcon,
  SlidersHorizontalIcon,
  SquareIcon,
  SunIcon,
  UsersIcon,
} from "lucide-react"

import {
  ActivityTimeline,
  type ActivityFilter,
} from "@/components/ActivityTimeline"
import { CallImportDialog } from "@/components/CallImportDialog"
import { LiveCaptionStage } from "@/components/LiveCaptionStage"
import { RemoteInspector } from "@/components/RemoteInspector"
import { TranscriptLedger } from "@/components/TranscriptLedger"
import { YouTubeImportDialog } from "@/components/YouTubeImportDialog"
import { YouTubePlayerStrip } from "@/components/YouTubePlayerStrip"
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
import {
  Select,
  SelectContent,
  SelectGroup,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import { Separator } from "@/components/ui/separator"
import {
  Sheet,
  SheetContent,
  SheetDescription,
  SheetHeader,
  SheetTitle,
  SheetTrigger,
} from "@/components/ui/sheet"
import { ToggleGroup, ToggleGroupItem } from "@/components/ui/toggle-group"
import { TooltipProvider } from "@/components/ui/tooltip"
import {
  PlaybackAudioEnhancer,
  formatCaptureModeLabel,
} from "@/lib/audioEnhancer"
import {
  type AppUILanguage,
  SPEECH_LOCALE_OPTIONS,
  type SpeechLocaleChoice,
  UI_LANGUAGE_OPTIONS,
  resolveSpeechLocale,
  t,
} from "@/lib/i18n"
import { attachReVoxMcpBridge } from "@/lib/mcpBridge"
import {
  isWebAuthnPasskeySupported,
  registerPasskeyForSession,
  verifyPasskeyForSession,
} from "@/lib/passkeyAuth"
import {
  captureBrowserLocation,
  clusterPlaces,
  formatLocationLabel,
} from "@/lib/placeRegistry"
import { BrowserLocalRecorder, ReVoxLanClient } from "@/lib/revoxClient"
import {
  SAMPLE_SESSIONS,
  computeActivityRatio,
  computeActivitySpikes,
  formatTimecode,
} from "@/lib/sampleSessions"
import { scanSessionSleepBreathing } from "@/lib/sleepBreathingAnalyzer"
import { WebPiPMonitor, isBrowserPiPSupported } from "@/lib/webPipMonitor"
import { cn } from "@/lib/utils"
import {
  formatVoiceGenderLabel,
  summarizeParticipants,
} from "@/lib/voiceDiarizer"
import { reconcileVoicePeople } from "@/lib/voicePersonRegistry"
import {
  buildYouTubeTestSession,
  fetchYouTubeOEmbed,
  parseYouTubeUrl,
} from "@/lib/youtubeInput"
import type {
  ActivityKind,
  ActivitySample,
  AudioCaptureMode,
  ConnectionMode,
  McpToolLogEntry,
  PlaybackEnhancementMode,
  RecordingSession,
  SpeakerProfile,
  TranscriptSegment,
  VoicePerson,
} from "@/types/revox"

export function App() {
  const initialRegistry = React.useMemo(
    () => reconcileVoicePeople(SAMPLE_SESSIONS),
    []
  )
  const [sessions, setSessions] = React.useState<RecordingSession[]>(
    () => initialRegistry.sessions
  )
  const [voicePeople, setVoicePeople] = React.useState<VoicePerson[]>(
    () => initialRegistry.people
  )
  const [filterPersonId, setFilterPersonId] = React.useState<string | null>(
    null
  )
  const [filterPlaceId, setFilterPlaceId] = React.useState<string | null>(null)
  const [captureMode, setCaptureMode] =
    React.useState<AudioCaptureMode>("standard")
  const [playbackEnhancement, setPlaybackEnhancement] =
    React.useState<PlaybackEnhancementMode>("original")
  const [lanPasskeyCredentialId, setLanPasskeyCredentialId] = React.useState<
    string | null
  >(null)
  const [uiLanguage, setUiLanguage] = React.useState<AppUILanguage>("auto")
  const [speechLocaleChoice, setSpeechLocaleChoice] =
    React.useState<SpeechLocaleChoice>("auto")
  const [showCCSubtitles, setShowCCSubtitles] = React.useState(true)
  const [isScanningSleep, setIsScanningSleep] = React.useState(false)
  const [isPipActive, setIsPipActive] = React.useState(false)
  const pipMonitorRef = React.useRef<WebPiPMonitor | null>(null)
  const effectiveSpeechLocale = React.useMemo(
    () => resolveSpeechLocale(speechLocaleChoice, uiLanguage),
    [speechLocaleChoice, uiLanguage]
  )
  const [activeSessionId, setActiveSessionId] = React.useState<string>(
    initialRegistry.sessions[0].id
  )
  const [isDarkTheme, setIsDarkTheme] = React.useState(false)

  // Playback state
  const [isPlaying, setIsPlaying] = React.useState(false)
  const [currentTime, setCurrentTime] = React.useState(58.0)
  const [ytSeekVersion, setYtSeekVersion] = React.useState(0)
  const [playbackRate, setPlaybackRate] = React.useState("1")
  const [skipSilence, setSkipSilence] = React.useState(false)
  const [activityFilter, setActivityFilter] =
    React.useState<ActivityFilter>("all")
  const [searchQuery, setSearchQuery] = React.useState("")
  const [selectedSpeakerId, setSelectedSpeakerId] = React.useState<
    string | null
  >(null)

  // Per-recording Passkey authorization state (memory-only; never written to shared origin storage)
  const [unlockedSessionIds, setUnlockedSessionIds] = React.useState<
    Set<string>
  >(() => new Set())
  const [passkeyBusy, setPasskeyBusy] = React.useState(false)
  const [passkeyError, setPasskeyError] = React.useState<string | null>(null)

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
  const [liveSpeakers, setLiveSpeakers] = React.useState<SpeakerProfile[]>([])
  const [livePartialTranscript, setLivePartialTranscript] = React.useState("")
  const [captureError, setCaptureError] = React.useState<string | null>(null)
  const [mcpLogs, setMcpLogs] = React.useState<McpToolLogEntry[]>([])

  const audioElRef = React.useRef<HTMLAudioElement | null>(null)
  const enhancerRef = React.useRef<PlaybackAudioEnhancer | null>(null)
  const lanClientRef = React.useRef<ReVoxLanClient | null>(null)
  const browserRecorderRef = React.useRef<BrowserLocalRecorder | null>(null)

  const places = React.useMemo(() => clusterPlaces(sessions), [sessions])

  const activeSession = React.useMemo(
    () => sessions.find((s) => s.id === activeSessionId) ?? sessions[0],
    [sessions, activeSessionId]
  )

  const isSessionLocked = React.useCallback(
    (session: RecordingSession) =>
      Boolean(session.isPasskeyProtected) &&
      !unlockedSessionIds.has(session.id),
    [unlockedSessionIds]
  )

  const isActiveLocked = !isRecording && isSessionLocked(activeSession)
  const activeSpeakers = isRecording ? liveSpeakers : activeSession.speakers ?? []
  const activeParticipantSummary = React.useMemo(
    () => summarizeParticipants(activeSpeakers),
    [activeSpeakers]
  )

  const displayedSamples = isRecording ? liveSamples : activeSession.activitySamples
  const displayedDuration = isRecording
    ? Math.max(15, liveElapsed)
    : activeSession.duration
  const displayedTime = isRecording ? liveElapsed : currentTime
  const displayedSegments = isRecording
    ? liveSegments
    : activeSession.transcript

  const activeSpikes = React.useMemo(() => {
    const all = computeActivitySpikes(
      activeSession.id,
      displayedSamples,
      displayedDuration
    )
    if (!selectedSpeakerId) return all
    return all.filter((sp) => sp.speakerId === selectedSpeakerId)
  }, [activeSession.id, displayedSamples, displayedDuration, selectedSpeakerId])

  // Apply theme class
  React.useEffect(() => {
    document.documentElement.classList.toggle("dark", isDarkTheme)
  }, [isDarkTheme])

  // Sync HTMLAudioElement if active session has local recorded audioObjectUrl + real-time Web Audio DSP
  React.useEffect(() => {
    const audio = audioElRef.current
    if (!audio) return
    if (activeSession.audioObjectUrl) {
      audio.src = activeSession.audioObjectUrl
      audio.playbackRate = Number(playbackRate)
      if (!enhancerRef.current) {
        enhancerRef.current = new PlaybackAudioEnhancer()
      }
      enhancerRef.current.attach(audio)
    } else {
      audio.removeAttribute("src")
    }
  }, [activeSession.audioObjectUrl, playbackRate])

  // Apply real-time Voice Focus / Noise Reduction / Spatial 3D HRTF parameters during playback
  React.useEffect(() => {
    if (!enhancerRef.current) return
    const activeSeg = activeSession.transcript.find(
      (seg) => currentTime >= seg.startTime && currentTime <= seg.endTime
    )
    enhancerRef.current.applyMode(
      playbackEnhancement,
      activeSeg?.speakerId ?? null
    )
  }, [activeSession.transcript, currentTime, playbackEnhancement])

  React.useEffect(() => {
    return () => {
      enhancerRef.current?.dispose()
      enhancerRef.current = null
      pipMonitorRef.current?.dispose()
      pipMonitorRef.current = null
    }
  }, [])

  // Keep Browser Floating PiP Mini-Monitor in sync with live capture / playback & CC captions
  React.useEffect(() => {
    if (!isPipActive || !pipMonitorRef.current) return
    const activeSeg = displayedSegments.find(
      (seg) => displayedTime >= seg.startTime && displayedTime <= seg.endTime + 0.35
    )
    const caption = isRecording
      ? livePartialTranscript || displayedSegments[displayedSegments.length - 1]?.text || ""
      : activeSeg?.text || ""
    pipMonitorRef.current.update({
      title: activeSession.title,
      isRecording,
      isPaused,
      isPlaying,
      elapsed: displayedTime,
      caption,
      samples: displayedSamples,
    })
  }, [
    activeSession.title,
    displayedSamples,
    displayedSegments,
    displayedTime,
    isPaused,
    isPipActive,
    isPlaying,
    isRecording,
    livePartialTranscript,
  ])

  const handleToggleWebPiP = React.useCallback(async () => {
    if (!pipMonitorRef.current) {
      pipMonitorRef.current = new WebPiPMonitor()
    }
    if (isPipActive) {
      await pipMonitorRef.current.close()
      setIsPipActive(false)
      return
    }
    const activeSeg = displayedSegments.find(
      (seg) => displayedTime >= seg.startTime && displayedTime <= seg.endTime + 0.35
    )
    const ok = await pipMonitorRef.current.open(
      {
        title: activeSession.title,
        isRecording,
        isPaused,
        isPlaying,
        elapsed: displayedTime,
        caption: isRecording
          ? livePartialTranscript
          : activeSeg?.text || activeSession.title,
        samples: displayedSamples,
      },
      () => setIsPipActive(false)
    )
    setIsPipActive(ok)
  }, [
    activeSession.title,
    displayedSamples,
    displayedSegments,
    displayedTime,
    isPaused,
    isPipActive,
    isPlaying,
    isRecording,
    livePartialTranscript,
  ])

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

  const handleUnlockActiveSession = React.useCallback(async () => {
    setPasskeyBusy(true)
    setPasskeyError(null)
    const res = await verifyPasskeyForSession(activeSession.passkeyCredentialId)
    setPasskeyBusy(false)
    if (!res.ok) {
      setPasskeyError(res.error ?? "Passkey authorization cancelled.")
      return
    }
    if (res.credentialId && !activeSession.passkeyCredentialId) {
      setSessions((prev) =>
        prev.map((s) =>
          s.id === activeSession.id
            ? { ...s, passkeyCredentialId: res.credentialId }
            : s
        )
      )
    }
    setUnlockedSessionIds((prev) => {
      const next = new Set(prev)
      next.add(activeSession.id)
      return next
    })
  }, [activeSession.id, activeSession.passkeyCredentialId])

  const handleTogglePasskeyProtection = React.useCallback(async () => {
    setPasskeyBusy(true)
    setPasskeyError(null)

    if (activeSession.isPasskeyProtected) {
      if (!isActiveLocked) {
        // Re-lock immediately or remove requirement after passkey confirmation
        const res = await verifyPasskeyForSession(
          activeSession.passkeyCredentialId
        )
        setPasskeyBusy(false)
        if (!res.ok) {
          setPasskeyError(res.error ?? "Passkey verification required.")
          return
        }
        setSessions((prev) =>
          prev.map((s) =>
            s.id === activeSession.id
              ? { ...s, isPasskeyProtected: false }
              : s
          )
        )
        if (connectionMode === "lan" && lanClientRef.current) {
          lanClientRef.current
            .sendCommand("/api/passkey", {
              sessionId: activeSession.id,
              enabled: false,
            })
            .catch(() => undefined)
        }
        return
      }
      setPasskeyBusy(false)
      await handleUnlockActiveSession()
      return
    }

    const res = await registerPasskeyForSession(
      activeSession.id,
      activeSession.title
    )
    setPasskeyBusy(false)
    if (!res.ok) {
      setPasskeyError(res.error ?? "Passkey setup was cancelled.")
      return
    }
    setIsPlaying(false)
    setSessions((prev) =>
      prev.map((s) =>
        s.id === activeSession.id
          ? {
              ...s,
              isPasskeyProtected: true,
              passkeyCredentialId: res.credentialId ?? s.passkeyCredentialId,
            }
          : s
      )
    )
    setUnlockedSessionIds((prev) => {
      const next = new Set(prev)
      next.delete(activeSession.id)
      return next
    })
    if (connectionMode === "lan" && lanClientRef.current) {
      lanClientRef.current
        .sendCommand("/api/passkey", {
          sessionId: activeSession.id,
          enabled: true,
        })
        .catch(() => undefined)
    }
  }, [
    activeSession.id,
    activeSession.isPasskeyProtected,
    activeSession.passkeyCredentialId,
    activeSession.title,
    connectionMode,
    handleUnlockActiveSession,
    isActiveLocked,
  ])

  const handleLockActiveSession = React.useCallback(() => {
    setIsPlaying(false)
    setUnlockedSessionIds((prev) => {
      const next = new Set(prev)
      next.delete(activeSession.id)
      return next
    })
  }, [activeSession.id])

  const handleSeek = React.useCallback(
    (seconds: number, targetSessionId?: string) => {
      const session = targetSessionId
        ? sessions.find((s) => s.id === targetSessionId)
        : activeSession
      if (!session) return false
      if (isSessionLocked(session)) return false
      if (targetSessionId && targetSessionId !== activeSessionId) {
        setActiveSessionId(targetSessionId)
        setIsPlaying(false)
      }
      const clamped = Math.min(Math.max(0, seconds), Math.max(0.1, session.duration))
      setCurrentTime(Number(clamped.toFixed(2)))
      if (session.youtubeVideoId) {
        setYtSeekVersion((v) => v + 1)
      }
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

  const handleScanSleepBreathing = React.useCallback(async () => {
    setIsScanningSleep(true)
    try {
      const report = await scanSessionSleepBreathing(activeSession)
      setSessions((prev) =>
        prev.map((s) =>
          s.id === activeSession.id ? { ...s, sleepReport: report } : s
        )
      )
      appendMcpLog(
        "scan_sleep_breathing",
        `${report.snoreEvents.length} snores, ${report.breathingPauses.length} pauses`,
        "remote-ui"
      )
    } finally {
      setIsScanningSleep(false)
    }
  }, [activeSession, appendMcpLog])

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

  const applyReconciledSessions = React.useCallback(
    (nextSessions: RecordingSession[], peopleSeed?: VoicePerson[]) => {
      const reconciled = reconcileVoicePeople(
        nextSessions,
        peopleSeed ?? voicePeople
      )
      setSessions(reconciled.sessions)
      setVoicePeople(reconciled.people)
      return reconciled
    },
    [voicePeople]
  )

  const handleRenamePerson = React.useCallback(
    (personId: string, newName: string) => {
      const trimmed = newName.trim()
      if (!trimmed) return
      const nextPeople = voicePeople.map((p) =>
        p.id === personId ? { ...p, name: trimmed } : p
      )
      applyReconciledSessions(sessions, nextPeople)
      if (connectionMode === "lan" && lanClientRef.current) {
        lanClientRef.current
          .sendCommand("/api/people/rename", { personId, name: trimmed })
          .catch(() => undefined)
      }
    },
    [applyReconciledSessions, connectionMode, sessions, voicePeople]
  )

  const handleOpenPersonRecording = React.useCallback(
    (sessionId: string, firstTimestamp: number) => {
      const target = sessions.find((s) => s.id === sessionId)
      if (!target) return
      setActiveSessionId(sessionId)
      setSelectedSpeakerId(null)
      setPasskeyError(null)
      setIsPlaying(false)
      if (!isSessionLocked(target)) {
        setCurrentTime(firstTimestamp)
      } else {
        setCurrentTime(0)
      }
    },
    [isSessionLocked, sessions]
  )

  const filteredRailSessions = React.useMemo(() => {
    const placeCluster = filterPlaceId
      ? places.find((p) => p.id === filterPlaceId)
      : null
    return sessions.filter((s) => {
      if (
        filterPersonId &&
        !(s.speakers ?? []).some((spk) => spk.personId === filterPersonId)
      ) {
        return false
      }
      if (placeCluster && !placeCluster.sessionIds.includes(s.id)) {
        return false
      }
      return true
    })
  }, [filterPersonId, filterPlaceId, places, sessions])

  const handleImportCallSession = React.useCallback(
    (session: RecordingSession) => {
      const reconciled = applyReconciledSessions([session, ...sessions])
      const imported = reconciled.sessions[0]
      setActiveSessionId(imported.id)
      setSelectedSpeakerId(null)
      setPasskeyError(null)
      setIsPlaying(false)
      setCurrentTime(0)
      appendMcpLog("import_call_audio", `Imported ${imported.title}`, "remote-ui")
    },
    [appendMcpLog, applyReconciledSessions, sessions]
  )

  const handleImportYouTubeSession = React.useCallback(
    (session: RecordingSession, startSeconds: number) => {
      const reconciled = applyReconciledSessions([session, ...sessions])
      const imported = reconciled.sessions[0]
      setActiveSessionId(imported.id)
      setSelectedSpeakerId(null)
      setPasskeyError(null)
      setIsPlaying(false)
      setCurrentTime(startSeconds)
      setYtSeekVersion((v) => v + 1)
      appendMcpLog("import_youtube_url", `Loaded ${imported.title}`, "remote-ui")
    },
    [appendMcpLog, applyReconciledSessions, sessions]
  )

  const handleImportYouTubeFromMcp = React.useCallback(
    async (
      url: string,
      options?: { title?: string; transcriptText?: string }
    ): Promise<Record<string, unknown>> => {
      const parsed = parseYouTubeUrl(url)
      if (!parsed) {
        return { ok: false, error: `Invalid YouTube URL: ${url}` }
      }
      const meta = await fetchYouTubeOEmbed(parsed.canonicalUrl)
      const session = buildYouTubeTestSession({
        parsed,
        title:
          options?.title?.trim() ||
          meta?.title ||
          `YouTube Test (${parsed.videoId})`,
        channelName: meta?.authorName || "YouTube",
        transcriptText: options?.transcriptText,
      })
      const reconciled = applyReconciledSessions([session, ...sessions])
      const imported = reconciled.sessions[0]
      setActiveSessionId(imported.id)
      setCurrentTime(parsed.startSeconds)
      setYtSeekVersion((v) => v + 1)
      return {
        ok: true,
        sessionId: imported.id,
        videoId: parsed.videoId,
        title: imported.title,
        duration: imported.duration,
        speakers: imported.speakers.length,
      }
    },
    [applyReconciledSessions, sessions]
  )

  const handleConnectLan = React.useCallback(
    async (authMode: "passkey" | "pin" = "passkey") => {
      setConnectionMode("connecting")
      setConnectionError(null)
      const client = new ReVoxLanClient({
        baseUrl: lanUrl,
        pin: authMode === "pin" ? lanPin : "",
      })
      try {
        if (authMode === "passkey") {
          const pk = await verifyPasskeyForSession(lanPasskeyCredentialId)
          if (!pk.ok) {
            setConnectionMode("standalone")
            setConnectionError(pk.error ?? "Passkey authorization cancelled.")
            return
          }
          if (pk.credentialId && pk.credentialId !== lanPasskeyCredentialId) {
            setLanPasskeyCredentialId(pk.credentialId)
          }
          await client.pairWithPasskey(
            "ReVox Webapp Remote",
            pk.credentialId
          )
        }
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
          const reconciled = applyReconciledSessions(remoteRecordings)
          setActiveSessionId(reconciled.sessions[0].id)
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
    },
    [applyReconciledSessions, lanPasskeyCredentialId, lanPin, lanUrl]
  )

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
          locale: effectiveSpeechLocale,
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
        setLiveSpeakers([])
        setLiveElapsed(0)
        setLivePartialTranscript("")
        const rec = new BrowserLocalRecorder()
        try {
          await rec.start(
            effectiveSpeechLocale,
            {
              onTick: ({
                elapsed,
                level,
                kind,
                speakers,
                sample,
                livePartial,
              }) => {
                setLiveElapsed(elapsed)
                setLiveLevel(level)
                setLiveActivity(kind)
                setLiveSpeakers(speakers)
                setLivePartialTranscript(livePartial)
                setLiveSamples((prev) => [...prev.slice(-240), sample])
              },
              onSegment: (seg) => {
                setLiveSegments((prev) => [...prev, seg])
              },
            },
            captureMode
          )
          captureBrowserLocation()
            .then((loc) => rec.setLocation(loc))
            .catch(() => undefined)
          browserRecorderRef.current = rec
          setIsRecording(true)
          setIsPaused(false)
          if (options?.stealth) setIsStealthActive(true)
          return {
            ok: true,
            action: "start",
            mode: "browser-mic",
            captureMode,
          }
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
        applyReconciledSessions([saved, ...sessions])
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
    [
      applyReconciledSessions,
      captureMode,
      connectionMode,
      effectiveSpeechLocale,
      handleToggleStealth,
      isRecording,
      isStealthActive,
      sessions,
    ]
  )

  // Wire up BroadcastChannel MCP bridge so mcp.html queries/controls this live studio
  React.useEffect(() => {
    return attachReVoxMcpBridge({
      getSessions: () => sessions,
      getPeople: () => voicePeople,
      getActiveSessionId: () => activeSessionId,
      getPlaybackTime: () => currentTime,
      isSessionLocked,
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
      importYouTubeUrl: handleImportYouTubeFromMcp,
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
    handleImportYouTubeFromMcp,
    handleSeek,
    isPaused,
    isRecording,
    isSessionLocked,
    isStealthActive,
    lanUrl,
    remoteDeviceName,
    sessions,
    voicePeople,
  ])

  const exportMarkdown = React.useMemo(() => {
    const lines = [
      `# ${activeSession.title}`,
      "",
      `- Device: ${activeSession.deviceName}`,
      `- Audio Mode: ${formatCaptureModeLabel(activeSession.audioCaptureMode)} (${activeSession.channelCount ?? 1}ch)`,
      `- Duration: ${formatTimecode(activeSession.duration, true)}`,
      `- Speech activity: ${computeActivityRatio(activeSession.activitySamples, "speech")}%`,
      ...(activeSession.location
        ? [
            `- Location: ${formatLocationLabel(activeSession.location)} (${activeSession.location.latitude.toFixed(4)}, ${activeSession.location.longitude.toFixed(4)})`,
          ]
        : []),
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
            {connectionMode === "lan"
              ? t("rail.start_ios", uiLanguage)
              : t("rail.record_mic", uiLanguage)}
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
            {t("rail.stealth", uiLanguage)}
          </span>
          <span className="tabular-tc text-[11px]">
            {isStealthActive ? "ON" : "OFF"}
          </span>
        </Button>

        <YouTubeImportDialog onImportSession={handleImportYouTubeSession} />
        <CallImportDialog onImportedCall={handleImportCallSession} />

        <div className="flex flex-col gap-1 pt-1">
          <span className="text-[11px] font-medium text-sidebar-foreground/70">
            {t("rail.mic_profile", uiLanguage)}
          </span>
          <ToggleGroup
            value={[captureMode]}
            onValueChange={(vals) => {
              const first = vals[0] as AudioCaptureMode | undefined
              if (first) setCaptureMode(first)
            }}
            size="sm"
            variant="outline"
            className="w-full"
            aria-label="Select microphone capture profile"
          >
            <ToggleGroupItem value="voice_isolation" className="flex-1 text-[11px]">
              Voice
            </ToggleGroupItem>
            <ToggleGroupItem value="standard" className="flex-1 text-[11px]">
              Std
            </ToggleGroupItem>
            <ToggleGroupItem value="spatial_audio" className="flex-1 text-[11px]">
              Spatial
            </ToggleGroupItem>
          </ToggleGroup>
        </div>

        <div className="flex flex-col gap-1 pt-1">
          <div className="flex items-center justify-between text-[11px] text-sidebar-foreground/70">
            <span className="font-medium">
              {t("rail.speech_lang", uiLanguage)}
            </span>
            <span className="tabular-tc text-[10px]">
              {effectiveSpeechLocale}
            </span>
          </div>
          <Select
            value={speechLocaleChoice}
            onValueChange={(val) => {
              if (val) setSpeechLocaleChoice(val as SpeechLocaleChoice)
            }}
          >
            <SelectTrigger
              size="sm"
              className="w-full"
              aria-label="Select speech recognition language"
            >
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectGroup>
                {SPEECH_LOCALE_OPTIONS.map((opt) => (
                  <SelectItem key={opt.value} value={opt.value}>
                    {opt.label}
                  </SelectItem>
                ))}
              </SelectGroup>
            </SelectContent>
          </Select>
        </div>
      </div>

      {places.length > 0 ? (
        <div className="flex flex-col gap-1.5 border-b border-sidebar-border px-3 py-2.5">
          <div className="flex items-center justify-between text-[11px] text-sidebar-foreground/65">
            <span className="flex items-center gap-1.5 font-medium">
              <MapPinIcon className="size-3" />
              {t("rail.filter_places", uiLanguage)}
            </span>
            {filterPlaceId ? (
              <button
                type="button"
                onClick={() => setFilterPlaceId(null)}
                className="underline hover:text-sidebar-foreground"
              >
                {t("rail.clear", uiLanguage)}
              </button>
            ) : null}
          </div>
          <div className="flex flex-wrap gap-1">
            {places.map((place) => {
              const active = filterPlaceId === place.id
              return (
                <button
                  key={place.id}
                  type="button"
                  onClick={() =>
                    setFilterPlaceId(active ? null : place.id)
                  }
                  className={cn(
                    "rounded px-2 py-1 text-[11px] font-medium transition-colors",
                    active
                      ? "bg-primary text-primary-foreground"
                      : "bg-sidebar-accent text-sidebar-foreground/85 hover:text-sidebar-foreground"
                  )}
                >
                  {place.placeName} ({place.sessionIds.length})
                </button>
              )
            })}
          </div>
        </div>
      ) : null}

      {voicePeople.length > 0 ? (
        <div className="flex flex-col gap-1.5 border-b border-sidebar-border px-3 py-2.5">
          <div className="flex items-center justify-between text-[11px] text-sidebar-foreground/65">
            <span className="flex items-center gap-1.5 font-medium">
              <UsersIcon className="size-3" />
              Filter by Person
            </span>
            {filterPersonId ? (
              <button
                type="button"
                onClick={() => setFilterPersonId(null)}
                className="underline hover:text-sidebar-foreground"
              >
                Clear
              </button>
            ) : null}
          </div>
          <div className="flex flex-wrap gap-1">
            {voicePeople.map((person) => {
              const active = filterPersonId === person.id
              return (
                <button
                  key={person.id}
                  type="button"
                  onClick={() =>
                    setFilterPersonId(active ? null : person.id)
                  }
                  className={cn(
                    "rounded px-2 py-1 text-[11px] font-medium transition-colors",
                    active
                      ? "bg-primary text-primary-foreground"
                      : "bg-sidebar-accent text-sidebar-foreground/85 hover:text-sidebar-foreground"
                  )}
                >
                  {person.name} · {formatVoiceGenderLabel(person.voiceEstimate)}{" "}
                  ({person.sessionIds.length})
                </button>
              )
            })}
          </div>
        </div>
      ) : null}

      <ScrollArea className="min-h-0 flex-1">
        <div className="flex flex-col gap-1 p-2.5">
          {filteredRailSessions.map((session) => {
            const isSelected = session.id === activeSession.id
            const locked = isSessionLocked(session)
            const speechPct = computeActivityRatio(
              session.activitySamples,
              "speech"
            )
            const participantCount = (session.speakers ?? []).length
            return (
              <button
                key={session.id}
                type="button"
                onClick={() => {
                  setActiveSessionId(session.id)
                  setSelectedSpeakerId(null)
                  setPasskeyError(null)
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
                  <span className="flex min-w-0 items-center gap-1.5 text-xs font-semibold">
                    {session.isPasskeyProtected ? (
                      locked ? (
                        <LockIcon className="size-3 shrink-0 text-primary" />
                      ) : (
                        <LockOpenIcon className="size-3 shrink-0 text-live" />
                      )
                    ) : null}
                    <span className="truncate">{session.title}</span>
                  </span>
                </div>
                <div className="flex items-center justify-between gap-2 text-[11px] text-sidebar-foreground/65 tabular-tc">
                  <span>{formatTimecode(session.duration)}</span>
                  <span>
                    {speechPct}% speech · {participantCount}人
                  </span>
                </div>
                {session.location ? (
                  <div className="flex items-center gap-1 truncate text-[10px] text-sidebar-foreground/55">
                    <MapPinIcon className="size-2.5 shrink-0" />
                    <span className="truncate">
                      {session.location.placeName}
                    </span>
                  </div>
                ) : null}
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
          {t("rail.mcp_page", uiLanguage)}
        </a>
        <span className="tabular-tc text-[11px]">14 WebMCP tools</span>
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
                {isRecording
                  ? t("header.live_recording", uiLanguage)
                  : activeSession.title}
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

              {!isRecording ? (
                <div className="flex items-center gap-1">
                  <Button
                    size="sm"
                    variant={
                      activeSession.isPasskeyProtected ? "secondary" : "outline"
                    }
                    onClick={handleTogglePasskeyProtection}
                    disabled={passkeyBusy}
                  >
                    {activeSession.isPasskeyProtected ? (
                      isActiveLocked ? (
                        <LockIcon data-icon="inline-start" />
                      ) : (
                        <LockOpenIcon data-icon="inline-start" />
                      )
                    ) : (
                      <KeyRoundIcon data-icon="inline-start" />
                    )}
                    <span className="hidden sm:inline">
                      {activeSession.isPasskeyProtected
                        ? isActiveLocked
                          ? "Unlock Passkey"
                          : "Remove Passkey"
                        : "Passkey Lock"}
                    </span>
                  </Button>
                  {activeSession.isPasskeyProtected && !isActiveLocked ? (
                    <Button
                      size="icon-sm"
                      variant="ghost"
                      onClick={handleLockActiveSession}
                      aria-label="Lock recording now"
                      title="Lock recording now"
                    >
                      <LockIcon />
                    </Button>
                  ) : null}
                </div>
              ) : null}

              {isBrowserPiPSupported() ? (
                <Button
                  size="sm"
                  variant={isPipActive ? "secondary" : "outline"}
                  onClick={handleToggleWebPiP}
                  aria-label="Toggle floating Picture-in-Picture monitor"
                >
                  <PictureInPicture2Icon data-icon="inline-start" />
                  <span className="hidden md:inline">
                    {isPipActive ? "Exit PiP" : "PiP"}
                  </span>
                </Button>
              ) : null}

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

              {!isActiveLocked ? (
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
              ) : null}

              <Select
                value={uiLanguage}
                onValueChange={(val) => {
                  if (val) setUiLanguage(val as AppUILanguage)
                }}
              >
                <SelectTrigger
                  size="sm"
                  className="hidden w-28 sm:flex"
                  aria-label="Select App UI language"
                >
                  <GlobeIcon className="size-3.5 text-muted-foreground" />
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectGroup>
                    {UI_LANGUAGE_OPTIONS.map((opt) => (
                      <SelectItem key={opt.value} value={opt.value}>
                        {opt.label}
                      </SelectItem>
                    ))}
                  </SelectGroup>
                </SelectContent>
              </Select>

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
                    uiLanguage={uiLanguage}
                    spikes={activeSpikes}
                    bookmarks={activeSession.bookmarks}
                    sleepReport={activeSession.sleepReport}
                    isScanningSleep={isScanningSleep}
                    onScanSleep={handleScanSleepBreathing}
                    people={voicePeople}
                    places={places}
                    sessions={sessions}
                    filterPersonId={filterPersonId}
                    filterPlaceId={filterPlaceId}
                    connectionMode={connectionMode}
                    connectionError={connectionError}
                    deviceName={remoteDeviceName}
                    lanUrl={lanUrl}
                    lanPin={lanPin}
                    isStealthActive={isStealthActive}
                    liveLevel={liveLevel}
                    mcpLogs={mcpLogs}
                    onSelectFilterPerson={setFilterPersonId}
                    onSelectFilterPlace={setFilterPlaceId}
                    onRenamePerson={handleRenamePerson}
                    onOpenRecording={handleOpenPersonRecording}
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

          {isActiveLocked ? (
            <section
              aria-label="Passkey authorization gate"
              className="flex flex-1 flex-col items-center justify-center gap-5 px-6 py-12 text-center"
            >
              <div className="flex size-14 items-center justify-center rounded-xl border bg-secondary text-primary">
                <KeyRoundIcon className="size-7" />
              </div>

              <div className="flex max-w-md flex-col gap-2">
                <h3 className="text-lg font-semibold text-foreground">
                  Passkey Authorization Required to Listen
                </h3>
                <p className="text-sm leading-relaxed text-muted-foreground">
                  This recording is individually protected. Authenticate with
                  your{" "}
                  {isWebAuthnPasskeySupported()
                    ? "WebAuthn Passkey (Touch ID, Face ID, or Security Key)"
                    : "local authorization"}{" "}
                  before playing audio, scrubbing the timeline, or reading its
                  transcript.
                </p>
              </div>

              <div className="flex flex-wrap items-center justify-center gap-2 text-xs text-muted-foreground">
                <Badge variant="outline">
                  Duration {formatTimecode(activeSession.duration)}
                </Badge>
                <Badge variant="secondary">
                  <UsersIcon className="size-3" />
                  {activeParticipantSummary.conciseLabel}
                </Badge>
              </div>

              {passkeyError ? (
                <Alert variant="destructive" className="max-w-md text-left">
                  <AlertTitle>Passkey Verification Failed</AlertTitle>
                  <AlertDescription>{passkeyError}</AlertDescription>
                </Alert>
              ) : null}

              <Button
                size="lg"
                onClick={handleUnlockActiveSession}
                disabled={passkeyBusy}
              >
                <KeyRoundIcon data-icon="inline-start" />
                {passkeyBusy
                  ? "Waiting for Passkey..."
                  : "Authorize with Passkey to Listen"}
              </Button>
            </section>
          ) : (
            <>
              {!isRecording && activeSession.youtubeVideoId ? (
                <YouTubePlayerStrip
                  videoId={activeSession.youtubeVideoId}
                  canonicalUrl={
                    activeSession.youtubeUrl ||
                    `https://www.youtube.com/watch?v=${activeSession.youtubeVideoId}`
                  }
                  seekVersion={ytSeekVersion}
                  targetSeekSeconds={currentTime}
                  isPlaying={isPlaying}
                  playbackRate={Number(playbackRate) || 1}
                />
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

              {!isRecording ? (
                <div className="flex flex-wrap items-center justify-between gap-2 border-b bg-secondary/25 px-4 py-2 text-xs md:px-6">
                  <div className="flex flex-wrap items-center gap-2">
                    {activeSession.location ? (
                      <Badge variant="outline">
                        <MapPinIcon className="size-3 text-primary" />
                        {formatLocationLabel(activeSession.location)}
                      </Badge>
                    ) : null}
                    <Badge variant="secondary">
                      <AudioLinesIcon className="size-3" />
                      {formatCaptureModeLabel(activeSession.audioCaptureMode)}
                      {(activeSession.channelCount ?? 1) >= 2
                        ? ` · ${activeSession.channelCount}ch`
                        : ""}
                    </Badge>
                  </div>

                  <div className="flex items-center gap-2">
                    <span className="hidden text-[11px] font-medium text-muted-foreground sm:inline">
                      {t("header.dsp_spatial", uiLanguage)}
                    </span>
                    <ToggleGroup
                      value={[playbackEnhancement]}
                      onValueChange={(vals) => {
                        const first = vals[0] as
                          | PlaybackEnhancementMode
                          | undefined
                        if (first) setPlaybackEnhancement(first)
                      }}
                      size="sm"
                      variant="outline"
                      aria-label="Playback voice focus, denoise, and spatial audio mode"
                    >
                      <ToggleGroupItem value="original">Original</ToggleGroupItem>
                      <ToggleGroupItem value="voice_focus">
                        Voice Focus
                      </ToggleGroupItem>
                      <ToggleGroupItem value="noise_reduction">
                        Denoise
                      </ToggleGroupItem>
                      <ToggleGroupItem value="spatial_stage">
                        Spatial 3D
                      </ToggleGroupItem>
                    </ToggleGroup>
                  </div>
                </div>
              ) : null}

              {!isRecording ? (
                <LiveCaptionStage
                  uiLanguage={uiLanguage}
                  segments={displayedSegments}
                  currentTime={displayedTime}
                  isEnabled={showCCSubtitles}
                  onToggleEnabled={() => setShowCCSubtitles((v) => !v)}
                  onSeek={(t) => handleSeek(t)}
                />
              ) : null}

              <div className="grid min-h-0 flex-1 grid-cols-1 xl:grid-cols-[1fr_320px]">
                <TranscriptLedger
                  segments={displayedSegments}
                  speakers={activeSpeakers}
                  selectedSpeakerId={selectedSpeakerId}
                  onSelectSpeaker={setSelectedSpeakerId}
                  livePartialTranscript={livePartialTranscript}
                  currentTime={displayedTime}
                  searchQuery={searchQuery}
                  onSearchChange={setSearchQuery}
                  onSeek={(t) => handleSeek(t)}
                  onToggleSegmentBookmark={handleToggleSegmentBookmark}
                />

                <div className="hidden min-h-0 xl:block">
                  <RemoteInspector
                    uiLanguage={uiLanguage}
                    spikes={activeSpikes}
                    bookmarks={activeSession.bookmarks}
                    sleepReport={activeSession.sleepReport}
                    isScanningSleep={isScanningSleep}
                    onScanSleep={handleScanSleepBreathing}
                    people={voicePeople}
                    places={places}
                    sessions={sessions}
                    filterPersonId={filterPersonId}
                    filterPlaceId={filterPlaceId}
                    connectionMode={connectionMode}
                    connectionError={connectionError}
                    deviceName={remoteDeviceName}
                    lanUrl={lanUrl}
                    lanPin={lanPin}
                    isStealthActive={isStealthActive}
                    liveLevel={liveLevel}
                    mcpLogs={mcpLogs}
                    onSelectFilterPerson={setFilterPersonId}
                    onSelectFilterPlace={setFilterPlaceId}
                    onRenamePerson={handleRenamePerson}
                    onOpenRecording={handleOpenPersonRecording}
                    onLanUrlChange={setLanUrl}
                    onLanPinChange={setLanPin}
                    onConnectLan={handleConnectLan}
                    onDisconnectLan={handleDisconnectLan}
                    onToggleStealth={handleToggleStealth}
                    onSeek={(t) => handleSeek(t)}
                  />
                </div>
              </div>
            </>
          )}

          <Separator className="sr-only" />
        </main>
      </div>
    </TooltipProvider>
  )
}

export default App
