import * as React from "react"
import { PhoneCallIcon, UploadIcon } from "lucide-react"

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
import { importCallAudioFileInBrowser } from "@/lib/callAudioAnalyzer"
import type { RecordingSession } from "@/types/revox"

interface CallImportDialogProps {
  onImportedCall: (session: RecordingSession) => void
}

export function CallImportDialog({ onImportedCall }: CallImportDialogProps) {
  const [open, setOpen] = React.useState(false)
  const [title, setTitle] = React.useState("")
  const [lockWithPasskey, setLockWithPasskey] = React.useState(true)
  const [selectedFile, setSelectedFile] = React.useState<File | null>(null)
  const [busy, setBusy] = React.useState(false)
  const [error, setError] = React.useState<string | null>(null)

  const handleImport = async (e: React.FormEvent) => {
    e.preventDefault()
    if (!selectedFile) {
      setError("Please select a call recording file (.m4a, .mp3, .wav, .webm).")
      return
    }
    setBusy(true)
    setError(null)
    try {
      const session = await importCallAudioFileInBrowser({
        file: selectedFile,
        title,
        lockWithPasskey,
      })
      onImportedCall(session)
      setSelectedFile(null)
      setTitle("")
      setOpen(false)
    } catch (err) {
      setError(
        err instanceof Error
          ? err.message
          : "Unable to decode this audio file in the browser."
      )
    } finally {
      setBusy(false)
    }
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
          <PhoneCallIcon className="size-3.5" />
          Phone Call Import
        </span>
        <span className="tabular-tc text-[11px]">.m4a</span>
      </DialogTrigger>

      <DialogContent className="sm:max-w-lg">
        <DialogHeader>
          <DialogTitle>Import Phone Call Recording</DialogTitle>
          <DialogDescription>
            Import an iOS 18+ Phone Call Recording (.m4a from Notes / Voice
            Memos) or any call audio file. ReVox decodes the real waveform
            locally, detects Caller/Callee speakers (A/B/C), and can guard
            playback with a Passkey.
          </DialogDescription>
        </DialogHeader>

        <form onSubmit={handleImport} className="flex flex-col gap-4">
          {error ? (
            <Alert variant="destructive">
              <AlertTitle>Import Error</AlertTitle>
              <AlertDescription>{error}</AlertDescription>
            </Alert>
          ) : null}

          <FieldGroup>
            <Field>
              <FieldLabel htmlFor="call-file">
                Call Audio File (.m4a / .mp3 / .wav / .webm)
              </FieldLabel>
              <Input
                id="call-file"
                type="file"
                accept="audio/*,.m4a,.mp3,.wav,.webm,.ogg"
                onChange={(e) => {
                  const file = e.target.files?.[0] ?? null
                  setSelectedFile(file)
                  setError(null)
                }}
              />
              <FieldDescription>
                Processed 100% locally in your browser via Web Audio API — audio
                is never uploaded.
              </FieldDescription>
            </Field>

            <Field>
              <FieldLabel htmlFor="call-title">
                Call Title (Optional)
              </FieldLabel>
              <Input
                id="call-title"
                value={title}
                onChange={(e) => setTitle(e.target.value)}
                placeholder="e.g. Client Follow-up Call"
              />
            </Field>

            <Field orientation="horizontal">
              <FieldLabel htmlFor="call-passkey">
                Protect Call with Passkey
              </FieldLabel>
              <Switch
                id="call-passkey"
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
            <Button type="submit" size="sm" disabled={busy || !selectedFile}>
              <UploadIcon data-icon="inline-start" />
              {busy ? "Analyzing Waveform..." : "Analyze & Import Call"}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}
