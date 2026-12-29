import Foundation
import XCTest
@testable import ReVoxCore

final class RecordingModelsTests: XCTestCase {
    func testActivityKindLabels() {
        XCTAssertEqual(ActivityKind.quiet.label, "Quiet")
        XCTAssertEqual(ActivityKind.ambientMotion.label, "Movement")
        XCTAssertEqual(ActivityKind.speech.label, "Speech")
    }

    func testActivitySampleClampsNormalizedLevel() {
        let low = ActivitySample(id: 0, time: 0, rmsDb: -70, peakDb: -65, level: -0.4, kind: .quiet)
        let high = ActivitySample(id: 1, time: 1, rmsDb: 2, peakDb: 4, level: 1.8, kind: .speech)
        XCTAssertEqual(low.level, 0.0)
        XCTAssertEqual(high.level, 1.0)
    }

    func testActivitySpikesAndRatiosDetectSpeechAndMovement() {
        let samples: [ActivitySample] = [
            ActivitySample(id: 0, time: 0.0, rmsDb: -56, peakDb: -54, level: 0.08, kind: .quiet),
            ActivitySample(id: 1, time: 1.0, rmsDb: -20, peakDb: -15, level: 0.80, kind: .speech),
            ActivitySample(id: 2, time: 2.0, rmsDb: -18, peakDb: -12, level: 0.90, kind: .speech),
            ActivitySample(id: 3, time: 3.0, rmsDb: -55, peakDb: -52, level: 0.10, kind: .quiet),
            ActivitySample(id: 4, time: 4.0, rmsDb: -34, peakDb: -26, level: 0.52, kind: .ambientMotion),
            ActivitySample(id: 5, time: 5.0, rmsDb: -22, peakDb: -17, level: 0.76, kind: .speech),
        ]

        let session = RecordingSession(
            id: "test-session",
            title: "Unit Test Session",
            duration: 10.0,
            activitySamples: samples,
            transcript: [
                TranscriptSegment(startTime: 1.0, endTime: 2.5, text: "Hello ReVox", speakerLabel: "Host", kind: .speech)
            ],
            bookmarks: [
                BookmarkMarker(time: 1.0, note: "Intro")
            ]
        )

        XCTAssertEqual(session.speechRatio, 0.5, accuracy: 0.001)
        XCTAssertEqual(session.motionRatio, 1.0 / 6.0, accuracy: 0.001)

        let spikes = session.activitySpikes
        XCTAssertEqual(spikes.count, 3)
        XCTAssertEqual(spikes[0].kind, .speech)
        XCTAssertEqual(spikes[0].label, "Speech burst #1")
        XCTAssertEqual(spikes[0].startTime, 1.0)
        XCTAssertEqual(spikes[0].peakLevel, 0.90, accuracy: 0.001)
        XCTAssertGreaterThan(spikes[0].duration, 0)

        XCTAssertEqual(spikes[1].kind, .ambientMotion)
        XCTAssertEqual(spikes[1].label, "Ambient spike #1")

        XCTAssertEqual(spikes[2].kind, .speech)
        XCTAssertEqual(spikes[2].label, "Speech burst #2")
    }

    func testEmptySessionRatiosAndSpikes() {
        let empty = RecordingSession(
            title: "Empty",
            duration: 0,
            activitySamples: [],
            transcript: []
        )
        XCTAssertEqual(empty.speechRatio, 0)
        XCTAssertEqual(empty.motionRatio, 0)
        XCTAssertTrue(empty.activitySpikes.isEmpty)
    }

    func testTimecodeFormatter() {
        XCTAssertEqual(TimecodeFormatter.format(-3.0), "00:00")
        XCTAssertEqual(TimecodeFormatter.format(65.4), "01:05")
        XCTAssertEqual(TimecodeFormatter.format(65.4, showTenths: true), "01:05.4")
        XCTAssertEqual(TimecodeFormatter.format(125.9, showTenths: true), "02:05.9")
    }

    func testSessionCodableRoundTrip() throws {
        let original = RecordingSession(
            id: "roundtrip-1",
            title: "Stealth Capture",
            createdAt: Date(timeIntervalSince1970: 1_766_800_000),
            duration: 42.5,
            localeIdentifier: "zh-TW",
            isSample: false,
            deviceName: "iPhone Duo",
            activitySamples: [
                ActivitySample(id: 0, time: 0.5, rmsDb: -24, peakDb: -19, level: 0.72, kind: .speech)
            ],
            transcript: [
                TranscriptSegment(id: "t1", startTime: 0.5, endTime: 4.0, text: "測試背景錄音", isBookmarked: true)
            ],
            bookmarks: [
                BookmarkMarker(id: "b1", time: 0.5, note: "Start")
            ]
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(original)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(RecordingSession.self, from: data)

        XCTAssertEqual(decoded, original)
    }

    func testVoiceDiarizerPitchAndSpeakerClustering() {
        // Synthesize 125 Hz (male) and 220 Hz (female) sine buffers at 16 kHz
        func sine(freq: Double, sr: Double = 16_000, count: Int = 1024) -> [Float] {
            (0..<count).map { i in Float(0.6 * sin(2.0 * .pi * freq * Double(i) / sr)) }
        }

        let maleF0 = VoiceDiarizer.estimatePitchHz(samples: sine(freq: 125), sampleRate: 16_000)
        let femaleF0 = VoiceDiarizer.estimatePitchHz(samples: sine(freq: 220), sampleRate: 16_000)
        XCTAssertNotNil(maleF0)
        XCTAssertNotNil(femaleF0)
        XCTAssertEqual(maleF0 ?? 0, 125, accuracy: 3.0)
        XCTAssertEqual(femaleF0 ?? 0, 220, accuracy: 4.0)

        let diarizer = VoiceDiarizer()
        let sA1 = diarizer.observe(.init(pitchHz: 120, brightness: 0.06, duration: 4.0))
        let sA2 = diarizer.observe(.init(pitchHz: 124, brightness: 0.07, duration: 3.0))
        let sB = diarizer.observe(.init(pitchHz: 218, brightness: 0.14, duration: 5.0))
        let sC = diarizer.observe(.init(pitchHz: 175, brightness: 0.10, duration: 2.0))

        XCTAssertEqual(sA1.id, "A")
        XCTAssertEqual(sA2.id, "A")
        XCTAssertEqual(sB.id, "B")
        XCTAssertEqual(sC.id, "C")

        let speakers = diarizer.currentSpeakers()
        XCTAssertEqual(speakers.count, 3)
        XCTAssertEqual(speakers[0].voiceEstimate, .male)
        XCTAssertEqual(speakers[1].voiceEstimate, .female)
        XCTAssertEqual(speakers[2].voiceEstimate, .neutral)

        let session = RecordingSession(
            title: "Multi-speaker",
            duration: 20,
            isPasskeyProtected: true,
            speakers: speakers,
            activitySamples: [],
            transcript: []
        )
        XCTAssertTrue(session.isPasskeyProtected)
        XCTAssertEqual(session.participantSummary.totalSpeakers, 3)
        XCTAssertEqual(session.participantSummary.maleCount, 1)
        XCTAssertEqual(session.participantSummary.femaleCount, 1)
        XCTAssertEqual(session.participantSummary.neutralCount, 1)
        XCTAssertEqual(session.participantSummary.conciseLabel, "3 位參與者（男 1 · 女 1 · 中性 1）")
    }

    func testCrossRecordingVoicePersonRegistry() {
        let s1 = RecordingSession(
            id: "rec-1",
            title: "Morning Sync",
            duration: 120,
            speakers: [
                SpeakerProfile(id: "A", displayName: "Speaker A", voiceEstimate: .male, averagePitchHz: 122, speakingSeconds: 50, segmentCount: 3),
                SpeakerProfile(id: "B", displayName: "Speaker B", voiceEstimate: .female, averagePitchHz: 215, speakingSeconds: 40, segmentCount: 2)
            ],
            activitySamples: [],
            transcript: [
                TranscriptSegment(startTime: 5, endTime: 20, text: "Hi team", speakerId: "A", speakerLabel: "Speaker A", voiceEstimate: .male, pitchHz: 122)
            ]
        )
        let s2 = RecordingSession(
            id: "rec-2",
            title: "Afternoon Interview",
            duration: 90,
            isPasskeyProtected: true,
            speakers: [
                SpeakerProfile(id: "A", displayName: "Speaker A", voiceEstimate: .female, averagePitchHz: 223, speakingSeconds: 45, segmentCount: 2),
                SpeakerProfile(id: "B", displayName: "Speaker B", voiceEstimate: .male, averagePitchHz: 128, speakingSeconds: 30, segmentCount: 2)
            ],
            activitySamples: [],
            transcript: [
                TranscriptSegment(startTime: 12, endTime: 30, text: "Follow up", speakerId: "B", speakerLabel: "Speaker B", voiceEstimate: .male, pitchHz: 128)
            ]
        )

        let first = VoicePersonRegistry.reconcile(sessions: [s1, s2])
        XCTAssertEqual(first.people.count, 2)
        XCTAssertEqual(first.people[0].sessionCount, 2)
        XCTAssertEqual(first.people[1].sessionCount, 2)

        guard let malePerson = first.people.first(where: { $0.voiceEstimate == .male }) else {
            XCTFail("Expected merged male person across both recordings")
            return
        }

        let matches = VoicePersonRegistry.findRecordings(forPersonId: malePerson.id, in: first.sessions)
        XCTAssertEqual(matches.count, 2)
        XCTAssertTrue(matches.contains(where: { $0.sessionId == "rec-1" && $0.firstTimestamp == 5 }))
        XCTAssertTrue(matches.contains(where: { $0.sessionId == "rec-2" && $0.isPasskeyProtected }))

        // Rename person and verify propagation across sessions
        var renamedSeed = first.people
        if let idx = renamedSeed.firstIndex(where: { $0.id == malePerson.id }) {
            renamedSeed[idx].name = "Alex"
        }
        let second = VoicePersonRegistry.reconcile(sessions: first.sessions, existingPeople: renamedSeed)
        XCTAssertEqual(VoicePersonRegistry.searchPeople(query: "alex", in: second.people).count, 1)
        XCTAssertEqual(second.sessions[0].transcript[0].speakerLabel, "Alex")
        XCTAssertEqual(second.sessions[1].transcript[0].speakerLabel, "Alex")
    }

    func testYouTubeURLParsingAndSessionBuilder() {
        let watch = YouTubeInputImporter.parseURL("https://www.youtube.com/watch?v=XEzRZ35urlk&t=1m30s")
        XCTAssertEqual(watch?.videoId, "XEzRZ35urlk")
        XCTAssertEqual(watch?.startSeconds, 90)

        let shortLink = YouTubeInputImporter.parseURL("https://youtu.be/8S0FDjFBj8o?t=45")
        XCTAssertEqual(shortLink?.videoId, "8S0FDjFBj8o")
        XCTAssertEqual(shortLink?.startSeconds, 45)

        let shorts = YouTubeInputImporter.parseURL("https://www.youtube.com/shorts/dQw4w9WgXcQ")
        XCTAssertEqual(shorts?.videoId, "dQw4w9WgXcQ")

        XCTAssertNil(YouTubeInputImporter.parseURL("https://example.com/watch?v=123"))

        let preset = YouTubeInputImporter.presets[0]
        let parsed = YouTubeInputImporter.parseURL(preset.url)!
        let session = YouTubeInputImporter.buildSession(
            parsed: parsed,
            title: preset.title,
            channelName: preset.channel,
            durationSeconds: preset.duration,
            transcriptText: preset.sampleTranscript,
            isPasskeyProtected: true
        )
        XCTAssertEqual(session.youtubeVideoId, "XEzRZ35urlk")
        XCTAssertTrue(session.isPasskeyProtected)
        XCTAssertEqual(session.activitySamples.count, 140)
        XCTAssertEqual(session.speakers.count, 3)
        XCTAssertGreaterThanOrEqual(session.transcript.count, 12)
        // Verify Sundar Pichai's real 01:47 timestamp aligns cleanly with YouTube CC
        let sundar = session.transcript.first(where: { $0.text.contains("Good morning") })
        XCTAssertNotNil(sundar)
        XCTAssertEqual(sundar?.startTime ?? 0, 107.48, accuracy: 0.5)
    }
}
