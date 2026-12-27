export type RecordingSourceKind =
  | "mic"
  | "phone_call"
  | "youtube"
  | "imported_audio"

export type AudioCaptureMode =
  | "standard"
  | "voice_isolation"
  | "spatial_audio"

export type PlaybackEnhancementMode =
  | "original"
  | "voice_focus"
  | "noise_reduction"
  | "spatial_stage"

export interface RecordingLocation {
  latitude: number
  longitude: number
  placeName: string
  locality: string
  administrativeArea?: string | null
  country?: string | null
  capturedAt: string
}

export interface PlaceCluster {
  id: string
  placeName: string
  locality: string
  country?: string | null
  latitude: number
  longitude: number
  sessionIds: string[]
  totalDuration: number
  lastRecordedAt: string
}

export type ActivityKind = "quiet" | "motion" | "speech"

export type VoiceGenderEstimate = "male" | "female" | "neutral"

export interface SpeakerProfile {
  id: string // "A", "B", "C", ...
  personId?: string | null // Cross-recording VoicePerson ID ("person-1", ...)
  displayName: string
  voiceEstimate: VoiceGenderEstimate
  averagePitchHz: number
  speakingSeconds: number
  segmentCount: number
}

export interface VoicePerson {
  id: string
  code: string
  name: string
  voiceEstimate: VoiceGenderEstimate
  meanPitchHz: number
  meanBrightness: number
  sessionIds: string[]
  totalSpeakingSeconds: number
  totalSegments: number
  lastSeenAt: string
}

export interface PersonRecordingMatch {
  id: string
  sessionId: string
  sessionTitle: string
  speakerId: string
  speakingSeconds: number
  firstTimestamp: number
  isPasskeyProtected: boolean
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
  personId?: string | null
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

export type SnoreIntensity = "mild" | "moderate" | "loud"

export interface SnoreEvent {
  id: string
  startTime: number
  endTime: number
  peakDb: number
  lowBandRatio: number
  intensity: SnoreIntensity
}

export type BreathingPauseSeverity = "notice" | "elevated"

export interface BreathingPauseEvent {
  id: string
  startTime: number
  endTime: number
  durationSeconds: number
  followedByRecoveryGasp: boolean
  recoveryPeakDb?: number | null
  severity: BreathingPauseSeverity
}

export interface SleepBreathingSummary {
  snoreEvents: SnoreEvent[]
  breathingPauses: BreathingPauseEvent[]
  totalSnoreSeconds: number
  longestPauseSeconds: number
  pausesPerHour: number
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
  sourceKind?: RecordingSourceKind
  audioCaptureMode?: AudioCaptureMode
  channelCount?: number
  location?: RecordingLocation | null
  sleepReport?: SleepBreathingSummary | null
  youtubeVideoId?: string | null
  youtubeUrl?: string | null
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
  audioCaptureMode?: AudioCaptureMode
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
