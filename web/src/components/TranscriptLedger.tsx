import {
  BookmarkIcon,
  SearchIcon,
  XIcon,
} from "lucide-react"

import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import {
  Empty,
  EmptyContent,
  EmptyDescription,
  EmptyHeader,
  EmptyMedia,
  EmptyTitle,
} from "@/components/ui/empty"
import {
  InputGroup,
  InputGroupAddon,
  InputGroupInput,
} from "@/components/ui/input-group"
import { ScrollArea } from "@/components/ui/scroll-area"
import { formatTimecode } from "@/lib/sampleSessions"
import { cn } from "@/lib/utils"
import type { TranscriptSegment } from "@/types/revox"

interface TranscriptLedgerProps {
  segments: TranscriptSegment[]
  livePartialTranscript?: string
  currentTime: number
  searchQuery: string
  onSearchChange: (q: string) => void
  onSeek: (seconds: number) => void
  onToggleSegmentBookmark: (segmentId: string) => void
}

export function TranscriptLedger({
  segments,
  livePartialTranscript,
  currentTime,
  searchQuery,
  onSearchChange,
  onSeek,
  onToggleSegmentBookmark,
}: TranscriptLedgerProps) {
  const normalized = searchQuery.trim().toLowerCase()
  const filtered = normalized
    ? segments.filter(
        (seg) =>
          seg.text.toLowerCase().includes(normalized) ||
          seg.speakerLabel.toLowerCase().includes(normalized)
      )
    : segments

  return (
    <section
      aria-label="Synchronized transcript ledger"
      className="flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden bg-background"
    >
      <div className="flex flex-wrap items-center justify-between gap-3 border-b px-4 py-3 md:px-6">
        <div className="w-full max-w-sm">
          <InputGroup>
            <InputGroupAddon>
              <SearchIcon className="size-4 text-muted-foreground" />
            </InputGroupAddon>
            <InputGroupInput
              value={searchQuery}
              onChange={(e) => onSearchChange(e.target.value)}
              placeholder="Search transcript or speaker..."
              aria-label="Search transcript"
            />
            {searchQuery ? (
              <InputGroupAddon align="inline-end">
                <Button
                  size="icon-xs"
                  variant="ghost"
                  onClick={() => onSearchChange("")}
                  aria-label="Clear transcript search"
                >
                  <XIcon />
                </Button>
              </InputGroupAddon>
            ) : null}
          </InputGroup>
        </div>

        <div className="flex items-center gap-2 text-xs text-muted-foreground tabular-tc">
          <span>
            {filtered.length} / {segments.length} lines
          </span>
          {normalized ? <Badge variant="secondary">Filtered</Badge> : null}
        </div>
      </div>

      <ScrollArea className="min-h-0 flex-1">
        <div className="flex flex-col gap-1.5 px-4 py-4 md:px-6">
          {livePartialTranscript ? (
            <div className="grid grid-cols-[72px_4px_1fr] gap-3.5 rounded-md bg-selection-wash px-3 py-2.5">
              <span className="tabular-tc pt-0.5 text-xs font-semibold text-destructive">
                LIVE
              </span>
              <span className="w-1 rounded-full bg-speech" aria-hidden="true" />
              <div className="flex flex-col gap-1">
                <span className="text-xs font-semibold text-primary">
                  On-Device Live Caption
                </span>
                <p className="max-w-[68ch] text-sm leading-relaxed text-foreground">
                  {livePartialTranscript}
                </p>
              </div>
            </div>
          ) : null}

          {filtered.length === 0 ? (
            <Empty>
              <EmptyHeader>
                <EmptyMedia variant="icon">
                  <SearchIcon />
                </EmptyMedia>
                <EmptyTitle>No matching transcript lines</EmptyTitle>
                <EmptyDescription>
                  {searchQuery
                    ? `No utterances matched "${searchQuery}". Try another term or clear the filter.`
                    : "Start a recording or select a session with speech segments to review its lined transcript."}
                </EmptyDescription>
              </EmptyHeader>
              {searchQuery ? (
                <EmptyContent>
                  <Button
                    variant="outline"
                    size="sm"
                    onClick={() => onSearchChange("")}
                  >
                    Clear Search
                  </Button>
                </EmptyContent>
              ) : null}
            </Empty>
          ) : (
            filtered.map((seg) => {
              const isCurrent =
                currentTime >= seg.startTime && currentTime <= seg.endTime + 0.4
              const seamClass = isCurrent
                ? "bg-primary"
                : seg.kind === "motion"
                  ? "bg-motion"
                  : "bg-speech"

              return (
                <div
                  key={seg.id}
                  className={cn(
                    "group grid min-w-0 grid-cols-[56px_4px_minmax(0,1fr)_auto] items-start gap-2.5 rounded-md px-2.5 py-2.5 transition-colors sm:grid-cols-[68px_4px_minmax(0,1fr)_auto] sm:gap-3.5 sm:px-3",
                    isCurrent
                      ? "bg-selection-wash"
                      : "hover:bg-secondary/70"
                  )}
                >
                  <button
                    type="button"
                    onClick={() => onSeek(seg.startTime)}
                    className="tabular-tc pt-0.5 text-left text-xs font-medium text-muted-foreground hover:text-primary focus-visible:text-primary focus-visible:outline-none"
                    title={`Seek to ${formatTimecode(seg.startTime, true)}`}
                  >
                    {formatTimecode(seg.startTime, true)}
                  </button>

                  <span
                    className={cn("mt-1 h-full min-h-8 w-1 rounded-full", seamClass)}
                    aria-hidden="true"
                  />

                  <button
                    type="button"
                    onClick={() => onSeek(seg.startTime)}
                    className="flex min-w-0 flex-col gap-1 text-left focus-visible:outline-none"
                  >
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="text-xs font-semibold text-primary">
                        {seg.speakerLabel}
                      </span>
                      <Badge variant="outline">
                        {seg.kind === "motion" ? "Movement" : "Speech"}
                      </Badge>
                      <span className="tabular-tc text-[11px] text-muted-foreground">
                        {Math.round(seg.confidence * 100)}%
                      </span>
                    </div>
                    <p className="max-w-[68ch] break-words text-sm leading-relaxed text-foreground">
                      {seg.text}
                    </p>
                  </button>

                  <Button
                    size="icon-xs"
                    variant={seg.isBookmarked ? "secondary" : "ghost"}
                    onClick={() => onToggleSegmentBookmark(seg.id)}
                    aria-label={
                      seg.isBookmarked
                        ? "Remove bookmark from line"
                        : "Bookmark this transcript line"
                    }
                  >
                    <BookmarkIcon
                      className={cn(
                        seg.isBookmarked ? "fill-primary text-primary" : ""
                      )}
                    />
                  </Button>
                </div>
              )
            })
          )}
        </div>
      </ScrollArea>
    </section>
  )
}
