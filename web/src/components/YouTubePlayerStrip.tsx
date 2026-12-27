import * as React from "react"
import { ExternalLinkIcon, EyeIcon, EyeOffIcon, TvIcon } from "lucide-react"

import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"

interface YouTubePlayerStripProps {
  videoId: string
  canonicalUrl: string
  seekVersion: number
  targetSeekSeconds: number
  isPlaying: boolean
  playbackRate: number
}

export function YouTubePlayerStrip({
  videoId,
  canonicalUrl,
  seekVersion,
  targetSeekSeconds,
  isPlaying,
  playbackRate,
}: YouTubePlayerStripProps) {
  const iframeRef = React.useRef<HTMLIFrameElement | null>(null)
  const [expanded, setExpanded] = React.useState(true)

  const sendPlayerCommand = React.useCallback(
    (func: string, args: unknown[] = []) => {
      const win = iframeRef.current?.contentWindow
      if (!win) return
      win.postMessage(
        JSON.stringify({ event: "command", func, args }),
        "https://www.youtube-nocookie.com"
      )
    },
    []
  )

  React.useEffect(() => {
    if (seekVersion === 0) return
    sendPlayerCommand("seekTo", [Math.max(0, targetSeekSeconds), true])
  }, [seekVersion, sendPlayerCommand, targetSeekSeconds])

  React.useEffect(() => {
    sendPlayerCommand(isPlaying ? "playVideo" : "pauseVideo")
  }, [isPlaying, sendPlayerCommand])

  React.useEffect(() => {
    sendPlayerCommand("setPlaybackRate", [playbackRate])
  }, [playbackRate, sendPlayerCommand])

  const embedSrc = `https://www.youtube-nocookie.com/embed/${encodeURIComponent(videoId)}?enablejsapi=1&rel=0&playsinline=1`

  return (
    <section
      aria-label="Synchronized YouTube test input player"
      className="flex flex-col gap-2 border-b bg-card px-4 py-2.5 md:px-6"
    >
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex items-center gap-2 text-xs font-medium text-foreground">
          <TvIcon className="size-3.5 text-destructive" />
          <span>YouTube Test Input</span>
          <Badge variant="outline" className="tabular-tc">
            {videoId}
          </Badge>
        </div>

        <div className="flex items-center gap-1.5">
          <Button
            size="xs"
            variant="ghost"
            onClick={() => setExpanded((v) => !v)}
          >
            {expanded ? (
              <>
                <EyeOffIcon data-icon="inline-start" />
                Hide Video
              </>
            ) : (
              <>
                <EyeIcon data-icon="inline-start" />
                Show Video
              </>
            )}
          </Button>
          <Button
            size="xs"
            variant="outline"
            render={
              <a href={canonicalUrl} target="_blank" rel="noreferrer" />
            }
            nativeButton={false}
          >
            <ExternalLinkIcon data-icon="inline-start" />
            YouTube
          </Button>
        </div>
      </div>

      {expanded ? (
        <div className="overflow-hidden rounded-md border bg-track">
          <iframe
            ref={iframeRef}
            src={embedSrc}
            title={`YouTube player ${videoId}`}
            className="h-44 w-full md:h-52"
            allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture"
            allowFullScreen
          />
        </div>
      ) : null}
    </section>
  )
}
