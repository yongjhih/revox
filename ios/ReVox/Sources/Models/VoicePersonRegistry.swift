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
        lastSeenAt: Date = Date()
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
    }

    public var sessionCount: Int { sessionIds.count }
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
                    people[idx] = p
                } else {
                    let num = nextNumericId
                    nextNumericId += 1
                    let created = VoicePerson(
                        id: "person-\(num)",
                        code: "P\(num)",
                        name: "Person \(num)",
                        voiceEstimate: spk.voiceEstimate,
                        meanPitchHz: spk.averagePitchHz,
                        meanBrightness: spk.voiceEstimate == .female ? 0.14 : (spk.voiceEstimate == .male ? 0.07 : 0.10),
                        sessionIds: [session.id],
                        totalSpeakingSeconds: spk.speakingSeconds,
                        totalSegments: spk.segmentCount,
                        lastSeenAt: session.createdAt
                    )
                    people.append(created)
                    resolvedIndex = people.count - 1
                }

                let person = people[resolvedIndex]
                usedPersonIdsInSession.insert(person.id)
                session.speakers[spkIdx].personId = person.id
                // Keep custom user-given names synchronized across sessions
                if person.name != "Person \(person.code.dropFirst())" {
                    session.speakers[spkIdx].displayName = person.name
                }
                localToPerson[spk.id] = person
            }

            // Stamp transcript segments with matched personId (and custom name if renamed)
            for tIdx in session.transcript.indices {
                if let spkId = session.transcript[tIdx].speakerId, let person = localToPerson[spkId] {
                    session.transcript[tIdx].personId = person.id
                    if person.name != "Person \(person.code.dropFirst())" {
                        session.transcript[tIdx].speakerLabel = person.name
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
        }
    }

    private static func registersCompatible(_ a: VoiceGenderEstimate, _ b: VoiceGenderEstimate) -> Bool {
        if a == b { return true }
        return a == .neutral || b == .neutral
    }

    private static func maxPersonNumber(in people: [VoicePerson]) -> Int {
        people.compactMap { Int($0.id.replacingOccurrences(of: "person-", with: "")) }.max() ?? 0
    }
}
