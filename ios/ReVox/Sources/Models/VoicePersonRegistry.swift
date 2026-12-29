import Foundation

public struct VoicePerson: Codable, Identifiable, Hashable, Sendable {
    public let id: String             // e.g. "person-1"
    public let code: String           // e.g. "P1"
    public var name: String           // e.g. "Person 1" (user-editable across all recordings)
    public var voiceEstimate: VoiceGenderEstimate
    public var meanPitchHz: Double
    public var meanBrightness: Double
    public var sessionIds: [String]
    public var totalSpeakingSeconds: Double
    public var totalSegments: Int
    public var lastSeenAt: Date
    public var avatarSymbol: String?
    public var avatarImageFileName: String?
    /// Habitual / preferred spoken languages for this person (e.g. ["zh-TW", "en-US"]).
    /// User-editable and automatically enriched from confirmed segments across recordings.
    public var preferredLocales: [String]?
    /// Historical tally of confirmed segments spoken per BCP-47 locale.
    public var languageUsageCounts: [String: Int]?

    public init(
        id: String,
        code: String,
        name: String,
        voiceEstimate: VoiceGenderEstimate,
        meanPitchHz: Double,
        meanBrightness: Double = 0.09,
        sessionIds: [String] = [],
        totalSpeakingSeconds: Double = 0,
        totalSegments: Int = 0,
        lastSeenAt: Date = Date(),
        avatarSymbol: String? = nil,
        avatarImageFileName: String? = nil,
        preferredLocales: [String]? = nil,
        languageUsageCounts: [String: Int]? = nil
    ) {
        self.id = id
        self.code = code
        self.name = name
        self.voiceEstimate = voiceEstimate
        self.meanPitchHz = meanPitchHz
        self.meanBrightness = meanBrightness
        self.sessionIds = sessionIds
        self.totalSpeakingSeconds = totalSpeakingSeconds
        self.totalSegments = totalSegments
        self.lastSeenAt = lastSeenAt
        self.avatarSymbol = avatarSymbol
        self.avatarImageFileName = avatarImageFileName
        self.preferredLocales = preferredLocales
        self.languageUsageCounts = languageUsageCounts
    }

    public var sessionCount: Int { sessionIds.count }

    /// Ranked habitual languages combining explicit user preferences and observed cross-recording usage.
    public var habitualLocales: [String] {
        var ordered: [String] = []
        for loc in (preferredLocales ?? []) where !loc.isEmpty && !ordered.contains(loc) {
            ordered.append(loc)
        }
        let sortedObserved = (languageUsageCounts ?? [:]).sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key < $1.key
        }
        for (loc, count) in sortedObserved where count > 0 && !ordered.contains(loc) {
            ordered.append(loc)
        }
        return ordered
    }
}

public struct PersonRecordingMatch: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let sessionId: String
    public let sessionTitle: String
    public let speakerId: String
    public let speakingSeconds: Double
    public let firstTimestamp: Double
    public let isPasskeyProtected: Bool
}

/// Offline cross-recording voiceprint clustering registry.
/// Reconciles per-session Speaker A/B/C profiles into durable cross-recording VoicePerson identities
/// while preserving user-assigned person names and supporting manual merges.
public enum VoicePersonRegistry {
    /// Semitone matching threshold across distinct recordings (~2.2 semitones keeps male/female distinct
    /// while matching the same speaker across rooms and microphones).
    public static let matchSemitoneThreshold: Double = 2.2

    public static func reconcile(
        sessions: [RecordingSession],
        existingPeople: [VoicePerson] = []
    ) -> (sessions: [RecordingSession], people: [VoicePerson]) {
        // Seed registry from existing named/known identities (resetting session aggregates to recompute cleanly)
        var people: [VoicePerson] = existingPeople.map { p in
            var copy = p
            copy.sessionIds = []
            copy.totalSpeakingSeconds = 0
            copy.totalSegments = 0
            return copy
        }

        var nextNumericId = max(people.count, maxPersonNumber(in: people)) + 1
        var updatedSessions: [RecordingSession] = []

        for var session in sessions {
            var localToPerson: [String: VoicePerson] = [:]
            var usedPersonIdsInSession: Set<String> = []

            for spkIdx in session.speakers.indices {
                let spk = session.speakers[spkIdx]
                guard spk.averagePitchHz >= 75 else { continue }

                // 1. If already linked to an existing person ID, reuse it directly
                var matchedIndex: Int? = nil
                if let existingId = spk.personId,
                   let idx = people.firstIndex(where: { $0.id == existingId }),
                   !usedPersonIdsInSession.contains(existingId) {
                    matchedIndex = idx
                }

                // 2. Otherwise match by acoustic semitone distance + compatible vocal register
                if matchedIndex == nil {
                    var bestIdx: Int? = nil
                    var bestDist = Double.greatestFiniteMagnitude
                    for (idx, person) in people.enumerated() {
                        if usedPersonIdsInSession.contains(person.id) { continue }
                        if !registersCompatible(spk.voiceEstimate, person.voiceEstimate) { continue }
                        let dist = abs(12.0 * log2(spk.averagePitchHz / max(person.meanPitchHz, 1.0)))
                        if dist < bestDist {
                            bestDist = dist
                            bestIdx = idx
                        }
                    }
                    if let idx = bestIdx, bestDist <= matchSemitoneThreshold {
                        matchedIndex = idx
                    }
                }

                let resolvedIndex: Int
                if let idx = matchedIndex {
                    resolvedIndex = idx
                    var p = people[idx]
                    let prevWeight = max(1.0, Double(p.sessionIds.count))
                    p.meanPitchHz = (((p.meanPitchHz * prevWeight) + spk.averagePitchHz) / (prevWeight + 1.0) * 10).rounded() / 10
                    if !p.sessionIds.contains(session.id) {
                        p.sessionIds.append(session.id)
                    }
                    p.totalSpeakingSeconds = ((p.totalSpeakingSeconds + spk.speakingSeconds) * 10).rounded() / 10
                    p.totalSegments += spk.segmentCount
                    if session.createdAt > p.lastSeenAt {
                        p.lastSeenAt = session.createdAt
                    }
                    // Propagate avatar from speaker into person if person doesn't have one yet
                    if p.avatarImageFileName == nil, let img = spk.avatarImageFileName {
                        p.avatarImageFileName = img
                    }
                    if p.avatarSymbol == nil, let sym = spk.avatarSymbol {
                        p.avatarSymbol = sym
                    }
                    people[idx] = p
                } else {
                    let num = nextNumericId
                    nextNumericId += 1
                    let initialName = spk.displayName.hasPrefix("Speaker ") ? "Person \(num)" : spk.displayName
                    let created = VoicePerson(
                        id: "person-\(num)",
                        code: "P\(num)",
                        name: initialName,
                        voiceEstimate: spk.voiceEstimate,
                        meanPitchHz: spk.averagePitchHz,
                        meanBrightness: spk.voiceEstimate == .female ? 0.14 : (spk.voiceEstimate == .male ? 0.07 : 0.10),
                        sessionIds: [session.id],
                        totalSpeakingSeconds: spk.speakingSeconds,
                        totalSegments: spk.segmentCount,
                        lastSeenAt: session.createdAt,
                        avatarSymbol: spk.avatarSymbol,
                        avatarImageFileName: spk.avatarImageFileName
                    )
                    people.append(created)
                    resolvedIndex = people.count - 1
                }

                let person = people[resolvedIndex]
                usedPersonIdsInSession.insert(person.id)
                session.speakers[spkIdx].personId = person.id
                // Keep custom user-given names & avatars synchronized across sessions
                if person.name != "Person \(person.code.dropFirst())" {
                    session.speakers[spkIdx].displayName = person.name
                }
                if let img = person.avatarImageFileName {
                    session.speakers[spkIdx].avatarImageFileName = img
                }
                if let sym = person.avatarSymbol {
                    session.speakers[spkIdx].avatarSymbol = sym
                }
                if !person.habitualLocales.isEmpty {
                    session.speakers[spkIdx].preferredLocales = person.habitualLocales
                }
                localToPerson[spk.id] = person
            }

            // Stamp transcript segments with matched personId (and custom name if renamed) + learn language habits
            var personIdxById: [String: Int] = [:]
            for (i, p) in people.enumerated() { personIdxById[p.id] = i }

            for tIdx in session.transcript.indices {
                if let spkId = session.transcript[tIdx].speakerId, let person = localToPerson[spkId] {
                    session.transcript[tIdx].personId = person.id
                    if person.name != "Person \(person.code.dropFirst())" {
                        session.transcript[tIdx].speakerLabel = person.name
                    }
                    // Learn habitual language counts from reasonably confident segments
                    let seg = session.transcript[tIdx]
                    let rawLoc = seg.localeIdentifier ?? session.localeIdentifier
                    // Split bilingual summary strings like "zh-TW + en-US" only when explicit per-segment locale is set
                    let segLoc = rawLoc.contains("+") ? nil : rawLoc
                    if let loc = segLoc, !loc.isEmpty, let pIdx = personIdxById[person.id] {
                        let q = SpeechTranscriptScorer.scoreQuality(text: seg.text, avgConfidence: seg.confidence, localeIdentifier: loc)
                        if q >= 0.62 {
                            var counts = people[pIdx].languageUsageCounts ?? [:]
                            counts[loc, default: 0] += 1
                            people[pIdx].languageUsageCounts = counts
                        }
                    }
                }
            }
            // Refresh speaker preferredLocales after learning from this session's segments
            for spkIdx in session.speakers.indices {
                if let pid = session.speakers[spkIdx].personId, let pIdx = personIdxById[pid] {
                    let learned = people[pIdx].habitualLocales
                    if !learned.isEmpty {
                        session.speakers[spkIdx].preferredLocales = learned
                    }
                }
            }

            updatedSessions.append(session)
        }

        // Keep only people present in at least one session (or explicitly renamed by user)
        let activePeople = people
            .filter { !$0.sessionIds.isEmpty }
            .sorted {
                if $0.sessionIds.count != $1.sessionIds.count {
                    return $0.sessionIds.count > $1.sessionIds.count
                }
                return $0.totalSpeakingSeconds > $1.totalSpeakingSeconds
            }

        return (updatedSessions, activePeople)
    }

    public static func findRecordings(
        forPersonId personId: String,
        in sessions: [RecordingSession]
    ) -> [PersonRecordingMatch] {
        sessions.compactMap { session in
            guard let spk = session.speakers.first(where: { $0.personId == personId }) else {
                return nil
            }
            let firstTs = session.transcript
                .first(where: { $0.personId == personId || $0.speakerId == spk.id })?
                .startTime ?? session.activitySamples.first(where: { $0.speakerId == spk.id })?.time ?? 0
            return PersonRecordingMatch(
                id: "\(personId)-\(session.id)",
                sessionId: session.id,
                sessionTitle: session.title,
                speakerId: spk.id,
                speakingSeconds: spk.speakingSeconds,
                firstTimestamp: firstTs,
                isPasskeyProtected: session.isPasskeyProtected
            )
        }
    }

    public static func searchPeople(
        query: String,
        in people: [VoicePerson]
    ) -> [VoicePerson] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return people }
        return people.filter { p in
            p.name.lowercased().contains(q)
                || p.code.lowercased().contains(q)
                || p.id.lowercased().contains(q)
                || p.voiceEstimate.rawValue.lowercased().contains(q)
                || p.voiceEstimate.shortLabel.lowercased().contains(q)
                || p.habitualLocales.contains(where: { $0.lowercased().contains(q) })
        }
    }

    /// Matches a live detected voice (pitch + register) against previously learned cross-recording people.
    public static func matchKnownPerson(
        pitchHz: Double,
        voiceEstimate: VoiceGenderEstimate,
        in people: [VoicePerson]
    ) -> VoicePerson? {
        guard pitchHz >= 75 else { return nil }
        var best: VoicePerson?
        var bestDist = Double.greatestFiniteMagnitude
        for person in people {
            guard registersCompatible(voiceEstimate, person.voiceEstimate) else { continue }
            let dist = abs(12.0 * log2(pitchHz / max(person.meanPitchHz, 1.0)))
            if dist < bestDist {
                bestDist = dist
                best = person
            }
        }
        guard bestDist <= matchSemitoneThreshold else { return nil }
        return best
    }

    private static func registersCompatible(_ a: VoiceGenderEstimate, _ b: VoiceGenderEstimate) -> Bool {
        if a == b { return true }
        return a == .neutral || b == .neutral
    }

    private static func maxPersonNumber(in people: [VoicePerson]) -> Int {
        people.compactMap { Int($0.id.replacingOccurrences(of: "person-", with: "")) }.max() ?? 0
    }
}

/// Blends per-person habitual spoken languages with the live conversation's dominant language context,
/// and identifies earlier segments that benefit from retroactive contextual re-transcription.
public enum SpeakerLanguageContextEngine {
    public struct ConversationLanguageSignal: Equatable, Sendable {
        public let dominantLocale: String?
        public let confirmedTurns: Int
        public let scoresByLocale: [String: Double]
    }

    /// Estimates the active conversation's dominant language from recent confirmed transcript segments.
    public static func analyzeConversationContext(
        recentSegments: [TranscriptSegment],
        fallbackLocale: String? = nil
    ) -> ConversationLanguageSignal {
        let window = Array(recentSegments.suffix(8))
        var scores: [String: Double] = [:]
        var turns: [String: Int] = [:]

        for (offset, seg) in window.enumerated() {
            let rawLoc = seg.localeIdentifier ?? fallbackLocale ?? ""
            guard !rawLoc.isEmpty, !rawLoc.contains("+") else { continue }
            let quality = SpeechTranscriptScorer.scoreQuality(
                text: seg.text,
                avgConfidence: seg.confidence,
                localeIdentifier: rawLoc
            )
            guard quality >= 0.62 else { continue }
            let recencyWeight = 1.0 + Double(offset) * 0.18
            scores[rawLoc, default: 0] += quality * recencyWeight
            turns[rawLoc, default: 0] += 1
        }

        let winner = scores.max { a, b in
            if abs(a.value - b.value) > 0.001 { return a.value < b.value }
            return a.key > b.key
        }
        return ConversationLanguageSignal(
            dominantLocale: winner?.key,
            confirmedTurns: winner.flatMap { turns[$0.key] } ?? 0,
            scoresByLocale: scores
        )
    }

    /// Produces a ranked candidate locale priority list blending:
    /// 1. The active speaker's known habitual languages (from VoicePerson / SpeakerProfile)
    /// 2. The current meeting's live conversation dominant language (if >= 2 confirmed turns)
    /// 3. The user's configured fallback priority locales.
    public static func rankedLocales(
        person: VoicePerson? = nil,
        speakerPreferredLocales: [String]? = nil,
        recentSegments: [TranscriptSegment],
        fallbackPriorities: [String]
    ) -> [String] {
        var habitual: [String] = []
        for loc in (person?.habitualLocales ?? []) where !loc.isEmpty && !habitual.contains(loc) {
            habitual.append(loc)
        }
        for loc in (speakerPreferredLocales ?? []) where !loc.isEmpty && !habitual.contains(loc) {
            habitual.append(loc)
        }

        let conv = analyzeConversationContext(
            recentSegments: recentSegments,
            fallbackLocale: fallbackPriorities.first
        )

        var scoreMap: [String: Double] = [:]

        // Habitual languages for this specific person
        for (idx, loc) in habitual.enumerated() {
            scoreMap[loc, default: 0] += max(0.8, 3.0 - Double(idx) * 0.85)
        }

        // Live conversation momentum: strong meeting context (>= 2 turns) can pull ahead of personal habit
        // while keeping the person's #1 habitual language right behind at #2 for instant code-switching!
        if let dom = conv.dominantLocale, conv.confirmedTurns >= 1 {
            let convBoost = conv.confirmedTurns >= 2
                ? 3.4 + min(1.5, Double(conv.confirmedTurns - 2) * 0.35)
                : 1.6
            scoreMap[dom, default: 0] += convBoost
        }

        // Global fallback priority order (gentle tie-breaker so it never overrides a speaker's #1 habitual language)
        for (idx, loc) in fallbackPriorities.enumerated() where !loc.isEmpty {
            scoreMap[loc, default: 0] += max(0.10, 0.45 - Double(idx) * 0.08)
        }

        let ordered = scoreMap.sorted { a, b in
            if abs(a.value - b.value) > 0.001 { return a.value > b.value }
            return a.key < b.key
        }.map(\.key)

        return ordered.isEmpty ? ["en-US", "zh-TW"] : ordered
    }

    /// Identifies earlier transcript segments whose text quality is weak or script-mismatched
    /// relative to the newly established conversation context + speaker's habitual languages.
    public static func retroactiveCorrectionCandidates(
        segments: [TranscriptSegment],
        sessionLocale: String,
        speakerHabitualLocales: [String: [String]],
        fallbackPriorities: [String],
        alreadyRefinedIds: Set<String> = [],
        minStartTime: Double = 0,
        maxCandidates: Int = 3
    ) -> [(segment: TranscriptSegment, candidateLocales: [String])] {
        let conv = analyzeConversationContext(recentSegments: segments, fallbackLocale: sessionLocale)
        var results: [(segment: TranscriptSegment, candidateLocales: [String], urgency: Double)] = []

        for seg in segments {
            guard seg.kind == .speech else { continue }
            guard seg.startTime >= minStartTime else { continue }
            guard !alreadyRefinedIds.contains(seg.id) else { continue }
            let dur = seg.endTime - seg.startTime
            guard dur >= 0.7 else { continue }

            let currentLoc = seg.localeIdentifier ?? (sessionLocale.contains("+") ? (fallbackPriorities.first ?? "en-US") : sessionLocale)
            let currentScore = SpeechTranscriptScorer.scoreQuality(
                text: seg.text,
                avgConfidence: seg.confidence,
                localeIdentifier: currentLoc
            )

            let spkHabit = seg.speakerId.flatMap { speakerHabitualLocales[$0] } ?? []
            let ranked = rankedLocales(
                speakerPreferredLocales: spkHabit,
                recentSegments: segments,
                fallbackPriorities: fallbackPriorities
            )
            let alternatives = ranked.filter { $0 != currentLoc }.prefix(2)

            let contextDisagrees = (conv.confirmedTurns >= 2 && conv.dominantLocale != currentLoc)
                || (spkHabit.first != nil && spkHabit.first != currentLoc)
            let shouldRevisit = (currentScore < 0.65) || (contextDisagrees && currentScore < 0.80)

            guard shouldRevisit else { continue }
            var candidateLocales = Array(alternatives)
            if currentScore < 0.55 && !candidateLocales.contains(currentLoc) {
                candidateLocales.append(currentLoc)
            }
            guard !candidateLocales.isEmpty else { continue }

            let urgency = (1.0 - currentScore) + (contextDisagrees ? 0.25 : 0.0)
            results.append((seg, candidateLocales, urgency))
        }

        return results
            .sorted { $0.urgency > $1.urgency }
            .prefix(maxCandidates)
            .map { ($0.segment, $0.candidateLocales) }
    }
}
