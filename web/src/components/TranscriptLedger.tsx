import {
  BookmarkIcon,
  SearchIcon,
  UsersIcon,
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
import {
  formatVoiceGenderLabel,
  summarizeParticipants,
} from "@/lib/voiceDiarizer"
import type { SpeakerProfile, TranscriptSegment } from "@/types/revox"

interface TranscriptLedgerProps {
  segments: TranscriptSegment[]
  speakers: SpeakerProfile[]
  selectedSpeakerId: string | null
  onSelectSpeaker: (speakerId: string | null) => void
  livePartialTranscript?: string
  currentTime: number
  searchQuery: string
  onSearchChange: (q: string) => void
  onSeek: (seconds: number) => void
  onToggleSegmentBookmark: (segmentId: string) => void
}

export function TranscriptLedger({
  segments,
  speakers,
  selectedSpeakerId,
  onSelectSpeaker,
  livePartialTranscript,
  currentTime,
  searchQuery,
  onSearchChange,
  onSeek,
  onToggleSegmentBookmark,
}: TranscriptLedgerProps) {
  const normalized = searchQuery.trim().toLowerCase()
  const summary = summarizeParticipants(speakers)

  const filtered = segments.filter((seg) => {
    if (selectedSpeakerId && seg.speakerId !== selectedSpeakerId) return false
    if (!normalized) return true
    return (
      seg.text.toLowerCase().includes(normalized) ||
      seg.speakerLabel.toLowerCase().includes(normalized) ||
      (seg.speakerId?.toLowerCase() === normalized)
    )
  })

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
          {normalized || selectedSpeakerId ? (
            <Badge variant="secondary">Filtered</Badge>
          ) : null}
        </div>
      </div>

      {speakers.length > 0 ? (
        <div className="flex flex-wrap items-center gap-2 border-b bg-secondary/35 px-4 py-2.5 md:px-6">
          <span className="flex items-center gap-1.5 text-xs font-semibold text-foreground">
            <UsersIcon className="size-3.5 text-primary" />
            {summary.conciseLabel}
          </span>

          <div className="flex flex-wrap items-center gap-1.5">
            {speakers.map((spk) => {
              const isSelected = selectedSpeakerId === spk.id
              return (
                <Button
                  key={spk.id}
                  size="xs"
                  variant={isSelected ? "default" : "outline"}
                  onClick={() =>
                    onSelectSpeaker(isSelected ? null : spk.id)
                  }
                >
                  <span className="font-semibold">{spk.displayName}</span>
                  <span>· {formatVoiceGenderLabel(spk.voiceEstimate)}</span>
                  <span className="tabular-tc opacity-75">
                    ~{Math.round(spk.averagePitchHz)}Hz
                  </span>
                </Button>
              )
            })}
            {selectedSpeakerId ? (
              <Button
                size="xs"
                variant="ghost"
                onClick={() => onSelectSpeaker(null)}
              >
                All
              </Button>
            ) : null}
          </div>
        </div>
      ) : null}

      <ScrollArea className="min-h-0 flex-1">
        <div className="flex flex-col gap-1.5 px-4 py-4 md:px-6">
          {livePartialTranscript ? (
            <div className="grid grid-cols-[68px_4px_minmax(0,1fr)] gap-3.5 rounded-md bg-selection-wash px-3 py-2.5">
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
                  {searchQuery || selectedSpeakerId
                    ? "No utterances matched the active search or speaker filter."
                    : "Start a recording or select a session with speech segments to review its lined transcript."}
                </EmptyDescription>
              </EmptyHeader>
              {searchQuery || selectedSpeakerId ? (
                <EmptyContent>
                  <Button
                    variant="outline"
                    size="sm"
                    onClick={() => {
                      onSearchChange("")
                      onSelectSpeaker(null)
                    }}
                  >
                    Reset Filters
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
                    className={cn(
                      "mt-1 h-full min-h-8 w-1 rounded-full",
                      seamClass
                    )}
                    aria-hidden="true"
                  />

                  <button
                    type="button"
                    onClick={() => onSeek(seg.startTime)}
                    className="flex min-w-0 flex-col gap-1 text-left focus-visible:outline-none"
                  >
                    <div className="flex flex-wrap items-center gap-2">
                      {seg.speakerId ? (
                        <Badge variant="default">{seg.speakerId}</Badge>
                      ) : null}
                      <span className="text-xs font-semibold text-primary">
                        {seg.speakerLabel}
                      </span>
                      {seg.voiceEstimate ? (
                        <Badge variant="secondary">
                          {formatVoiceGenderLabel(seg.voiceEstimate)}
                          {seg.pitchHz ? ` · ${Math.round(seg.pitchHz)}Hz` : ""}
                        </Badge>
                      ) : null}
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
