import * as React from "react"
import { LinkIcon, PlayIcon } from "lucide-react"

import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog"
import {
  Field,
  FieldDescription,
  FieldGroup,
  FieldLabel,
} from "@/components/ui/field"
import { Input } from "@/components/ui/input"
import { Switch } from "@/components/ui/switch"
import { Textarea } from "@/components/ui/textarea"
import {
  YOUTUBE_TEST_PRESETS,
  buildYouTubeTestSession,
  fetchYouTubeOEmbed,
  parseYouTubeUrl,
  type YouTubePreset,
} from "@/lib/youtubeInput"
import type { RecordingSession } from "@/types/revox"

interface YouTubeImportDialogProps {
  onImportSession: (session: RecordingSession, startSeconds: number) => void
}

export function YouTubeImportDialog({
  onImportSession,
}: YouTubeImportDialogProps) {
  const [open, setOpen] = React.useState(false)
  const [urlInput, setUrlInput] = React.useState(YOUTUBE_TEST_PRESETS[0].url)
  const [titleOverride, setTitleOverride] = React.useState("")
  const [transcriptText, setTranscriptText] = React.useState(
    YOUTUBE_TEST_PRESETS[0].sampleTranscript
  )
  const [lockWithPasskey, setLockWithPasskey] = React.useState(false)
  const [busy, setBusy] = React.useState(false)
  const [error, setError] = React.useState<string | null>(null)

  const applyPreset = (preset: YouTubePreset) => {
    setUrlInput(preset.url)
    setTitleOverride(preset.title)
    setTranscriptText(preset.sampleTranscript)
    setError(null)
  }

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault()
    setError(null)

    const parsed = parseYouTubeUrl(urlInput)
    if (!parsed) {
      setError(
        "Please enter a valid YouTube URL (youtube.com/watch?v=..., youtu.be/..., shorts/..., or 11-char video ID)."
      )
      return
    }

    setBusy(true)
    const meta = await fetchYouTubeOEmbed(parsed.canonicalUrl)
    setBusy(false)

    const presetMatch = YOUTUBE_TEST_PRESETS.find((p) => p.url === urlInput.trim())
    const finalTitle =
      titleOverride.trim() ||
      meta?.title ||
      presetMatch?.title ||
      `YouTube Test (${parsed.videoId})`
    const channelName = meta?.authorName || presetMatch?.channel || "YouTube"

    const session = buildYouTubeTestSession({
      parsed,
      title: finalTitle,
      channelName,
      durationSeconds: presetMatch?.duration,
      transcriptText,
      isPasskeyProtected: lockWithPasskey,
    })

    onImportSession(session, parsed.startSeconds)
    setOpen(false)
  }

  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger
        render={
          <Button
            variant="outline"
            size="sm"
            className="w-full justify-between"
          />
        }
      >
        <span className="flex items-center gap-2">
          <LinkIcon className="size-3.5" />
          YouTube Test Input
        </span>
        <span className="tabular-tc text-[11px]">URL</span>
      </DialogTrigger>

      <DialogContent className="sm:max-w-lg">
        <DialogHeader>
          <DialogTitle>Import YouTube URL as Test Input</DialogTitle>
          <DialogDescription>
            Load any YouTube URL to test ReVox’s synchronized activity timeline,
            speaker clustering, Passkey lock, and MCP seek tools.
          </DialogDescription>
        </DialogHeader>

        <form onSubmit={handleSubmit} className="flex flex-col gap-4">
          <div className="flex flex-col gap-1.5">
            <span className="text-xs font-semibold text-foreground">
              Quick Test Presets
            </span>
            <div className="flex flex-wrap gap-1.5">
              {YOUTUBE_TEST_PRESETS.map((preset) => (
                <Button
                  key={preset.id}
                  type="button"
                  size="xs"
                  variant="secondary"
                  onClick={() => applyPreset(preset)}
                >
                  <PlayIcon data-icon="inline-start" />
                  {preset.label}
                </Button>
              ))}
            </div>
          </div>

          {error ? (
            <Alert variant="destructive">
              <AlertTitle>Invalid YouTube URL</AlertTitle>
              <AlertDescription>{error}</AlertDescription>
            </Alert>
          ) : null}

          <FieldGroup>
            <Field>
              <FieldLabel htmlFor="yt-url">YouTube URL or Video ID</FieldLabel>
              <Input
                id="yt-url"
                value={urlInput}
                onChange={(e) => setUrlInput(e.target.value)}
                placeholder="https://www.youtube.com/watch?v=..."
              />
              <FieldDescription>
                Fetches official video title via YouTube oEmbed and embeds the
                synced player.
              </FieldDescription>
            </Field>

            <Field>
              <FieldLabel htmlFor="yt-title">
                Custom Session Title (Optional)
              </FieldLabel>
              <Input
                id="yt-title"
                value={titleOverride}
                onChange={(e) => setTitleOverride(e.target.value)}
                placeholder="Leave blank to use YouTube video title"
              />
            </Field>

            <Field>
              <FieldLabel htmlFor="yt-transcript">
                Timed Transcript / SRT / VTT (Optional)
              </FieldLabel>
              <Textarea
                id="yt-transcript"
                rows={5}
                value={transcriptText}
                onChange={(e) => setTranscriptText(e.target.value)}
                placeholder="Paste YouTube 'Show transcript' lines (0:12 Speaker A: ...) or SRT/VTT captions"
              />
              <FieldDescription>
                Lines with timestamps automatically build the speech/movement
                activity timeline and Speaker A/B/C diarization.
              </FieldDescription>
            </Field>

            <Field orientation="horizontal">
              <FieldLabel htmlFor="yt-passkey">
                Require Passkey to Listen
              </FieldLabel>
              <Switch
                id="yt-passkey"
                checked={lockWithPasskey}
                onCheckedChange={setLockWithPasskey}
              />
            </Field>
          </FieldGroup>

          <DialogFooter>
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => setOpen(false)}
            >
              Cancel
            </Button>
            <Button type="submit" size="sm" disabled={busy}>
              {busy ? "Loading YouTube..." : "Load Test Session"}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}
