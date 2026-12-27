import * as React from "react"
import {
  CaptionsIcon,
  ChevronLeftIcon,
  ChevronRightIcon,
} from "lucide-react"

import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { type AppUILanguage, t } from "@/lib/i18n"
import { formatTimecode } from "@/lib/sampleSessions"
import { formatVoiceGenderLabel } from "@/lib/voiceDiarizer"
import type { TranscriptSegment } from "@/types/revox"

interface LiveCaptionStageProps {
  uiLanguage: AppUILanguage
  segments: TranscriptSegment[]
  currentTime: number
  isEnabled: boolean
  onToggleEnabled: () => void
  onSeek: (seconds: number) => void
}

export function LiveCaptionStage({
  uiLanguage,
  segments,
  currentTime,
  isEnabled,
  onToggleEnabled,
  onSeek,
}: LiveCaptionStageProps) {
  const activeIdx = React.useMemo(() => {
    const exact = segments.findIndex(
      (seg) => currentTime >= seg.startTime && currentTime <= seg.endTime + 0.35
    )
    if (exact >= 0) return exact
    let latest = -1
    for (let i = 0; i < segments.length; i += 1) {
      if (segments[i].startTime <= currentTime) latest = i
    }
    return latest
  }, [currentTime, segments])

  if (segments.length === 0) return null

  const activeSeg = activeIdx >= 0 ? segments[activeIdx] : null
  const nextSeg =
    activeIdx >= 0 && activeIdx + 1 < segments.length
      ? segments[activeIdx + 1]
      : null

  return (
    <section
      aria-label="Synchronized closed captions"
      className="border-b bg-background px-4 py-2.5 md:px-6"
    >
      <div className="flex items-center justify-between gap-2 pb-2">
        <span className="flex items-center gap-1.5 text-xs font-semibold text-foreground">
          <CaptionsIcon className="size-3.5 text-primary" />
          {t("cc.label", uiLanguage)}
        </span>
        <div className="flex items-center gap-1.5">
          {isEnabled ? (
            <>
              <Button
                size="icon-xs"
                variant="outline"
                onClick={() => {
                  const target = Math.max(0, activeIdx - 1)
                  if (segments[target]) onSeek(segments[target].startTime)
                }}
                disabled={activeIdx <= 0}
                aria-label="Previous caption line"
              >
                <ChevronLeftIcon />
              </Button>
              <Button
                size="icon-xs"
                variant="outline"
                onClick={() => {
                  const target = Math.min(segments.length - 1, activeIdx + 1)
                  if (segments[target]) onSeek(segments[target].startTime)
                }}
                disabled={activeIdx >= segments.length - 1}
                aria-label="Next caption line"
              >
                <ChevronRightIcon />
              </Button>
            </>
          ) : null}
          <Button
            size="xs"
            variant={isEnabled ? "default" : "outline"}
            onClick={onToggleEnabled}
          >
            {isEnabled ? "CC ON" : "CC OFF"}
          </Button>
        </div>
      </div>

      {isEnabled ? (
        <div className="rail-surface flex flex-col gap-1.5 rounded-lg border border-sidebar-border bg-sidebar px-4 py-3 text-sidebar-foreground">
          <div className="flex items-center justify-between gap-2 text-[11px] text-sidebar-foreground/70">
            <span className="flex items-center gap-2 truncate">
              {activeSeg ? (
                <>
                  <Badge variant="secondary">{activeSeg.speakerLabel}</Badge>
                  {activeSeg.voiceEstimate ? (
                    <span>
                      {formatVoiceGenderLabel(activeSeg.voiceEstimate)}
                    </span>
                  ) : null}
                </>
              ) : (
                <Badge variant="secondary">CC</Badge>
              )}
            </span>
            <span className="tabular-tc shrink-0">
              {formatTimecode(activeSeg?.startTime ?? currentTime, true)}
            </span>
          </div>

          <p
            aria-live="polite"
            className="text-base leading-relaxed font-medium text-sidebar-foreground sm:text-lg"
          >
            {activeSeg ? activeSeg.text : t("cc.waiting", uiLanguage)}
          </p>

          {nextSeg ? (
            <p className="truncate text-xs text-sidebar-foreground/55">
              Next · {formatTimecode(nextSeg.startTime)} — {nextSeg.text}
            </p>
          ) : null}
        </div>
      ) : null}
    </section>
  )
}
