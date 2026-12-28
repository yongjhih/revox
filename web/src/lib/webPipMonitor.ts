import { formatTimecode } from "@/lib/sampleSessions"
import type { ActivitySample } from "@/types/revox"

export interface PiPMonitorState {
  title: string
  isRecording: boolean
  isPaused: boolean
  isPlaying: boolean
  elapsed: number
  caption: string
  samples: ActivitySample[]
}

export function isBrowserPiPSupported(): boolean {
  if (typeof document === "undefined") return false
  return Boolean(
    "pictureInPictureEnabled" in document &&
      document.pictureInPictureEnabled &&
      typeof HTMLCanvasElement !== "undefined" &&
      typeof HTMLCanvasElement.prototype.captureStream === "function"
  )
}

/**
 * Floating Picture-in-Picture mini-monitor for desktop/tablet browsers
 * using an offscreen Canvas -> MediaStream -> HTMLVideoElement -> requestPictureInPicture().
 * Lets users browse tabs or reply to messages while keeping live ReVox waveform + CC captions visible.
 */
export class WebPiPMonitor {
  private canvas: HTMLCanvasElement | null = null
  private video: HTMLVideoElement | null = null
  private active = false
  private onCloseCb: (() => void) | null = null

  isActive(): boolean {
    return this.active
  }

  async open(
    initialState: PiPMonitorState,
    onClose?: () => void
  ): Promise<boolean> {
    if (!isBrowserPiPSupported()) return false
    this.onCloseCb = onClose ?? null

    if (!this.canvas) {
      const canvas = document.createElement("canvas")
      canvas.width = 420
      canvas.height = 140
      this.canvas = canvas
    }

    this.draw(initialState)

    if (!this.video) {
      const video = document.createElement("video")
      video.muted = true
      video.playsInline = true
      video.srcObject = this.canvas.captureStream(2)
      video.addEventListener("leavepictureinpicture", () => {
        this.active = false
        this.onCloseCb?.()
      })
      this.video = video
    }

    try {
      await this.video.play()
      await this.video.requestPictureInPicture()
      this.active = true
      return true
    } catch {
      this.active = false
      return false
    }
  }

  update(state: PiPMonitorState): void {
    if (!this.canvas) return
    this.draw(state)
  }

  async close(): Promise<void> {
    this.active = false
    if (
      typeof document !== "undefined" &&
      document.pictureInPictureElement
    ) {
      await document.exitPictureInPicture().catch(() => undefined)
    }
  }

  dispose(): void {
    void this.close()
    if (this.video?.srcObject) {
      const stream = this.video.srcObject as MediaStream
      stream.getTracks().forEach((tr) => tr.stop())
      this.video.srcObject = null
    }
    this.video = null
    this.canvas = null
  }

  private draw(state: PiPMonitorState): void {
    const canvas = this.canvas
    if (!canvas) return
    const ctx = canvas.getContext("2d")
    if (!ctx) return

    const w = canvas.width
    const h = canvas.height

    ctx.fillStyle = "#0d1016"
    ctx.fillRect(0, 0, w, h)

    // Status dot
    ctx.fillStyle = state.isRecording
      ? state.isPaused
        ? "#c87a19"
        : "#d63a2f"
      : state.isPlaying
        ? "#2c5e8a"
        : "#6b7280"
    ctx.beginPath()
    ctx.arc(20, 22, 5, 0, Math.PI * 2)
    ctx.fill()

    // Header title + elapsed time
    ctx.fillStyle = "#eceae3"
    ctx.font = "600 13px -apple-system, BlinkMacSystemFont, sans-serif"
    const header = state.isRecording
      ? state.isPaused
        ? "ReVox · PAUSED"
        : "ReVox · REC"
      : state.title.slice(0, 26)
    ctx.fillText(header, 32, 26)

    const tc = formatTimecode(state.elapsed)
    ctx.font = "700 15px ui-monospace, SFMono-Regular, monospace"
    ctx.fillStyle = "#ffffff"
    const tcWidth = ctx.measureText(tc).width
    ctx.fillText(tc, w - tcWidth - 16, 26)

    // Mini waveform strip
    const recent = state.samples.slice(-28)
    const barCount = 28
    const gap = 4
    const barW = (w - 32 - gap * (barCount - 1)) / barCount
    for (let i = 0; i < barCount; i += 1) {
      const sample = recent[i]
      const lvl = sample ? Math.min(1, Math.max(0.08, sample.level)) : 0.08
      const bh = Math.max(4, 34 * lvl)
      const x = 16 + i * (barW + gap)
      const y = 60 - bh / 2
      ctx.fillStyle =
        sample?.kind === "speech"
          ? "#d63a2f"
          : sample?.kind === "motion"
            ? "#c87a19"
            : "#3a4252"
      ctx.fillRect(x, y, barW, bh)
    }

    // Live CC caption
    ctx.fillStyle = "#d1d5db"
    ctx.font = "500 13px -apple-system, BlinkMacSystemFont, sans-serif"
    const caption = (state.caption || "ReVox Floating PiP Monitor").slice(-58)
    ctx.fillText(caption, 16, 114, w - 32)
  }
}
