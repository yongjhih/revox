import { buildCaptureAudioConstraints } from "@/lib/audioEnhancer"
import { VoiceDiarizer, estimatePitchHz } from "@/lib/voiceDiarizer"
import type {
  ActivityKind,
  ActivitySample,
  AudioCaptureMode,
  BookmarkMarker,
  RecorderStateSnapshot,
  RecordingLocation,
  RecordingSession,
  SpeakerProfile,
  TranscriptSegment,
} from "@/types/revox"

export interface LanConnectionConfig {
  baseUrl: string
  pin: string
}

export class ReVoxLanClient {
  private config: LanConnectionConfig
  private socket: WebSocket | null = null

  constructor(config: LanConnectionConfig) {
    this.config = {
      baseUrl: config.baseUrl.replace(/\/+$/, ""),
      pin: config.pin.trim(),
    }
  }

  private headers(): HeadersInit {
    const h: Record<string, string> = { "Content-Type": "application/json" }
    if (this.config.pin) {
      h["X-ReVox-Token"] = this.config.pin
    }
    return h
  }

  async fetchStatus(signal?: AbortSignal): Promise<RecorderStateSnapshot> {
    const res = await fetch(`${this.config.baseUrl}/api/status`, {
      headers: this.headers(),
      signal,
    })
    if (!res.ok) {
      throw new Error(`Device returned HTTP ${res.status}`)
    }
    return (await res.json()) as RecorderStateSnapshot
  }

  async fetchRecordings(signal?: AbortSignal): Promise<RecordingSession[]> {
    const res = await fetch(`${this.config.baseUrl}/api/recordings`, {
      headers: this.headers(),
      signal,
    })
    if (!res.ok) {
      throw new Error(`Failed to fetch recordings (HTTP ${res.status})`)
    }
    return (await res.json()) as RecordingSession[]
  }

  async sendCommand(
    path: string,
    body?: Record<string, unknown>,
    signal?: AbortSignal
  ): Promise<unknown> {
    const res = await fetch(`${this.config.baseUrl}${path}`, {
      method: "POST",
      headers: this.headers(),
      body: body ? JSON.stringify(body) : "{}",
      signal,
    })
    if (!res.ok) {
      throw new Error(`Command ${path} failed (HTTP ${res.status})`)
    }
    const text = await res.text()
    try {
      return text ? JSON.parse(text) : { ok: true }
    } catch {
      return { ok: true, raw: text }
    }
  }

  connectWebSocket(
    onSnapshot: (snapshot: RecorderStateSnapshot) => void,
    onClose?: () => void
  ): void {
    this.disconnect()
    const wsUrl = this.config.baseUrl.replace(/^http/i, "ws") + "/ws"
    const ws = new WebSocket(wsUrl)
    ws.onmessage = (event) => {
      try {
        const data = JSON.parse(String(event.data)) as RecorderStateSnapshot
        if (typeof data.isRecording === "boolean") {
          onSnapshot(data)
        }
      } catch {
        // Ignore malformed telemetry frame
      }
    }
    ws.onclose = () => {
      onClose?.()
    }
    this.socket = ws
  }

  disconnect(): void {
    if (this.socket) {
      this.socket.close()
      this.socket = null
    }
  }
}

interface BrowserSpeechRecognition {
  continuous: boolean
  interimResults: boolean
  lang: string
  onresult: ((event: SpeechRecognitionEventLike) => void) | null
  onerror: (() => void) | null
  start: () => void
  stop: () => void
}

interface SpeechRecognitionEventLike {
  resultIndex: number
  results: ArrayLike<{
    isFinal: boolean
    0: { transcript: string; confidence?: number }
  }>
}

export interface BrowserCaptureCallbacks {
  onTick: (data: {
    elapsed: number
    level: number
    rmsDb: number
    kind: ActivityKind
    speakerId: string | null
    speakers: SpeakerProfile[]
    sample: ActivitySample
    livePartial: string
  }) => void
  onSegment: (segment: TranscriptSegment) => void
}

export class BrowserLocalRecorder {
  private stream: MediaStream | null = null
  private mediaRecorder: MediaRecorder | null = null
  private audioContext: AudioContext | null = null
  private analyser: AnalyserNode | null = null
  private chunks: Blob[] = []
  private samples: ActivitySample[] = []
  private segments: TranscriptSegment[] = []
  private bookmarks: BookmarkMarker[] = []
  private timerId: number | null = null
  private startPerf = 0
  private pausedAccumMs = 0
  private pauseStartedPerf = 0
  private isPausedState = false
  private noiseFloorDb = -52
  private recognition: BrowserSpeechRecognition | null = null
  private livePartial = ""
  private locale = "zh-TW"
  private captureMode: AudioCaptureMode = "voice_isolation"
  private channelCount = 1
  private location: RecordingLocation | null = null
  private diarizer = new VoiceDiarizer()
  private latestSpeaker: SpeakerProfile | null = null

  setLocation(location: RecordingLocation | null): void {
    this.location = location
  }

  async start(
    locale: string,
    callbacks: BrowserCaptureCallbacks,
    captureMode: AudioCaptureMode = "voice_isolation"
  ): Promise<void> {
    this.locale = locale
    this.captureMode = captureMode
    this.channelCount = captureMode === "spatial_audio" ? 2 : 1
    this.location = null
    this.chunks = []
    this.samples = []
    this.segments = []
    this.bookmarks = []
    this.livePartial = ""
    this.noiseFloorDb = -52
    this.pausedAccumMs = 0
    this.isPausedState = false
    this.diarizer.reset()
    this.latestSpeaker = null

    const stream = await navigator.mediaDevices.getUserMedia({
      audio: buildCaptureAudioConstraints(captureMode),
    })
    this.stream = stream
    const settings = stream.getAudioTracks()[0]?.getSettings()
    if (typeof settings?.channelCount === "number" && settings.channelCount > 0) {
      this.channelCount = settings.channelCount
    }

    const AudioCtx =
      window.AudioContext ||
      (window as unknown as { webkitAudioContext: typeof AudioContext })
        .webkitAudioContext
    const ctx = new AudioCtx()
    this.audioContext = ctx
    const source = ctx.createMediaStreamSource(stream)
    const analyser = ctx.createAnalyser()
    analyser.fftSize = 1024
    source.connect(analyser)
    this.analyser = analyser

    const recorder = new MediaRecorder(stream)
    recorder.ondataavailable = (ev) => {
      if (ev.data.size > 0) this.chunks.push(ev.data)
    }
    recorder.start(250)
    this.mediaRecorder = recorder
    this.startPerf = performance.now()

    this.startSpeechRecognition(locale, callbacks)

    const buf = new Float32Array(analyser.fftSize)
    this.timerId = window.setInterval(() => {
      if (this.isPausedState || !this.analyser) return
      this.analyser.getFloatTimeDomainData(buf)

      let sumSq = 0
      let peak = 0
      let zcr = 0
      let prev = buf[0] ?? 0
      for (let i = 0; i < buf.length; i += 1) {
        const s = buf[i]
        const abs = Math.abs(s)
        if (abs > peak) peak = abs
        sumSq += s * s
        if ((s >= 0 && prev < 0) || (s < 0 && prev >= 0)) zcr += 1
        prev = s
      }

      const rms = Math.sqrt(sumSq / buf.length)
      const rmsDb = Math.max(-60, 20 * Math.log10(Math.max(rms, 1e-6)))
      const peakDb = Math.max(-60, 20 * Math.log10(Math.max(peak, 1e-6)))
      const zcrRatio = zcr / buf.length

      if (rmsDb < this.noiseFloorDb + 4) {
        this.noiseFloorDb = this.noiseFloorDb * 0.94 + rmsDb * 0.06
      }
      const snr = rmsDb - this.noiseFloorDb
      const level = Math.min(1, Math.max(0.05, (rmsDb + 60) / 54))

      let kind: ActivityKind = "quiet"
      if (snr > 13 && zcrRatio >= 0.03 && zcrRatio <= 0.35) {
        kind = "speech"
      } else if (snr > 7.5 || (peakDb - rmsDb > 11 && snr > 5)) {
        kind = "motion"
      }

      let speakerId: string | null = null
      if (kind === "speech" && this.audioContext) {
        const pitchHz = estimatePitchHz(buf, this.audioContext.sampleRate)
        if (pitchHz !== null) {
          const spk = this.diarizer.observe({
            pitchHz,
            brightness: zcrRatio,
            duration: 0.2,
          })
          speakerId = spk.id
          this.latestSpeaker = spk
        }
      }

      const elapsed =
        (performance.now() - this.startPerf - this.pausedAccumMs) / 1000
      const sample: ActivitySample = {
        id: this.samples.length,
        time: Number(elapsed.toFixed(2)),
        rmsDb: Number(rmsDb.toFixed(1)),
        peakDb: Number(peakDb.toFixed(1)),
        level: Number(level.toFixed(3)),
        kind,
        speakerId,
      }
      this.samples.push(sample)
      callbacks.onTick({
        elapsed,
        level,
        rmsDb,
        kind,
        speakerId,
        speakers: this.diarizer.currentSpeakers(),
        sample,
        livePartial: this.livePartial,
      })
    }, 200)
  }

  private startSpeechRecognition(
    locale: string,
    callbacks: BrowserCaptureCallbacks
  ): void {
    const win = window as unknown as {
      SpeechRecognition?: new () => BrowserSpeechRecognition
      webkitSpeechRecognition?: new () => BrowserSpeechRecognition
    }
    const RecCtor = win.SpeechRecognition || win.webkitSpeechRecognition
    if (!RecCtor) return

    try {
      const rec = new RecCtor()
      rec.continuous = true
      rec.interimResults = true
      rec.lang = locale
      rec.onresult = (event) => {
        let interim = ""
        for (let i = event.resultIndex; i < event.results.length; i += 1) {
          const item = event.results[i]
          const text = item[0]?.transcript?.trim() ?? ""
          if (!text) continue
          if (item.isFinal) {
            const nowSec =
              (performance.now() - this.startPerf - this.pausedAccumMs) / 1000
            const spk = this.latestSpeaker
            const seg: TranscriptSegment = {
              id: `local-seg-${Date.now()}-${i}`,
              startTime: Math.max(0, Number((nowSec - 3.2).toFixed(1))),
              endTime: Number(nowSec.toFixed(1)),
              text,
              confidence: Number((item[0]?.confidence ?? 0.92).toFixed(2)),
              speakerId: spk?.id ?? "A",
              speakerLabel: spk?.displayName ?? "Speaker A",
              voiceEstimate: spk?.voiceEstimate ?? "neutral",
              pitchHz: spk?.averagePitchHz ?? null,
              kind: "speech",
              isBookmarked: false,
            }
            this.segments.push(seg)
            callbacks.onSegment(seg)
          } else {
            interim += `${text} `
          }
        }
        this.livePartial = interim.trim()
      }
      rec.onerror = () => {
        // Non-fatal: audio recording and activity timeline continue uninterrupted
      }
      rec.start()
      this.recognition = rec
    } catch {
      this.recognition = null
    }
  }

  pause(): void {
    if (this.isPausedState) return
    this.isPausedState = true
    this.pauseStartedPerf = performance.now()
    if (this.mediaRecorder?.state === "recording") {
      this.mediaRecorder.pause()
    }
  }

  resume(): void {
    if (!this.isPausedState) return
    this.isPausedState = false
    this.pausedAccumMs += performance.now() - this.pauseStartedPerf
    if (this.mediaRecorder?.state === "paused") {
      this.mediaRecorder.resume()
    }
  }

  addBookmark(note: string): BookmarkMarker {
    const elapsed =
      (performance.now() - this.startPerf - this.pausedAccumMs) / 1000
    const marker: BookmarkMarker = {
      id: `bm-${Date.now()}`,
      time: Number(Math.max(0, elapsed).toFixed(1)),
      note,
    }
    this.bookmarks.push(marker)
    return marker
  }

  async stop(title: string): Promise<RecordingSession> {
    if (this.timerId !== null) {
      window.clearInterval(this.timerId)
      this.timerId = null
    }
    this.recognition?.stop()
    this.recognition = null

    const elapsed = Math.max(
      1,
      (performance.now() - this.startPerf - this.pausedAccumMs) / 1000
    )

    let audioObjectUrl: string | null = null
    if (this.mediaRecorder && this.mediaRecorder.state !== "inactive") {
      await new Promise<void>((resolve) => {
        if (!this.mediaRecorder) return resolve()
        this.mediaRecorder.onstop = () => resolve()
        this.mediaRecorder.stop()
      })
      if (this.chunks.length > 0) {
        const blob = new Blob(this.chunks, {
          type: this.mediaRecorder.mimeType || "audio/webm",
        })
        audioObjectUrl = URL.createObjectURL(blob)
      }
    }

    this.stream?.getTracks().forEach((track) => track.stop())
    this.stream = null
    await this.audioContext?.close().catch(() => undefined)
    this.audioContext = null
    this.analyser = null

    if (this.livePartial && this.segments.length === 0) {
      this.segments.push({
        id: `local-seg-final-${Date.now()}`,
        startTime: 0,
        endTime: Number(elapsed.toFixed(1)),
        text: this.livePartial,
        confidence: 0.9,
        speakerLabel: "Browser Mic",
        kind: "speech",
        isBookmarked: false,
      })
    }

    return {
      id: `browser-${Date.now()}`,
      title: title.trim() || `Browser Capture ${new Date().toLocaleTimeString()}`,
      createdAt: new Date().toISOString(),
      duration: Number(elapsed.toFixed(1)),
      audioObjectUrl,
      localeIdentifier: this.locale,
      isSample: false,
      deviceName: "Browser Local Mic",
      audioCaptureMode: this.captureMode,
      channelCount: this.channelCount,
      location: this.location,
      isPasskeyProtected: false,
      passkeyCredentialId: null,
      speakers: this.diarizer.currentSpeakers(),
      activitySamples:
        this.samples.length > 0
          ? this.samples
          : [
              {
                id: 0,
                time: 0,
                rmsDb: -52,
                peakDb: -48,
                level: 0.1,
                kind: "quiet",
              },
            ],
      transcript: this.segments,
      bookmarks: this.bookmarks,
    }
  }
}
