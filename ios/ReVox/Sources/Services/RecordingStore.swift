import Foundation
import UIKit

@MainActor
public final class RecordingStore: ObservableObject {
    public struct SessionTaskProgress: Equatable, Sendable {
        public let label: String
        public let fraction: Double? // nil = indeterminate spinner/bar
        public let detail: String?

        public init(label: String, fraction: Double? = nil, detail: String? = nil) {
            self.label = label
            self.fraction = fraction.map { min(1.0, max(0.0, $0)) }
            self.detail = detail
        }
    }

    public struct ModelDownloadState: Equatable, Sendable {
        public let locale: String
        public let fraction: Double
    }

    @Published public private(set) var sessions: [RecordingSession] = []
    @Published public private(set) var voicePeople: [VoicePerson] = []
    @Published public var selectedSessionId: String?
    @Published public var refiningSessionIds: Set<String> = []
    /// Live per-session progress (YouTube scan progress, SpeechAnalyzer refinement, model download).
    /// Observed by BOTH Recordings List rows and Session Detail View.
    @Published public var sessionProgress: [String: SessionTaskProgress] = [:]
    /// Live Apple SpeechAnalyzer model download progress (locale + 0...1 fraction), nil when idle.
    @Published public var modelDownload: ModelDownloadState? = nil

    private let storageURL: URL
    private let peopleURL: URL

    public init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("ReVox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storageURL = dir.appendingPathComponent("sessions.json")
        self.peopleURL = dir.appendingPathComponent("people.json")
        load()
    }

    public var selectedSession: RecordingSession? {
        if let id = selectedSessionId, let found = sessions.first(where: { $0.id == id }) {
            return found
        }
        return sessions.first
    }

    public func load() {
        let loadedPeople: [VoicePerson]
        if let pData = try? Data(contentsOf: peopleURL),
           let decodedPeople = try? JSONDecoder.revox.decode([VoicePerson].self, from: pData) {
            loadedPeople = decodedPeople
        } else {
            loadedPeople = []
        }

        let rawSessions: [RecordingSession]
        if let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder.revox.decode([RecordingSession].self, from: data),
           !decoded.isEmpty {
            // Upgrade legacy YouTube test sessions (fake copy or emptied by prior cleanup) to authentic
            // official CC when matching a built-in preset video ID, so they behave as already-scanned saved recordings.
            let legacyFakeMarkers = [
                "You can also lock sensitive interview recordings individually with a Passkey before anyone can listen.",
                "Notice how natural pauses between ideas create clear quiet floors",
                "When you scrub across a long keynote or meeting",
                "We also track speaker transitions automatically",
                "今天用這段 YouTube 測試輸入來驗證 ReVox",
                "YouTube test input loaded ("
            ]
            rawSessions = decoded.map { raw in
                var session = raw
                if session.title.hasPrefix("Recording ") {
                    let stripped = String(session.title.dropFirst("Recording ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !stripped.isEmpty {
                        session.title = stripped
                    }
                }
                guard session.sourceKind == .youtube else { return session }
                let hasFakeCopy = session.transcript.contains { seg in
                    legacyFakeMarkers.contains { seg.text.contains($0) }
                }
                // Only auto-upgrade legacy FAKE demo copy (never overwrite a session the user explicitly cleared for re-scan!)
                guard hasFakeCopy else { return session }

                if let vid = session.youtubeVideoId,
                   let matchingPreset = YouTubeInputImporter.presets.first(where: {
                       YouTubeInputImporter.parseURL($0.url)?.videoId == vid
                   }) {
                    let rebuilt = YouTubeInputImporter.buildSession(
                        parsed: ParsedYouTubeURL(videoId: vid),
                        title: matchingPreset.title,
                        channelName: matchingPreset.channel,
                        durationSeconds: matchingPreset.duration,
                        transcriptText: matchingPreset.sampleTranscript,
                        isPasskeyProtected: session.isPasskeyProtected
                    )
                    var upgraded = session
                    upgraded.title = matchingPreset.title
                    upgraded.duration = rebuilt.duration
                    upgraded.localeIdentifier = "en-US"
                    upgraded.speakers = rebuilt.speakers
                    upgraded.activitySamples = rebuilt.activitySamples
                    upgraded.transcript = rebuilt.transcript
                    return upgraded
                }

                var cleaned = session
                cleaned.transcript = []
                cleaned.speakers = []
                return cleaned
            }
        } else {
            rawSessions = Self.makeSampleSessions()
        }

        let reconciled = VoicePersonRegistry.reconcile(sessions: rawSessions, existingPeople: loadedPeople)
        sessions = reconciled.sessions
        voicePeople = reconciled.people
        persist()

        if selectedSessionId == nil {
            selectedSessionId = sessions.first?.id
        }
    }

    public func add(_ session: RecordingSession) {
        var next = sessions
        next.insert(session, at: 0)
        let reconciled = VoicePersonRegistry.reconcile(sessions: next, existingPeople: voicePeople)
        sessions = reconciled.sessions
        voicePeople = reconciled.people
        selectedSessionId = session.id
        persist()
    }

    public func clearTranscriptForRescan(sessionId: String) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        sessions[idx].transcript = []
        sessions[idx].speakers = []
        clearProgress(sessionId: sessionId)
        let reconciled = VoicePersonRegistry.reconcile(sessions: sessions, existingPeople: voicePeople)
        sessions = reconciled.sessions
        voicePeople = reconciled.people
        persist()
    }

    public func delete(id: String) {
        if let removed = sessions.first(where: { $0.id == id }),
           let audioName = removed.audioFileName {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let audioURL = base.appendingPathComponent("ReVox/audio", isDirectory: true).appendingPathComponent(audioName)
            try? FileManager.default.removeItem(at: audioURL)
        }
        let remaining = sessions.filter { $0.id != id }
        clearProgress(sessionId: id)
        refiningSessionIds.remove(id)
        let reconciled = VoicePersonRegistry.reconcile(sessions: remaining, existingPeople: voicePeople)
        sessions = reconciled.sessions
        voicePeople = reconciled.people
        if selectedSessionId == id {
            selectedSessionId = sessions.first?.id
        }
        persist()
    }

    public static func avatarsDirectoryURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("ReVox/avatars", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func avatarImageURL(fileName: String) -> URL {
        avatarsDirectoryURL().appendingPathComponent(fileName)
    }

    /// Downscales picked photo to a crisp 256×256 square JPEG and stores it under `ReVox/avatars/`.
    public func saveAvatarImageData(_ data: Data) -> String? {
        guard let rawImage = UIImage(data: data) else { return nil }
        let side = min(rawImage.size.width, rawImage.size.height)
        let targetSize = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let square = renderer.image { _ in
            let scale = 256.0 / max(1.0, side)
            let drawW = rawImage.size.width * scale
            let drawH = rawImage.size.height * scale
            let dx = (256.0 - drawW) / 2.0
            let dy = (256.0 - drawH) / 2.0
            rawImage.draw(in: CGRect(x: dx, y: dy, width: drawW, height: drawH))
        }
        guard let jpeg = square.jpegData(compressionQuality: 0.84) else { return nil }
        let fileName = "avatar-\(UUID().uuidString).jpg"
        let outURL = Self.avatarImageURL(fileName: fileName)
        do {
            try jpeg.write(to: outURL, options: [.atomic])
            return fileName
        } catch {
            return nil
        }
    }

    public func renamePerson(personId: String, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = voicePeople.firstIndex(where: { $0.id == personId }) else { return }
        voicePeople[idx].name = trimmed
        let reconciled = VoicePersonRegistry.reconcile(sessions: sessions, existingPeople: voicePeople)
        sessions = reconciled.sessions
        voicePeople = reconciled.people
        persist()
    }

    /// Updates a cross-recording VoicePerson's display name, voice estimate, habitual languages, and avatar,
    /// immediately syncing across every linked recording session and transcript segment.
    public func updatePersonProfile(
        personId: String,
        name: String,
        voiceEstimate: VoiceGenderEstimate? = nil,
        avatarSymbol: String? = nil,
        avatarImageFileName: String? = nil,
        preferredLocales: [String]? = nil,
        clearPhoto: Bool = false
    ) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idx = voicePeople.firstIndex(where: { $0.id == personId }) else { return }
        if !trimmed.isEmpty {
            voicePeople[idx].name = trimmed
        }
        if let voiceEstimate {
            voicePeople[idx].voiceEstimate = voiceEstimate
        }
        voicePeople[idx].avatarSymbol = avatarSymbol
        if let preferredLocales {
            voicePeople[idx].preferredLocales = preferredLocales.isEmpty ? nil : preferredLocales
        }
        if clearPhoto {
            if let old = voicePeople[idx].avatarImageFileName {
                try? FileManager.default.removeItem(at: Self.avatarImageURL(fileName: old))
            }
            voicePeople[idx].avatarImageFileName = nil
        } else if let avatarImageFileName {
            voicePeople[idx].avatarImageFileName = avatarImageFileName
        }

        let updatedPerson = voicePeople[idx]
        for sIdx in sessions.indices {
            for pIdx in sessions[sIdx].speakers.indices where sessions[sIdx].speakers[pIdx].personId == personId {
                sessions[sIdx].speakers[pIdx].displayName = updatedPerson.name
                sessions[sIdx].speakers[pIdx].voiceEstimate = updatedPerson.voiceEstimate
                sessions[sIdx].speakers[pIdx].avatarSymbol = updatedPerson.avatarSymbol
                sessions[sIdx].speakers[pIdx].avatarImageFileName = updatedPerson.avatarImageFileName
                sessions[sIdx].speakers[pIdx].preferredLocales = updatedPerson.habitualLocales.isEmpty ? nil : updatedPerson.habitualLocales
            }
            for tIdx in sessions[sIdx].transcript.indices where sessions[sIdx].transcript[tIdx].personId == personId {
                sessions[sIdx].transcript[tIdx].speakerLabel = updatedPerson.name
                sessions[sIdx].transcript[tIdx].voiceEstimate = updatedPerson.voiceEstimate
            }
        }
        let reconciled = VoicePersonRegistry.reconcile(sessions: sessions, existingPeople: voicePeople)
        sessions = reconciled.sessions
        voicePeople = reconciled.people
        persist()
    }

    /// Updates a speaker's name, voice estimate, habitual languages, and avatar inside a recording
    /// AND propagates to its linked cross-recording person.
    public func updateSpeakerProfile(
        sessionId: String,
        speakerId: String,
        name: String,
        voiceEstimate: VoiceGenderEstimate,
        avatarSymbol: String?,
        avatarImageFileName: String?,
        preferredLocales: [String]? = nil,
        clearPhoto: Bool = false
    ) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sIdx = sessions.firstIndex(where: { $0.id == sessionId }),
              let pIdx = sessions[sIdx].speakers.firstIndex(where: { $0.id == speakerId }) else { return }

        let finalName = trimmed.isEmpty ? sessions[sIdx].speakers[pIdx].displayName : trimmed
        sessions[sIdx].speakers[pIdx].displayName = finalName
        sessions[sIdx].speakers[pIdx].voiceEstimate = voiceEstimate
        sessions[sIdx].speakers[pIdx].avatarSymbol = avatarSymbol
        if let preferredLocales {
            sessions[sIdx].speakers[pIdx].preferredLocales = preferredLocales.isEmpty ? nil : preferredLocales
        }
        if clearPhoto {
            sessions[sIdx].speakers[pIdx].avatarImageFileName = nil
        } else if let avatarImageFileName {
            sessions[sIdx].speakers[pIdx].avatarImageFileName = avatarImageFileName
        }

        for tIdx in sessions[sIdx].transcript.indices where sessions[sIdx].transcript[tIdx].speakerId == speakerId {
            sessions[sIdx].transcript[tIdx].speakerLabel = finalName
            sessions[sIdx].transcript[tIdx].voiceEstimate = voiceEstimate
        }

        if let pid = sessions[sIdx].speakers[pIdx].personId,
           voicePeople.contains(where: { $0.id == pid }) {
            updatePersonProfile(
                personId: pid,
                name: finalName,
                voiceEstimate: voiceEstimate,
                avatarSymbol: avatarSymbol,
                avatarImageFileName: sessions[sIdx].speakers[pIdx].avatarImageFileName,
                preferredLocales: preferredLocales,
                clearPhoto: clearPhoto
            )
            return
        }

        let reconciled = VoicePersonRegistry.reconcile(sessions: sessions, existingPeople: voicePeople)
        sessions = reconciled.sessions
        voicePeople = reconciled.people
        persist()
    }

    public func rename(id: String, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[idx].title = trimmed
        persist()
    }

    public var places: [PlaceCluster] {
        PlaceRegistry.clusterPlaces(from: sessions)
    }

    public func updateLocation(sessionId: String, location: RecordingLocation?) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        sessions[idx].location = location
        persist()
    }

    public func setProgress(sessionId: String, label: String, fraction: Double? = nil, detail: String? = nil) {
        sessionProgress[sessionId] = SessionTaskProgress(label: label, fraction: fraction, detail: detail)
    }

    public func clearProgress(sessionId: String) {
        sessionProgress.removeValue(forKey: sessionId)
    }

    /// Computes how much of a session's timeline (0...1) already has scanned/transcribed coverage.
    public static func scannedCoverageFraction(for session: RecordingSession) -> Double {
        guard !session.transcript.isEmpty, session.duration > 0 else { return 0 }
        let sorted = session.transcript
            .map { max(0, $0.startTime)...max(max(0, $0.startTime) + 0.5, $0.endTime) }
            .sorted { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<Double>] = [sorted[0]]
        for r in sorted.dropFirst() {
            let last = merged[merged.count - 1]
            if r.lowerBound <= last.upperBound + 4.0 {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, r.upperBound)
            } else {
                merged.append(r)
            }
        }
        let covered = merged.reduce(0.0) { $0 + ($1.upperBound - $1.lowerBound) }
        return min(1.0, max(0.0, covered / max(1.0, session.duration)))
    }

    public func replaceTranscript(sessionId: String, segments: [TranscriptSegment], localeIdentifier: String) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        sessions[idx].transcript = segments
        sessions[idx].localeIdentifier = localeIdentifier
        persist()
    }

    /// Merges newly scanned/refined transcript segments for `[replaceStart, replaceEnd]` into the session
    /// without erasing previously scanned ranges at other timestamps (supports seek-first incremental scanning).
    public func mergeTranscriptRange(
        sessionId: String,
        audioFileName: String? = nil,
        duration: Double? = nil,
        localeIdentifier: String,
        speakers: [SpeakerProfile] = [],
        newSamples: [ActivitySample] = [],
        newSegments: [TranscriptSegment],
        replaceStart: Double,
        replaceEnd: Double
    ) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        if let audioFileName {
            sessions[idx].audioFileName = audioFileName
        }
        if let duration {
            sessions[idx].duration = max(sessions[idx].duration, duration)
        }
        sessions[idx].localeIdentifier = localeIdentifier

        // Preserve existing segments outside the newly scanned window
        let kept = sessions[idx].transcript.filter { seg in
            seg.endTime < replaceStart - 0.4 || seg.startTime > replaceEnd + 0.4
        }
        sessions[idx].transcript = (kept + newSegments).sorted { $0.startTime < $1.startTime }

        if !speakers.isEmpty && sessions[idx].speakers.isEmpty {
            sessions[idx].speakers = speakers
        }
        if !newSamples.isEmpty {
            let keptSamples = sessions[idx].activitySamples.filter { s in
                s.time < replaceStart - 0.3 || s.time > replaceEnd + 0.3
            }
            let merged = (keptSamples + newSamples).sorted { $0.time < $1.time }
            sessions[idx].activitySamples = merged.enumerated().map { i, s in
                ActivitySample(id: i, time: s.time, rmsDb: s.rmsDb, peakDb: s.peakDb, level: s.level, kind: s.kind, speakerId: s.speakerId)
            }
        }

        let reconciled = VoicePersonRegistry.reconcile(sessions: sessions, existingPeople: voicePeople)
        sessions = reconciled.sessions
        voicePeople = reconciled.people
        persist()
    }

    public func updateYouTubeCapture(
        sessionId: String,
        audioFileName: String?,
        duration: Double,
        localeIdentifier: String,
        speakers: [SpeakerProfile],
        activitySamples: [ActivitySample],
        transcript: [TranscriptSegment]
    ) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        if let audioFileName {
            sessions[idx].audioFileName = audioFileName
        }
        sessions[idx].duration = max(sessions[idx].duration, duration)
        sessions[idx].localeIdentifier = localeIdentifier
        if !speakers.isEmpty {
            sessions[idx].speakers = speakers
        }
        if !activitySamples.isEmpty {
            sessions[idx].activitySamples = activitySamples
        }
        sessions[idx].transcript = transcript
        let reconciled = VoicePersonRegistry.reconcile(sessions: sessions, existingPeople: voicePeople)
        sessions = reconciled.sessions
        voicePeople = reconciled.people
        persist()
    }

    public func updateSleepReport(sessionId: String, report: SleepBreathingSummary?) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        sessions[idx].sleepReport = report
        persist()
    }

    public func setPasskeyProtection(sessionId: String, enabled: Bool) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        sessions[idx].isPasskeyProtected = enabled
        persist()
    }

    public func updateSegment(
        sessionId: String,
        segmentId: String,
        text: String? = nil,
        localeIdentifier: String? = nil
    ) {
        guard let sIdx = sessions.firstIndex(where: { $0.id == sessionId }),
              let tIdx = sessions[sIdx].transcript.firstIndex(where: { $0.id == segmentId }) else { return }
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sessions[sIdx].transcript[tIdx].text = text
        }
        if let localeIdentifier {
            sessions[sIdx].transcript[tIdx].localeIdentifier = localeIdentifier
        }
        persist()
    }

    /// Reassigns a single transcript segment to an existing speaker, cross-recording person, or new speaker.
    public func reassignSegmentSpeaker(
        sessionId: String,
        segmentId: String,
        speakerId: String,
        displayName: String,
        personId: String? = nil,
        voiceEstimate: VoiceGenderEstimate = .neutral,
        pitchHz: Double? = nil,
        avatarSymbol: String? = nil,
        avatarImageFileName: String? = nil
    ) {
        reassignSegmentsSpeaker(
            sessionId: sessionId,
            segmentIds: [segmentId],
            speakerId: speakerId,
            displayName: displayName,
            personId: personId,
            voiceEstimate: voiceEstimate,
            pitchHz: pitchHz,
            avatarSymbol: avatarSymbol,
            avatarImageFileName: avatarImageFileName
        )
    }

    /// Batch-reassigns one or multiple transcript segments to an existing speaker, cross-recording person, or brand-new speaker,
    /// recalculating per-speaker speaking durations/counts and reconciling cross-recording voice profiles atomically.
    public func reassignSegmentsSpeaker(
        sessionId: String,
        segmentIds: Set<String>,
        speakerId: String,
        displayName: String,
        personId: String? = nil,
        voiceEstimate: VoiceGenderEstimate = .neutral,
        pitchHz: Double? = nil,
        avatarSymbol: String? = nil,
        avatarImageFileName: String? = nil
    ) {
        guard !segmentIds.isEmpty,
              let sIdx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }

        var matchedAny = false
        for tIdx in sessions[sIdx].transcript.indices where segmentIds.contains(sessions[sIdx].transcript[tIdx].id) {
            matchedAny = true
            // Preserve the original auto-detected speaker before the first manual override so it can be restored anytime
            if sessions[sIdx].transcript[tIdx].originalSpeakerId == nil,
               let prevId = sessions[sIdx].transcript[tIdx].speakerId,
               prevId != speakerId {
                sessions[sIdx].transcript[tIdx].originalSpeakerId = prevId
                sessions[sIdx].transcript[tIdx].originalSpeakerLabel = sessions[sIdx].transcript[tIdx].speakerLabel
                sessions[sIdx].transcript[tIdx].originalPersonId = sessions[sIdx].transcript[tIdx].personId
                sessions[sIdx].transcript[tIdx].originalVoiceEstimate = sessions[sIdx].transcript[tIdx].voiceEstimate
            } else if sessions[sIdx].transcript[tIdx].originalSpeakerId == speakerId {
                sessions[sIdx].transcript[tIdx].originalSpeakerId = nil
                sessions[sIdx].transcript[tIdx].originalSpeakerLabel = nil
                sessions[sIdx].transcript[tIdx].originalPersonId = nil
                sessions[sIdx].transcript[tIdx].originalVoiceEstimate = nil
            }
            sessions[sIdx].transcript[tIdx].speakerId = speakerId
            sessions[sIdx].transcript[tIdx].speakerLabel = displayName
            sessions[sIdx].transcript[tIdx].personId = personId
            sessions[sIdx].transcript[tIdx].voiceEstimate = voiceEstimate
            if let pitchHz {
                sessions[sIdx].transcript[tIdx].pitchHz = pitchHz
            }
        }
        guard matchedAny else { return }

        // Resolve inherited avatar from linked VoicePerson if not explicitly provided
        let linkedPerson = personId.flatMap { pid in voicePeople.first(where: { $0.id == pid }) }
        let resolvedSymbol = avatarSymbol ?? linkedPerson?.avatarSymbol
        let resolvedImage = avatarImageFileName ?? linkedPerson?.avatarImageFileName

        if !sessions[sIdx].speakers.contains(where: { $0.id == speakerId }) {
            let defaultPitch: Double = pitchHz ?? (voiceEstimate == .male ? 125 : (voiceEstimate == .female ? 215 : 170))
            sessions[sIdx].speakers.append(SpeakerProfile(
                id: speakerId,
                personId: personId,
                displayName: displayName,
                voiceEstimate: voiceEstimate,
                averagePitchHz: defaultPitch,
                speakingSeconds: 0,
                segmentCount: 0,
                avatarSymbol: resolvedSymbol,
                avatarImageFileName: resolvedImage
            ))
        } else if let pIdx = sessions[sIdx].speakers.firstIndex(where: { $0.id == speakerId }) {
            sessions[sIdx].speakers[pIdx].displayName = displayName
            if let personId { sessions[sIdx].speakers[pIdx].personId = personId }
            if let resolvedSymbol, sessions[sIdx].speakers[pIdx].avatarSymbol == nil {
                sessions[sIdx].speakers[pIdx].avatarSymbol = resolvedSymbol
            }
            if let resolvedImage, sessions[sIdx].speakers[pIdx].avatarImageFileName == nil {
                sessions[sIdx].speakers[pIdx].avatarImageFileName = resolvedImage
            }
        }

        recomputeSpeakersAndReconcile(sessionIndex: sIdx)
    }

    /// Restores one or multiple transcript segments back to their original auto-detected speaker.
    public func restoreSegmentsOriginalSpeaker(sessionId: String, segmentIds: Set<String>) {
        guard !segmentIds.isEmpty,
              let sIdx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        var restoredAny = false
        for tIdx in sessions[sIdx].transcript.indices where segmentIds.contains(sessions[sIdx].transcript[tIdx].id) {
            guard let origId = sessions[sIdx].transcript[tIdx].originalSpeakerId else { continue }
            restoredAny = true
            let origLabel = sessions[sIdx].transcript[tIdx].originalSpeakerLabel ?? "Speaker \(origId)"
            let origPersonId = sessions[sIdx].transcript[tIdx].originalPersonId
            let origVoice = sessions[sIdx].transcript[tIdx].originalVoiceEstimate ?? .neutral

            sessions[sIdx].transcript[tIdx].speakerId = origId
            sessions[sIdx].transcript[tIdx].speakerLabel = origLabel
            sessions[sIdx].transcript[tIdx].personId = origPersonId
            sessions[sIdx].transcript[tIdx].voiceEstimate = origVoice
            sessions[sIdx].transcript[tIdx].originalSpeakerId = nil
            sessions[sIdx].transcript[tIdx].originalSpeakerLabel = nil
            sessions[sIdx].transcript[tIdx].originalPersonId = nil
            sessions[sIdx].transcript[tIdx].originalVoiceEstimate = nil

            if !sessions[sIdx].speakers.contains(where: { $0.id == origId }) {
                let defaultPitch: Double = origVoice == .male ? 125 : (origVoice == .female ? 215 : 170)
                sessions[sIdx].speakers.append(SpeakerProfile(
                    id: origId,
                    personId: origPersonId,
                    displayName: origLabel,
                    voiceEstimate: origVoice,
                    averagePitchHz: defaultPitch,
                    speakingSeconds: 0,
                    segmentCount: 0
                ))
            }
        }
        guard restoredAny else { return }
        recomputeSpeakersAndReconcile(sessionIndex: sIdx)
    }

    private func recomputeSpeakersAndReconcile(sessionIndex sIdx: Int) {
        for pIdx in sessions[sIdx].speakers.indices {
            let sid = sessions[sIdx].speakers[pIdx].id
            let matching = sessions[sIdx].transcript.filter { $0.speakerId == sid }
            sessions[sIdx].speakers[pIdx].segmentCount = matching.count
            sessions[sIdx].speakers[pIdx].speakingSeconds = matching.reduce(0.0) { $0 + max(0.5, $1.endTime - $1.startTime) }
        }
        sessions[sIdx].speakers.sort { $0.id < $1.id }

        let reconciled = VoicePersonRegistry.reconcile(sessions: sessions, existingPeople: voicePeople)
        sessions = reconciled.sessions
        voicePeople = reconciled.people
        persist()
    }

    public static func nextSpeakerLetter(for session: RecordingSession) -> String {
        let existing = Set(session.speakers.map(\.id))
        for scalar in "ABCDEFGHIJKLMNOPQRSTUVWXYZ" {
            let letter = String(scalar)
            if !existing.contains(letter) { return letter }
        }
        return "S\(session.speakers.count + 1)"
    }

    public func renameSpeaker(sessionId: String, speakerId: String, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let sIdx = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        if let pIdx = sessions[sIdx].speakers.firstIndex(where: { $0.id == speakerId }) {
            sessions[sIdx].speakers[pIdx].displayName = trimmed
        }
        for tIdx in sessions[sIdx].transcript.indices where sessions[sIdx].transcript[tIdx].speakerId == speakerId {
            sessions[sIdx].transcript[tIdx].speakerLabel = trimmed
        }
        persist()
    }

    public func addBookmark(sessionId: String, time: Double, note: String) -> BookmarkMarker? {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return nil }
        let marker = BookmarkMarker(time: max(0, time), note: note)
        sessions[idx].bookmarks.append(marker)
        persist()
        return marker
    }

    public func toggleSegmentBookmark(sessionId: String, segmentId: String) {
        guard let sIdx = sessions.firstIndex(where: { $0.id == sessionId }),
              let tIdx = sessions[sIdx].transcript.firstIndex(where: { $0.id == segmentId }) else { return }
        sessions[sIdx].transcript[tIdx].isBookmarked.toggle()
        persist()
    }

    public func searchTranscripts(query: String, excludeLocked: Bool = false) -> [(session: RecordingSession, segment: TranscriptSegment)] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var results: [(RecordingSession, TranscriptSegment)] = []
        for session in sessions {
            if excludeLocked && session.isPasskeyProtected { continue }
            for seg in session.transcript {
                if q.isEmpty || seg.text.lowercased().contains(q) || seg.speakerLabel.lowercased().contains(q) {
                    results.append((session, seg))
                }
            }
        }
        return results
    }

    public func exportMarkdown(for session: RecordingSession) -> String {
        var lines: [String] = [
            "# \(session.title)",
            "",
            "- Device: \(session.deviceName)",
            "- Audio Mode: \(session.audioCaptureMode.title) (\(session.channelCount)ch)",
            "- Duration: \(TimecodeFormatter.format(session.duration, showTenths: true))",
            "- Participants: \(session.participantSummary.conciseLabel)",
            "- Speech activity: \(Int(session.speechRatio * 100))%"
        ]
        if let loc = session.location {
            lines.append("- Location: \(loc.shortDisplayName) (\(String(format: "%.4f, %.4f", loc.latitude, loc.longitude)))")
        }
        lines.append("")
        lines.append("## Speakers")
        lines.append("")
        for spk in session.speakers {
            lines.append("- **\(spk.displayName)** (\(spk.id) · \(spk.voiceEstimate.shortLabel) · ~\(Int(spk.averagePitchHz)) Hz · \(Int(spk.speakingSeconds))s)")
        }
        lines.append("")
        lines.append("## Transcript")
        lines.append("")
        for seg in session.transcript {
            let tag = seg.speakerId.map { "[\($0)] " } ?? ""
            lines.append("- **\(TimecodeFormatter.format(seg.startTime, showTenths: true))** \(tag)(\(seg.speakerLabel)): \(seg.text)")
        }
        return lines.joined(separator: "\n")
    }

    private func persist() {
        if let data = try? JSONEncoder.revox.encode(sessions) {
            try? data.write(to: storageURL, options: .atomic)
        }
        if let pData = try? JSONEncoder.revox.encode(voicePeople) {
            try? pData.write(to: peopleURL, options: .atomic)
        }
    }

    // MARK: - Sample Sessions (Clearly labeled as Sample)

    private static func buildEnvelope(
        duration: Double,
        bucketCount: Int,
        spans: [(start: Double, end: Double, kind: ActivityKind, energy: Double, speakerId: String?)],
        seed: Double
    ) -> [ActivitySample] {
        (0..<bucketCount).map { i in
            let t = (Double(i) / Double(bucketCount)) * duration
            let wave = abs(sin(Double(i) * 1.37 + seed) * cos(Double(i) * 0.53 + seed))
            if let match = spans.first(where: { t >= $0.start && t <= $0.end }) {
                let level = min(0.98, max(0.32, match.energy * (0.72 + wave * 0.34)))
                let rmsDb = -58 + level * 46
                return ActivitySample(id: i, time: t, rmsDb: rmsDb, peakDb: rmsDb + 4.5, level: level, kind: match.kind, speakerId: match.speakerId)
            } else {
                let level = 0.06 + wave * 0.09
                let rmsDb = -58 + level * 22
                return ActivitySample(id: i, time: t, rmsDb: rmsDb, peakDb: rmsDb + 2.0, level: level, kind: .quiet, speakerId: nil)
            }
        }
    }

    private static func makeSampleSessions() -> [RecordingSession] {
        let deviceLabel = UIDevice.current.name
        return [
            RecordingSession(
                id: "sample-arch-review",
                title: "Q4 Architecture Review (Sample)",
                createdAt: Date().addingTimeInterval(-3600 * 3),
                duration: 210,
                localeIdentifier: "zh-TW",
                isSample: true,
                deviceName: "\(deviceLabel) (Sample)",
                audioCaptureMode: .voiceIsolation,
                channelCount: 1,
                location: RecordingLocation(
                    latitude: 25.0339,
                    longitude: 121.5645,
                    placeName: "Xinyi District Office",
                    locality: "Taipei",
                    administrativeArea: "Taipei City",
                    country: "Taiwan",
                    capturedAt: Date().addingTimeInterval(-3600 * 3)
                ),
                isPasskeyProtected: false,
                speakers: [
                    SpeakerProfile(id: "A", displayName: "Speaker A", voiceEstimate: .male, averagePitchHz: 122, speakingSeconds: 61, segmentCount: 2),
                    SpeakerProfile(id: "B", displayName: "Speaker B", voiceEstimate: .female, averagePitchHz: 214, speakingSeconds: 35, segmentCount: 1),
                    SpeakerProfile(id: "C", displayName: "Speaker C", voiceEstimate: .male, averagePitchHz: 141, speakingSeconds: 26, segmentCount: 1)
                ],
                activitySamples: buildEnvelope(
                    duration: 210,
                    bucketCount: 140,
                    spans: [
                        (10, 36, .speech, 0.84, "A"),
                        (44, 52, .ambientMotion, 0.48, nil),
                        (58, 94, .speech, 0.91, "B"),
                        (109, 118, .ambientMotion, 0.52, nil),
                        (122, 158, .speech, 0.87, "A"),
                        (171, 198, .speech, 0.78, "C")
                    ],
                    seed: 1.2
                ),
                transcript: [
                    TranscriptSegment(
                        id: "seg-1",
                        startTime: 10.4,
                        endTime: 35.8,
                        text: "今天先確認 ReVox 在 iPhone Duo 折疊展開與 iPad 分割視窗下的版面切換，錄音過程中預設啟動全黑暗屏模式，避免會議桌上螢幕發光干擾。",
                        confidence: 0.96,
                        speakerId: "A",
                        speakerLabel: "Speaker A",
                        voiceEstimate: .male,
                        pitchHz: 122,
                        kind: .speech
                    ),
                    TranscriptSegment(
                        id: "seg-2",
                        startTime: 44.2,
                        endTime: 51.6,
                        text: "[Ambient movement — conference room door & notebook pages turning before Q&A]",
                        confidence: 0.82,
                        speakerId: nil,
                        speakerLabel: "Room Sensor",
                        voiceEstimate: nil,
                        pitchHz: nil,
                        kind: .ambientMotion
                    ),
                    TranscriptSegment(
                        id: "seg-3",
                        startTime: 58.0,
                        endTime: 93.4,
                        text: "On the timeline, we separate active speech bursts in vermilion from non-speech ambient spikes in amber, and cluster voices into Speaker A, B, and C with pitch-based gender estimates.",
                        confidence: 0.95,
                        speakerId: "B",
                        speakerLabel: "Speaker B",
                        voiceEstimate: .female,
                        pitchHz: 214,
                        kind: .speech,
                        isBookmarked: true
                    ),
                    TranscriptSegment(
                        id: "seg-4",
                        startTime: 122.1,
                        endTime: 157.5,
                        text: "遠端控制透過區域網路 Bonjour 橋接靜態 GitHub Pages Webapp，同時在 mcp.html 註冊 WebMCP 工具，讓本機 AI 助手透過 ai-proxy 查詢逐字稿並跳轉至關鍵時間點。",
                        confidence: 0.94,
                        speakerId: "A",
                        speakerLabel: "Speaker A",
                        voiceEstimate: .male,
                        pitchHz: 124,
                        kind: .speech,
                        isBookmarked: true
                    ),
                    TranscriptSegment(
                        id: "seg-5",
                        startTime: 171.2,
                        endTime: 197.4,
                        text: "Sensitive recordings can be locked individually with a Passkey so tapping to listen requires Face ID, Touch ID, or a WebAuthn passkey first.",
                        confidence: 0.97,
                        speakerId: "C",
                        speakerLabel: "Speaker C",
                        voiceEstimate: .male,
                        pitchHz: 141,
                        kind: .speech
                    )
                ],
                bookmarks: [
                    BookmarkMarker(id: "bm-1", time: 58.0, note: "Speaker diarization + timeline spec"),
                    BookmarkMarker(id: "bm-2", time: 171.2, note: "Per-recording Passkey authorization")
                ]
            ),
            RecordingSession(
                id: "sample-field-taipei",
                title: "Field Interview — Taipei (Sample)",
                createdAt: Date().addingTimeInterval(-3600 * 18),
                duration: 185,
                localeIdentifier: "zh-TW",
                isSample: true,
                deviceName: "iPhone 18 Pro (Sample)",
                audioCaptureMode: .voiceIsolation,
                channelCount: 1,
                location: RecordingLocation(
                    latitude: 25.0329,
                    longitude: 121.5297,
                    placeName: "Yongkang Cafe",
                    locality: "Da'an, Taipei",
                    administrativeArea: "Taipei City",
                    country: "Taiwan",
                    capturedAt: Date().addingTimeInterval(-3600 * 18)
                ),
                isPasskeyProtected: true,
                speakers: [
                    SpeakerProfile(id: "A", displayName: "Speaker A", voiceEstimate: .female, averagePitchHz: 224, speakingSeconds: 65, segmentCount: 2),
                    SpeakerProfile(id: "B", displayName: "Speaker B", voiceEstimate: .male, averagePitchHz: 129, speakingSeconds: 39, segmentCount: 1)
                ],
                activitySamples: buildEnvelope(
                    duration: 185,
                    bucketCount: 140,
                    spans: [
                        (8, 42, .speech, 0.79, "A"),
                        (56, 64, .ambientMotion, 0.56, nil),
                        (78, 118, .speech, 0.89, "B"),
                        (136, 168, .speech, 0.82, "A")
                    ],
                    seed: 2.7
                ),
                transcript: [
                    TranscriptSegment(
                        id: "f-1",
                        startTime: 8.2,
                        endTime: 41.5,
                        text: "在咖啡廳訪談時，手機放在桌上完全暗屏加上長按解鎖非常關鍵，而且這份訪談涉及受訪者隱私，設成 Passkey 上鎖後點開聆聽前會先驗證。",
                        confidence: 0.95,
                        speakerId: "A",
                        speakerLabel: "Speaker A",
                        voiceEstimate: .female,
                        pitchHz: 224,
                        kind: .speech,
                        isBookmarked: true
                    ),
                    TranscriptSegment(
                        id: "f-2",
                        startTime: 56.0,
                        endTime: 63.8,
                        text: "[Ambient movement — espresso steam & cup placed on wooden table]",
                        confidence: 0.81,
                        speakerId: nil,
                        speakerLabel: "Room Sensor",
                        kind: .ambientMotion
                    ),
                    TranscriptSegment(
                        id: "f-3",
                        startTime: 78.4,
                        endTime: 117.2,
                        text: "事後整理逐字稿時，我會先看總共幾個人發言，再篩選 Speaker A 或 Speaker B 直接跳到關鍵段落聆聽。",
                        confidence: 0.94,
                        speakerId: "B",
                        speakerLabel: "Speaker B",
                        voiceEstimate: .male,
                        pitchHz: 129,
                        kind: .speech
                    )
                ],
                bookmarks: [
                    BookmarkMarker(id: "bm-f1", time: 8.2, note: "Passkey & stealth interview feedback")
                ]
            ),
            RecordingSession(
                id: "sample-night-check",
                title: "Acoustic Room Check (Sample)",
                createdAt: Date().addingTimeInterval(-3600 * 34),
                duration: 150,
                localeIdentifier: "en-US",
                isSample: true,
                deviceName: "iPad Pro (Sample)",
                audioCaptureMode: .spatialAudio,
                channelCount: 2,
                location: RecordingLocation(
                    latitude: 25.0341,
                    longitude: 121.5642,
                    placeName: "Xinyi District Office",
                    locality: "Taipei",
                    administrativeArea: "Taipei City",
                    country: "Taiwan",
                    capturedAt: Date().addingTimeInterval(-3600 * 34)
                ),
                sleepReport: SleepBreathingSummary(
                    snoreEvents: [
                        SnoreEvent(id: "sn-1", startTime: 18.0, endTime: 19.6, peakDb: -21.0, lowBandRatio: 0.72, intensity: .moderate),
                        SnoreEvent(id: "sn-2", startTime: 23.0, endTime: 24.8, peakDb: -18.5, lowBandRatio: 0.75, intensity: .moderate),
                        SnoreEvent(id: "sn-3", startTime: 39.2, endTime: 41.0, peakDb: -11.4, lowBandRatio: 0.79, intensity: .loud)
                    ],
                    breathingPauses: [
                        BreathingPauseEvent(
                            id: "bp-1",
                            startTime: 24.8,
                            endTime: 39.2,
                            durationSeconds: 14.4,
                            followedByRecoveryGasp: true,
                            recoveryPeakDb: -11.4,
                            severity: .elevated
                        )
                    ],
                    totalSnoreSeconds: 5.2,
                    longestPauseSeconds: 14.4,
                    pausesPerHour: 24.0
                ),
                isPasskeyProtected: false,
                speakers: [
                    SpeakerProfile(id: "A", displayName: "Speaker A", voiceEstimate: .neutral, averagePitchHz: 174, speakingSeconds: 20, segmentCount: 1)
                ],
                activitySamples: buildEnvelope(
                    duration: 150,
                    bucketCount: 140,
                    spans: [
                        (18, 27, .ambientMotion, 0.58, nil),
                        (64, 76, .ambientMotion, 0.64, nil),
                        (94, 114, .speech, 0.77, "A"),
                        (131, 139, .ambientMotion, 0.49, nil)
                    ],
                    seed: 4.4
                ),
                transcript: [
                    TranscriptSegment(
                        id: "n-1",
                        startTime: 18.0,
                        endTime: 26.8,
                        text: "[Ambient movement — hallway footsteps and distant elevator chime detected]",
                        confidence: 0.85,
                        speakerId: nil,
                        speakerLabel: "Room Sensor",
                        kind: .ambientMotion
                    ),
                    TranscriptSegment(
                        id: "n-2",
                        startTime: 64.2,
                        endTime: 75.5,
                        text: "[Ambient movement — HVAC compressor kick-in + desk vibration spike]",
                        confidence: 0.88,
                        speakerId: nil,
                        speakerLabel: "Room Sensor",
                        kind: .ambientMotion,
                        isBookmarked: true
                    ),
                    TranscriptSegment(
                        id: "n-3",
                        startTime: 94.0,
                        endTime: 113.6,
                        text: "Voice calibration check at three meters from the microphone. Quiet floor holds around minus fifty-four decibels.",
                        confidence: 0.96,
                        speakerId: "A",
                        speakerLabel: "Speaker A",
                        voiceEstimate: .neutral,
                        pitchHz: 174,
                        kind: .speech
                    )
                ],
                bookmarks: [
                    BookmarkMarker(id: "bm-n1", time: 64.2, note: "HVAC spike timestamp")
                ]
            )
        ]
    }
}

public extension JSONEncoder {
    static var revox: JSONEncoder {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }
}

public extension JSONDecoder {
    static var revox: JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }
}
