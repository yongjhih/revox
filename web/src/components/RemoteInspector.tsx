import * as React from "react"
import {
  ActivityIcon,
  BookmarkIcon,
  CheckIcon,
  CopyIcon,
  CpuIcon,
  ExternalLinkIcon,
  EyeOffIcon,
  RadioIcon,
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
import { formatTimecode } from "@/lib/sampleSessions"
import { cn } from "@/lib/utils"
import type {
  ActivitySpike,
  BookmarkMarker,
  ConnectionMode,
  McpToolLogEntry,
} from "@/types/revox"

interface RemoteInspectorProps {
  spikes: ActivitySpike[]
  bookmarks: BookmarkMarker[]
  connectionMode: ConnectionMode
  connectionError: string | null
  deviceName: string
  lanUrl: string
  lanPin: string
  isStealthActive: boolean
  liveLevel: number
  mcpLogs: McpToolLogEntry[]
  onLanUrlChange: (value: string) => void
  onLanPinChange: (value: string) => void
  onConnectLan: () => void
  onDisconnectLan: () => void
  onToggleStealth: (enabled: boolean) => void
  onSeek: (seconds: number) => void
}

const MCP_PAGE_URL = "https://yongjhih.github.io/revox/mcp.html"
const AI_PROXY_ADD_CMD = `npx ai-proxy add ${MCP_PAGE_URL} --name revox`
const AI_PROXY_DASHBOARD_URL = `https://yongjhih.github.io/ai-proxy/dashboard#add-url=${encodeURIComponent(MCP_PAGE_URL)}`

export function RemoteInspector({
  spikes,
  bookmarks,
  connectionMode,
  connectionError,
  deviceName,
  lanUrl,
  lanPin,
  isStealthActive,
  liveLevel,
  mcpLogs,
  onLanUrlChange,
  onLanPinChange,
  onConnectLan,
  onDisconnectLan,
  onToggleStealth,
  onSeek,
}: RemoteInspectorProps) {
  const [copiedCmd, setCopiedCmd] = React.useState(false)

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
        <div className="border-b px-4 py-3">
          <TabsList className="w-full">
            <TabsTrigger value="peaks" className="flex-1">
              <ActivityIcon />
              Peaks
            </TabsTrigger>
            <TabsTrigger value="remote" className="flex-1">
              <RadioIcon />
              Remote
            </TabsTrigger>
            <TabsTrigger value="mcp" className="flex-1">
              <CpuIcon />
              MCP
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
                    Shown in ReVox iOS Remote tab on iPhone, iPad, or iPhone Duo.
                  </FieldDescription>
                </Field>

                <Field>
                  <FieldLabel htmlFor="lan-pin">
                    Optional Pairing PIN
                  </FieldLabel>
                  <Input
                    id="lan-pin"
                    type="password"
                    value={lanPin}
                    onChange={(e) => onLanPinChange(e.target.value)}
                    placeholder="4-digit PIN (if enabled)"
                  />
                </Field>
              </FieldGroup>

              <div className="flex gap-2">
                {connectionMode === "lan" ? (
                  <Button
                    variant="outline"
                    size="sm"
                    className="flex-1"
                    onClick={onDisconnectLan}
                  >
                    Disconnect LAN
                  </Button>
                ) : (
                  <Button
                    size="sm"
                    className="flex-1"
                    onClick={onConnectLan}
                    disabled={connectionMode === "connecting"}
                  >
                    {connectionMode === "connecting"
                      ? "Connecting..."
                      : "Connect iOS Device"}
                  </Button>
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
                  <Badge variant="secondary">7 WebMCP tools</Badge>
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
                    render={<a href="mcp.html" />}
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
