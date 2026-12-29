import * as React from "react"
import {
  ActivityIcon,
  AlertTriangleIcon,
  BedDoubleIcon,
  BookmarkIcon,
  CheckIcon,
  CopyIcon,
  CpuIcon,
  ExternalLinkIcon,
  EyeOffIcon,
  KeyRoundIcon,
  LockIcon,
  MapPinIcon,
  PencilIcon,
  RadioIcon,
  UsersIcon,
  WifiIcon,
  WifiOffIcon,
} from "lucide-react"

import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import {
  Field,
  FieldDescription,
  FieldGroup,
  FieldLabel,
} from "@/components/ui/field"
import { Input } from "@/components/ui/input"
import { ScrollArea } from "@/components/ui/scroll-area"
import { Separator } from "@/components/ui/separator"
import { Switch } from "@/components/ui/switch"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { type AppUILanguage, t } from "@/lib/i18n"
import {
  buildOpenStreetMapUrl,
  searchPlaces,
} from "@/lib/placeRegistry"
import { formatTimecode } from "@/lib/sampleSessions"
import { cn } from "@/lib/utils"
import { formatVoiceGenderLabel } from "@/lib/voiceDiarizer"
import {
  findRecordingsByPerson,
  searchVoicePeople,
} from "@/lib/voicePersonRegistry"
import type {
  ActivitySpike,
  BookmarkMarker,
  ConnectionMode,
  McpToolLogEntry,
  PlaceCluster,
  RecordingSession,
  SleepBreathingSummary,
  VoicePerson,
} from "@/types/revox"

interface RemoteInspectorProps {
  uiLanguage: AppUILanguage
  spikes: ActivitySpike[]
  bookmarks: BookmarkMarker[]
  sleepReport?: SleepBreathingSummary | null
  isScanningSleep?: boolean
  onScanSleep?: () => void
  people: VoicePerson[]
  places: PlaceCluster[]
  sessions: RecordingSession[]
  filterPersonId: string | null
  filterPlaceId: string | null
  connectionMode: ConnectionMode
  connectionError: string | null
  deviceName: string
  lanUrl: string
  lanPin: string
  isStealthActive: boolean
  liveLevel: number
  mcpLogs: McpToolLogEntry[]
  onSelectFilterPerson: (personId: string | null) => void
  onSelectFilterPlace: (placeId: string | null) => void
  onRenamePerson: (personId: string, newName: string) => void
  onOpenRecording: (sessionId: string, firstTimestamp: number) => void
  onLanUrlChange: (value: string) => void
  onLanPinChange: (value: string) => void
  onConnectLan: (mode?: "passkey" | "pin") => void
  onDisconnectLan: () => void
  onToggleStealth: (enabled: boolean) => void
  onSeek: (seconds: number) => void
}

const MCP_PAGE_URL = "https://yongjhih.github.io/revox/mcp.html"
const AI_PROXY_ADD_CMD = `npx ai-proxy add ${MCP_PAGE_URL} --name revox`
const AI_PROXY_DASHBOARD_URL = `https://yongjhih.github.io/ai-proxy/dashboard#add-url=${encodeURIComponent(MCP_PAGE_URL)}`

export function RemoteInspector({
  uiLanguage,
  spikes,
  bookmarks,
  sleepReport,
  isScanningSleep = false,
  onScanSleep,
  people,
  places,
  sessions,
  filterPersonId,
  filterPlaceId,
  connectionMode,
  connectionError,
  deviceName,
  lanUrl,
  lanPin,
  isStealthActive,
  liveLevel,
  mcpLogs,
  onSelectFilterPerson,
  onSelectFilterPlace,
  onRenamePerson,
  onOpenRecording,
  onLanUrlChange,
  onLanPinChange,
  onConnectLan,
  onDisconnectLan,
  onToggleStealth,
  onSeek,
}: RemoteInspectorProps) {
  const [copiedCmd, setCopiedCmd] = React.useState(false)
  const [showOptionalPin, setShowOptionalPin] = React.useState(false)
  const [peopleQuery, setPeopleQuery] = React.useState("")
  const [placesQuery, setPlacesQuery] = React.useState("")
  const [editingPersonId, setEditingPersonId] = React.useState<string | null>(
    null
  )
  const [draftPersonName, setDraftPersonName] = React.useState("")

  const visiblePeople = React.useMemo(
    () => searchVoicePeople(peopleQuery, people),
    [people, peopleQuery]
  )

  const visiblePlaces = React.useMemo(
    () => searchPlaces(placesQuery, places),
    [places, placesQuery]
  )

  const copyCommand = async () => {
    try {
      await navigator.clipboard.writeText(AI_PROXY_ADD_CMD)
      setCopiedCmd(true)
      window.setTimeout(() => setCopiedCmd(false), 1800)
    } catch {
      // Clipboard blocked in non-HTTPS contexts
    }
  }

  return (
    <aside
      aria-label="Activity peaks, iOS remote bridge, and MCP Pages inspector"
      className="flex h-full min-h-0 flex-col border-l bg-secondary/35"
    >
      <Tabs defaultValue="peaks" className="flex min-h-0 flex-1 flex-col">
        <div className="border-b px-2 py-3">
          <TabsList className="w-full">
            <TabsTrigger value="peaks" className="flex-1 px-1 text-xs">
              <ActivityIcon />
              <span className="sr-only sm:not-sr-only">
                {t("tabs.peaks", uiLanguage)}
              </span>
            </TabsTrigger>
            <TabsTrigger value="people" className="flex-1 px-1 text-xs">
              <UsersIcon />
              <span className="sr-only sm:not-sr-only">
                {t("tabs.people", uiLanguage)}
              </span>
            </TabsTrigger>
            <TabsTrigger value="places" className="flex-1 px-1 text-xs">
              <MapPinIcon />
              <span className="sr-only sm:not-sr-only">
                {t("tabs.places", uiLanguage)}
              </span>
            </TabsTrigger>
            <TabsTrigger value="remote" className="flex-1 px-1 text-xs">
              <RadioIcon />
              <span className="sr-only sm:not-sr-only">
                {t("tabs.lan", uiLanguage)}
              </span>
            </TabsTrigger>
            <TabsTrigger value="mcp" className="flex-1 px-1 text-xs">
              <CpuIcon />
              <span className="sr-only sm:not-sr-only">
                {t("tabs.mcp", uiLanguage)}
              </span>
            </TabsTrigger>
          </TabsList>
        </div>

        <TabsContent value="peaks" className="min-h-0 flex-1">
          <ScrollArea className="h-full">
            <div className="flex flex-col gap-4 p-4">
              <div className="flex flex-col gap-2">
                <div className="flex items-center justify-between">
                  <h3 className="text-xs font-semibold text-foreground">
                    Detected Activity Spikes
                  </h3>
                  <span className="tabular-tc text-xs text-muted-foreground">
                    {spikes.length}
                  </span>
                </div>
                <div className="flex flex-col gap-1.5">
                  {spikes.map((spike) => (
                    <button
                      key={spike.id}
                      type="button"
                      onClick={() => onSeek(spike.startTime)}
                      className="flex items-center justify-between rounded-md border bg-card px-3 py-2 text-left text-xs transition-colors hover:bg-accent focus-visible:ring-2 focus-visible:ring-ring focus-visible:outline-none"
                    >
                      <span className="flex items-center gap-2 truncate font-medium text-foreground">
                        <span
                          className={cn(
                            "size-2 shrink-0 rounded-xs",
                            spike.kind === "speech" ? "bg-speech" : "bg-motion"
                          )}
                          aria-hidden="true"
                        />
                        <span className="truncate">{spike.label}</span>
                      </span>
                      <span className="tabular-tc shrink-0 text-muted-foreground">
                        {formatTimecode(spike.startTime)}–
                        {formatTimecode(spike.endTime)}
                      </span>
                    </button>
                  ))}
                </div>
              </div>

              <Separator />

              <div className="flex flex-col gap-2">
                <div className="flex items-center justify-between gap-2">
                  <h3 className="flex items-center gap-1.5 text-xs font-semibold text-foreground">
                    <BedDoubleIcon className="size-3.5 text-primary" />
                    {t("sleep.title", uiLanguage)}
                  </h3>
                  {onScanSleep ? (
                    <Button
                      size="xs"
                      variant="outline"
                      onClick={onScanSleep}
                      disabled={isScanningSleep}
                    >
                      {isScanningSleep
                        ? t("sleep.scanning", uiLanguage)
                        : sleepReport
                          ? t("sleep.rescan", uiLanguage)
                          : t("sleep.scan", uiLanguage)}
                    </Button>
                  ) : null}
                </div>

                {!sleepReport ? (
                  <p className="text-xs text-muted-foreground">
                    {t("sleep.prompt", uiLanguage)}
                  </p>
                ) : sleepReport.snoreEvents.length === 0 &&
                  sleepReport.breathingPauses.length === 0 ? (
                  <p className="text-xs text-muted-foreground">
                    {t("sleep.none", uiLanguage)}
                  </p>
                ) : (
                  <div className="flex flex-col gap-2">
                    <div className="grid grid-cols-2 gap-2">
                      <div className="rounded-md border bg-card px-2.5 py-2">
                        <div className="text-[10px] text-muted-foreground">
                          {t("sleep.snores", uiLanguage)}
                        </div>
                        <div className="tabular-tc text-xs font-semibold text-foreground">
                          {sleepReport.snoreEvents.length} (
                          {Math.round(sleepReport.totalSnoreSeconds)}s)
                        </div>
                      </div>
                      <div className="rounded-md border bg-card px-2.5 py-2">
                        <div className="text-[10px] text-muted-foreground">
                          {t("sleep.pauses", uiLanguage)}
                        </div>
                        <div className="tabular-tc text-xs font-semibold text-primary">
                          {sleepReport.breathingPauses.length}
                          {sleepReport.longestPauseSeconds > 0
                            ? ` (max ${sleepReport.longestPauseSeconds}s)`
                            : ""}
                        </div>
                      </div>
                    </div>

                    {sleepReport.breathingPauses.map((pause) => (
                      <button
                        key={pause.id}
                        type="button"
                        onClick={() => onSeek(Math.max(0, pause.startTime - 2))}
                        className="flex items-center justify-between gap-2 rounded-md border border-primary/40 bg-card px-3 py-2 text-left text-xs transition-colors hover:bg-accent"
                      >
                        <span className="flex items-center gap-2 truncate font-medium text-foreground">
                          <AlertTriangleIcon className="size-3.5 shrink-0 text-primary" />
                          <span className="truncate">
                            {pause.followedByRecoveryGasp
                              ? `Pause ${pause.durationSeconds}s + Gasp`
                              : `Pause ${pause.durationSeconds}s`}
                          </span>
                        </span>
                        <span className="tabular-tc shrink-0 text-muted-foreground">
                          {formatTimecode(pause.startTime)}–
                          {formatTimecode(pause.endTime)}
                        </span>
                      </button>
                    ))}

                    <div className="flex flex-wrap gap-1.5">
                      {sleepReport.snoreEvents.slice(0, 12).map((sn) => (
                        <button
                          key={sn.id}
                          type="button"
                          onClick={() => onSeek(sn.startTime)}
                          className="rounded border bg-card px-2 py-1 text-[11px] tabular-tc text-foreground hover:bg-accent"
                        >
                          Snore · {formatTimecode(sn.startTime)}
                        </button>
                      ))}
                    </div>

                    <p className="text-[10px] leading-relaxed text-muted-foreground">
                      {t("sleep.disclaimer", uiLanguage)}
                    </p>
                  </div>
                )}
              </div>

              <Separator />

              <div className="flex flex-col gap-2">
                <div className="flex items-center justify-between">
                  <h3 className="text-xs font-semibold text-foreground">
                    Bookmarks
                  </h3>
                  <span className="tabular-tc text-xs text-muted-foreground">
                    {bookmarks.length}
                  </span>
                </div>
                {bookmarks.length === 0 ? (
                  <p className="text-xs text-muted-foreground">
                    Click Bookmark on the timeline or press double-tap in iOS
                    stealth mode to pin key moments.
                  </p>
                ) : (
                  <div className="flex flex-col gap-1.5">
                    {bookmarks.map((bm) => (
                      <button
                        key={bm.id}
                        type="button"
                        onClick={() => onSeek(bm.time)}
                        className="flex items-center justify-between gap-2 rounded-md border bg-card px-3 py-2 text-left text-xs transition-colors hover:bg-accent"
                      >
                        <span className="flex items-center gap-2 truncate text-foreground">
                          <BookmarkIcon className="size-3.5 shrink-0 text-primary" />
                          <span className="truncate">{bm.note}</span>
                        </span>
                        <span className="tabular-tc shrink-0 text-muted-foreground">
                          {formatTimecode(bm.time, true)}
                        </span>
                      </button>
                    ))}
                  </div>
                )}
              </div>
            </div>
          </ScrollArea>
        </TabsContent>

        <TabsContent value="people" className="min-h-0 flex-1">
          <ScrollArea className="h-full">
            <div className="flex flex-col gap-3 p-4">
              <div className="flex items-center justify-between">
                <h3 className="text-xs font-semibold text-foreground">
                  Cross-Recording Voice Profiles
                </h3>
                <span className="tabular-tc text-xs text-muted-foreground">
                  {visiblePeople.length}
                </span>
              </div>

              <Input
                value={peopleQuery}
                onChange={(e) => setPeopleQuery(e.target.value)}
                placeholder="Search Person, P1, 男聲, 女聲..."
                aria-label="Search cross-recording people"
              />

              <div className="flex flex-col gap-2">
                {visiblePeople.map((person) => {
                  const isFiltered = filterPersonId === person.id
                  const matches = findRecordingsByPerson(person.id, sessions)
                  const isEditing = editingPersonId === person.id

                  return (
                    <div
                      key={person.id}
                      className={cn(
                        "flex flex-col gap-2 rounded-md border bg-card p-3 transition-colors",
                        isFiltered ? "border-primary bg-selection-wash/60" : ""
                      )}
                    >
                      <div className="flex items-center justify-between gap-2">
                        {isEditing ? (
                          <div className="flex flex-1 items-center gap-1.5">
                            <Input
                              value={draftPersonName}
                              onChange={(e) =>
                                setDraftPersonName(e.target.value)
                              }
                              onKeyDown={(e) => {
                                if (e.key === "Enter" && draftPersonName.trim()) {
                                  onRenamePerson(person.id, draftPersonName)
                                  setEditingPersonId(null)
                                }
                              }}
                              aria-label="Rename person"
                            />
                            <Button
                              size="xs"
                              onClick={() => {
                                if (draftPersonName.trim()) {
                                  onRenamePerson(person.id, draftPersonName)
                                }
                                setEditingPersonId(null)
                              }}
                            >
                              Save
                            </Button>
                          </div>
                        ) : (
                          <button
                            type="button"
                            onClick={() =>
                              onSelectFilterPerson(
                                isFiltered ? null : person.id
                              )
                            }
                            className="flex min-w-0 flex-1 items-center gap-2 text-left"
                          >
                            <Badge variant={isFiltered ? "default" : "secondary"}>
                              {person.code}
                            </Badge>
                            <span className="truncate text-xs font-semibold text-foreground">
                              {person.name}
                            </span>
                            <Badge variant="outline">
                              {formatVoiceGenderLabel(person.voiceEstimate)}
                            </Badge>
                          </button>
                        )}

                        {!isEditing ? (
                          <Button
                            size="icon-xs"
                            variant="ghost"
                            onClick={() => {
                              setEditingPersonId(person.id)
                              setDraftPersonName(person.name)
                            }}
                            aria-label={`Rename ${person.name}`}
                          >
                            <PencilIcon />
                          </Button>
                        ) : null}
                      </div>

                      <div className="flex items-center justify-between text-[11px] text-muted-foreground tabular-tc">
                        <span>
                          {person.sessionIds.length} 場錄音 · ~
                          {Math.round(person.meanPitchHz)} Hz
                        </span>
                        <span>{Math.round(person.totalSpeakingSeconds)}s</span>
                      </div>

                      <div className="flex flex-col gap-1">
                        {matches.map((m) => (
                          <button
                            key={m.id}
                            type="button"
                            onClick={() =>
                              onOpenRecording(
                                m.sessionId,
                                m.firstTimestamp
                              )
                            }
                            className="flex items-center justify-between gap-2 rounded bg-secondary/70 px-2 py-1.5 text-left text-[11px] hover:bg-accent"
                          >
                            <span className="flex min-w-0 items-center gap-1.5 truncate text-foreground">
                              {m.isPasskeyProtected ? (
                                <LockIcon className="size-3 shrink-0 text-primary" />
                              ) : null}
                              <span className="truncate">{m.sessionTitle}</span>
                            </span>
                            <span className="tabular-tc shrink-0 text-muted-foreground">
                              {formatTimecode(m.firstTimestamp)}
                            </span>
                          </button>
                        ))}
                      </div>
                    </div>
                  )
                })}
              </div>
            </div>
          </ScrollArea>
        </TabsContent>

        <TabsContent value="places" className="min-h-0 flex-1">
          <ScrollArea className="h-full">
            <div className="flex flex-col gap-3 p-4">
              <div className="flex items-center justify-between">
                <h3 className="text-xs font-semibold text-foreground">
                  Recording Places Atlas
                </h3>
                <span className="tabular-tc text-xs text-muted-foreground">
                  {visiblePlaces.length}
                </span>
              </div>

              <Input
                value={placesQuery}
                onChange={(e) => setPlacesQuery(e.target.value)}
                placeholder="Search venue, district, city..."
                aria-label="Search recording places"
              />

              {visiblePlaces.length === 0 ? (
                <p className="text-xs text-muted-foreground">
                  No geotagged recordings match your search. Enable location
                  tagging on iPhone or browser capture to organize by place.
                </p>
              ) : (
                <div className="flex flex-col gap-2">
                  {visiblePlaces.map((place) => {
                    const isFiltered = filterPlaceId === place.id
                    const placeSessions = sessions.filter((s) =>
                      place.sessionIds.includes(s.id)
                    )
                    return (
                      <div
                        key={place.id}
                        className={cn(
                          "flex flex-col gap-2 rounded-md border bg-card p-3 transition-colors",
                          isFiltered
                            ? "border-primary bg-selection-wash/60"
                            : ""
                        )}
                      >
                        <div className="flex items-start justify-between gap-2">
                          <button
                            type="button"
                            onClick={() =>
                              onSelectFilterPlace(isFiltered ? null : place.id)
                            }
                            className="flex min-w-0 flex-1 flex-col gap-0.5 text-left"
                          >
                            <span className="flex items-center gap-1.5 text-xs font-semibold text-foreground">
                              <MapPinIcon className="size-3.5 shrink-0 text-primary" />
                              <span className="truncate">{place.placeName}</span>
                            </span>
                            <span className="truncate text-[11px] text-muted-foreground">
                              {place.locality}
                              {place.country ? ` · ${place.country}` : ""}
                            </span>
                          </button>

                          <Button
                            size="icon-xs"
                            variant="ghost"
                            render={
                              <a
                                href={buildOpenStreetMapUrl(
                                  place.latitude,
                                  place.longitude
                                )}
                                target="_blank"
                                rel="noreferrer"
                                aria-label={`Open ${place.placeName} on map`}
                              />
                            }
                            nativeButton={false}
                          >
                            <ExternalLinkIcon />
                          </Button>
                        </div>

                        <div className="flex items-center justify-between text-[11px] text-muted-foreground tabular-tc">
                          <span>
                            {place.latitude.toFixed(4)},{" "}
                            {place.longitude.toFixed(4)}
                          </span>
                          <span>
                            {place.sessionIds.length} 筆 ·{" "}
                            {formatTimecode(place.totalDuration)}
                          </span>
                        </div>

                        <div className="flex flex-col gap-1">
                          {placeSessions.map((s) => (
                            <button
                              key={s.id}
                              type="button"
                              onClick={() => onOpenRecording(s.id, 0)}
                              className="flex items-center justify-between gap-2 rounded bg-secondary/70 px-2 py-1.5 text-left text-[11px] hover:bg-accent"
                            >
                              <span className="flex min-w-0 items-center gap-1.5 truncate text-foreground">
                                {s.isPasskeyProtected ? (
                                  <LockIcon className="size-3 shrink-0 text-primary" />
                                ) : null}
                                <span className="truncate">{s.title}</span>
                              </span>
                              <span className="tabular-tc shrink-0 text-muted-foreground">
                                {formatTimecode(s.duration)}
                              </span>
                            </button>
                          ))}
                        </div>
                      </div>
                    )
                  })}
                </div>
              )}
            </div>
          </ScrollArea>
        </TabsContent>

        <TabsContent value="remote" className="min-h-0 flex-1">
          <ScrollArea className="h-full">
            <div className="flex flex-col gap-4 p-4">
              <div className="flex items-center justify-between rounded-md border bg-card px-3 py-2.5">
                <div className="flex items-center gap-2">
                  {connectionMode === "lan" ? (
                    <WifiIcon className="size-4 text-live" />
                  ) : (
                    <WifiOffIcon className="size-4 text-muted-foreground" />
                  )}
                  <div className="flex flex-col">
                    <span className="text-xs font-semibold text-foreground">
                      {connectionMode === "lan"
                        ? deviceName
                        : "Standalone Browser Mode"}
                    </span>
                    <span className="text-[11px] text-muted-foreground">
                      {connectionMode === "lan"
                        ? "LAN HTTP + WebSocket active"
                        : "Local mic + labeled sample sessions"}
                    </span>
                  </div>
                </div>
                <Badge
                  variant={connectionMode === "lan" ? "default" : "secondary"}
                >
                  {connectionMode === "lan" ? "LAN" : "Local"}
                </Badge>
              </div>

              {connectionError ? (
                <Alert variant="destructive">
                  <AlertTitle>LAN Bridge Unreachable</AlertTitle>
                  <AlertDescription>{connectionError}</AlertDescription>
                </Alert>
              ) : null}

              <FieldGroup>
                <Field>
                  <FieldLabel htmlFor="lan-url">
                    iOS LAN Endpoint (_revox._tcp)
                  </FieldLabel>
                  <Input
                    id="lan-url"
                    value={lanUrl}
                    onChange={(e) => onLanUrlChange(e.target.value)}
                    placeholder="http://192.168.1.42:8421"
                  />
                  <FieldDescription>
                    Shown in ReVox iOS Remote tab. Authorize with Passkey — no
                    PIN needed.
                  </FieldDescription>
                </Field>

                {showOptionalPin ? (
                  <Field>
                    <FieldLabel htmlFor="lan-pin">
                      Optional 4-Digit PIN Fallback
                    </FieldLabel>
                    <Input
                      id="lan-pin"
                      type="password"
                      value={lanPin}
                      onChange={(e) => onLanPinChange(e.target.value)}
                      placeholder="Only needed if PIN fallback is enabled"
                    />
                  </Field>
                ) : null}
              </FieldGroup>

              <div className="flex flex-col gap-2">
                {connectionMode === "lan" ? (
                  <Button
                    variant="outline"
                    size="sm"
                    className="w-full"
                    onClick={onDisconnectLan}
                  >
                    {t("lan.disconnect", uiLanguage)}
                  </Button>
                ) : (
                  <>
                    <Button
                      size="sm"
                      className="w-full"
                      onClick={() => onConnectLan("passkey")}
                      disabled={connectionMode === "connecting"}
                    >
                      <KeyRoundIcon data-icon="inline-start" />
                      {connectionMode === "connecting"
                        ? "Authorizing Passkey..."
                        : t("lan.connect_passkey", uiLanguage)}
                    </Button>
                    <div className="flex items-center justify-between gap-2">
                      <button
                        type="button"
                        onClick={() => setShowOptionalPin((v) => !v)}
                        className="text-[11px] font-medium text-muted-foreground underline-offset-4 hover:text-foreground hover:underline"
                      >
                        {showOptionalPin
                          ? "Hide optional PIN"
                          : "Use PIN instead (Optional)"}
                      </button>
                      {showOptionalPin && lanPin.trim() ? (
                        <Button
                          size="xs"
                          variant="outline"
                          onClick={() => onConnectLan("pin")}
                          disabled={connectionMode === "connecting"}
                        >
                          Connect with PIN
                        </Button>
                      ) : null}
                    </div>
                  </>
                )}
              </div>

              <Separator />

              <div className="flex items-center justify-between rounded-md border bg-card px-3 py-2.5">
                <div className="flex items-center gap-2">
                  <EyeOffIcon className="size-4 text-muted-foreground" />
                  <div className="flex flex-col">
                    <span className="text-xs font-semibold text-foreground">
                      iOS Dark-Screen Stealth
                    </span>
                    <span className="text-[11px] text-muted-foreground">
                      Pure OLED black overlay with hold-to-unlock
                    </span>
                  </div>
                </div>
                <Switch
                  checked={isStealthActive}
                  onCheckedChange={onToggleStealth}
                  aria-label="Toggle iOS dark-screen stealth overlay"
                />
              </div>

              <div className="flex flex-col gap-1.5">
                <div className="flex justify-between text-xs text-muted-foreground">
                  <span>Acoustic Input Meter</span>
                  <span className="tabular-tc">
                    {Math.round(liveLevel * 100)}%
                  </span>
                </div>
                <div className="h-2 overflow-hidden rounded-full bg-muted">
                  <div
                    className={cn(
                      "h-full transition-all",
                      liveLevel > 0.55
                        ? "bg-speech"
                        : liveLevel > 0.25
                          ? "bg-motion"
                          : "bg-primary"
                    )}
                    style={{ width: `${Math.max(4, liveLevel * 100)}%` }}
                  />
                </div>
              </div>
            </div>
          </ScrollArea>
        </TabsContent>

        <TabsContent value="mcp" className="min-h-0 flex-1">
          <ScrollArea className="h-full">
            <div className="flex flex-col gap-4 p-4">
              <div className="flex flex-col gap-2 rounded-md border bg-card p-3">
                <div className="flex items-center justify-between">
                  <span className="text-xs font-semibold text-foreground">
                    MCP Pages Endpoint
                  </span>
                  <Badge variant="secondary">14 WebMCP tools</Badge>
                </div>
                <p className="text-xs leading-relaxed text-muted-foreground">
                  Open the static MCP Page alongside your local AI assistant via{" "}
                  <span className="tabular-tc font-medium text-foreground">
                    ai-proxy
                  </span>{" "}
                  to search transcripts, list speech spikes, seek playback, and
                  trigger remote recording safely.
                </p>
                <div className="flex flex-wrap gap-2 pt-1">
                  <Button
                    size="sm"
                    variant="outline"
                    render={<a href="../mcp.html" />}
                    nativeButton={false}
                  >
                    <ExternalLinkIcon data-icon="inline-start" />
                    Open MCP Page
                  </Button>
                  <Button
                    size="sm"
                    render={
                      <a
                        href={AI_PROXY_DASHBOARD_URL}
                        target="_blank"
                        rel="noreferrer"
                      />
                    }
                    nativeButton={false}
                  >
                    Connect ai-proxy
                  </Button>
                </div>
              </div>

              <div className="flex flex-col gap-1.5">
                <span className="text-xs font-semibold text-foreground">
                  CLI Registration Command
                </span>
                <div className="flex items-center justify-between gap-2 rounded-md border bg-card px-2.5 py-2">
                  <code className="truncate text-[11px] tabular-tc text-foreground">
                    {AI_PROXY_ADD_CMD}
                  </code>
                  <Button
                    size="icon-xs"
                    variant="ghost"
                    onClick={copyCommand}
                    aria-label="Copy ai-proxy add command"
                  >
                    {copiedCmd ? <CheckIcon /> : <CopyIcon />}
                  </Button>
                </div>
              </div>

              <Separator />

              <div className="flex flex-col gap-2">
                <div className="flex items-center justify-between">
                  <h3 className="text-xs font-semibold text-foreground">
                    MCP Activity Feed
                  </h3>
                  <span className="tabular-tc text-xs text-muted-foreground">
                    {mcpLogs.length}
                  </span>
                </div>
                {mcpLogs.length === 0 ? (
                  <p className="text-xs text-muted-foreground">
                    Tool calls from <code className="tabular-tc">mcp.html</code>{" "}
                    appear here live via BroadcastChannel.
                  </p>
                ) : (
                  <div className="flex flex-col gap-1.5">
                    {mcpLogs.map((entry) => (
                      <div
                        key={entry.id}
                        className="flex flex-col gap-0.5 rounded-md border bg-card px-2.5 py-2 text-xs"
                      >
                        <div className="flex items-center justify-between">
                          <span className="tabular-tc font-semibold text-primary">
                            {entry.tool}
                          </span>
                          <span className="tabular-tc text-[11px] text-muted-foreground">
                            {entry.timestamp}
                          </span>
                        </div>
                        <span className="text-muted-foreground">
                          {entry.summary}
                        </span>
                      </div>
                    ))}
                  </div>
                )}
              </div>
            </div>
          </ScrollArea>
        </TabsContent>
      </Tabs>
    </aside>
  )
}
