export type ActivityKind = "quiet" | "motion" | "speech"

export type VoiceGenderEstimate = "male" | "female" | "neutral"

export interface SpeakerProfile {
  id: string // "A", "B", "C", ...
  displayName: string
  voiceEstimate: VoiceGenderEstimate
  averagePitchHz: number
  speakingSeconds: number
  segmentCount: number
}

export interface ParticipantSummary {
  totalSpeakers: number
  maleCount: number
  femaleCount: number
  neutralCount: number
  conciseLabel: string
}

export interface ActivitySample {
  id: number
  time: number
  rmsDb: number
  peakDb: number
  level: number
  kind: ActivityKind
  speakerId?: string | null
}

export interface TranscriptSegment {
  id: string
  startTime: number
  endTime: number
  text: string
  confidence: number
  speakerId?: string | null
  speakerLabel: string
  voiceEstimate?: VoiceGenderEstimate | null
  pitchHz?: number | null
  kind: ActivityKind
  isBookmarked: boolean
}

export interface BookmarkMarker {
  id: string
  time: number
  note: string
}

export interface ActivitySpike {
  id: string
  startTime: number
  endTime: number
  peakLevel: number
  kind: Exclude<ActivityKind, "quiet">
  label: string
  speakerId?: string | null
}

export interface RecordingSession {
  id: string
  title: string
  createdAt: string
  duration: number
  audioFileName?: string | null
  audioObjectUrl?: string | null
  localeIdentifier: string
  isSample: boolean
  deviceName: string
  isPasskeyProtected?: boolean
  passkeyCredentialId?: string | null
  speakers: SpeakerProfile[]
  activitySamples: ActivitySample[]
  transcript: TranscriptSegment[]
  bookmarks: BookmarkMarker[]
}

export interface RecorderStateSnapshot {
  deviceName: string
  deviceClass: string
  isRecording: boolean
  isPaused: boolean
  isStealthActive: boolean
  elapsed: number
  currentLevel: number
  currentActivity: ActivityKind
  currentSpeakerId?: string | null
  detectedSpeakerCount?: number
  activeSessionId: string | null
  playbackTime: number
  isPlaying: boolean
  livePartialTranscript: string
  localeIdentifier: string
  lanAddress: string
  lanPort: number
  connectedClients: number
}

export type ConnectionMode = "standalone" | "connecting" | "lan" | "error"

export interface McpToolLogEntry {
  id: string
  timestamp: string
  tool: string
  summary: string
  origin: "mcp-page" | "remote-ui"
}
