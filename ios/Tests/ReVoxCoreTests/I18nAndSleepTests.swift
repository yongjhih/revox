import Foundation
import XCTest
@testable import ReVoxCore

final class I18nAndSleepTests: XCTestCase {
    func testFiveLanguageAutoDetectionAndUiInferredSpeechPriority() {
        XCTAssertEqual(AppUILanguage.auto.resolved(preferredLanguages: ["zh-Hant-TW", "en-US"]), .zhTW)
        XCTAssertEqual(AppUILanguage.auto.resolved(preferredLanguages: ["zh-Hans-CN", "en-US"]), .zhCN)
        XCTAssertEqual(AppUILanguage.auto.resolved(preferredLanguages: ["ja-JP"]), .ja)
        XCTAssertEqual(AppUILanguage.auto.resolved(preferredLanguages: ["ko-KR"]), .ko)
        XCTAssertEqual(AppUILanguage.auto.resolved(preferredLanguages: ["en-US"]), .en)

        // Speech auto-mode infers priority locale directly from active App UI language
        XCTAssertEqual(SpeechLocaleChoice.auto.resolvedLocaleIdentifier(uiLanguage: .zhTW), "zh-TW")
        XCTAssertEqual(SpeechLocaleChoice.auto.resolvedLocaleIdentifier(uiLanguage: .zhCN), "zh-CN")
        XCTAssertEqual(SpeechLocaleChoice.auto.resolvedLocaleIdentifier(uiLanguage: .ja), "ja-JP")
        XCTAssertEqual(SpeechLocaleChoice.auto.resolvedLocaleIdentifier(uiLanguage: .ko), "ko-KR")
        XCTAssertEqual(SpeechLocaleChoice.auto.resolvedLocaleIdentifier(uiLanguage: .en), "en-US")

        let koPriority = SpeechLocaleChoice.prioritizedLocales(uiLanguage: .ko)
        XCTAssertEqual(koPriority.first, "ko-KR")
        XCTAssertEqual(koPriority.count, 5)

        // Every single i18n key must exist and be non-empty across ALL 5 UI languages (en, zh-TW, zh-CN, ja, ko)
        XCTAssertGreaterThanOrEqual(ReVoxL10n.allKeys.count, 100)
        for lang in ReVoxL10n.allLanguages {
            for key in ReVoxL10n.allKeys {
                let value = ReVoxL10n.text(key, language: lang)
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty i18n key \(key) for \(lang)")
                XCTAssertNotEqual(value, key, "Missing i18n translation for key \(key) in \(lang)")
            }
            XCTAssertFalse(ReVoxL10n.voiceLabel(.male, language: lang).isEmpty)
            XCTAssertFalse(ReVoxL10n.activityLabel(.speech, language: lang).isEmpty)
            XCTAssertFalse(ReVoxL10n.audioModeLabel(.spatialAudio, language: lang).isEmpty)
            XCTAssertFalse(ReVoxL10n.playbackDSPTitle(.noiseReduction, language: lang).isEmpty)
        }
    }

    func testDetectsSnoringAndProlongedApneaLikeBreathingPauseWithRecoveryGasp() {
        let sr = 16000.0
        let totalSec = 38.0
        let totalSamples = Int(sr * totalSec)
        var pcm = [Float](repeating: 0, count: totalSamples)

        // Subtle quiet bedroom floor (~ -58 dBFS)
        var rng: UInt64 = 77
        for i in 0..<totalSamples {
            rng = rng &* 6364136223846793005 &+ 1
            let n = Float(Double((rng >> 33) & 0x7fffffff) / Double(0x7fffffff) * 2.0 - 1.0)
            pcm[i] = n * 0.0012
        }

        func addSnore(startSec: Double, durSec: Double, amp: Float, freqHz: Double) {
            let sIdx = Int(startSec * sr)
            let count = Int(durSec * sr)
            for i in 0..<count where sIdx + i < totalSamples {
                let t = Double(i) / sr
                let env = Float(sin(.pi * Double(i) / Double(count)))
                // Palatal flutter: low fundamental + 2nd harmonic below 350 Hz
                let wave = Float(sin(2 * .pi * freqHz * t) * 0.75 + sin(2 * .pi * (freqHz * 2.0) * t) * 0.25)
                pcm[sIdx + i] += wave * amp * env
            }
        }

        // 3 rhythmic snores -> 14s silent breathing pause -> loud recovery gasp snort -> resumption snore
        addSnore(startSec: 2.0, durSec: 1.4, amp: 0.14, freqHz: 110)
        addSnore(startSec: 6.0, durSec: 1.4, amp: 0.16, freqHz: 105)
        addSnore(startSec: 10.0, durSec: 1.4, amp: 0.15, freqHz: 115)
        // Silent breathing pause from 11.4s to 25.6s (~14.2s)
        addSnore(startSec: 25.6, durSec: 1.8, amp: 0.42, freqHz: 125) // Loud recovery gasp snort!
        addSnore(startSec: 30.2, durSec: 1.4, amp: 0.16, freqHz: 110)

        let summary = SleepBreathingAnalyzer.analyzePCM(samples: pcm, sampleRate: sr)
        XCTAssertGreaterThanOrEqual(summary.snoreCount, 4)
        XCTAssertGreaterThan(summary.totalSnoreSeconds, 5.0)
        XCTAssertEqual(summary.pauseCount, 1)

        if let pause = summary.breathingPauses.first {
            XCTAssertGreaterThanOrEqual(pause.durationSeconds, 12.0)
            XCTAssertTrue(pause.followedByRecoveryGasp)
            XCTAssertEqual(pause.severity, .elevated)
        }
    }

    func testOnDemandTimelineFallbackScanDetectsSnoreAndPause() {
        var samples: [ActivitySample] = []
        for i in 0..<80 {
            let t = Double(i) * 0.5
            let isSnore1 = t >= 4.0 && t <= 5.5
            let isSnore2 = t >= 20.0 && t <= 22.0
            let kind: ActivityKind = (isSnore1 || isSnore2) ? .ambientMotion : .quiet
            let peak: Double = isSnore2 ? -11.0 : (isSnore1 ? -20.0 : -55.0)
            let rms: Double = isSnore2 ? -18.0 : (isSnore1 ? -26.0 : -56.0)
            samples.append(ActivitySample(id: i, time: t, rmsDb: rms, peakDb: peak, level: isSnore2 ? 0.8 : 0.1, kind: kind))
        }
        let report = SleepBreathingAnalyzer.analyzeActivityTimeline(samples: samples, duration: 40.0)
        XCTAssertEqual(report.snoreCount, 2)
        XCTAssertEqual(report.pauseCount, 1)
        XCTAssertTrue(report.breathingPauses[0].followedByRecoveryGasp)
    }

    func testSpeechTranscriptScorerDistinguishesEnglishKeynoteVsChineseGibberish() {
        let englishGood = "Hi, everyone. Good morning, welcome to Google IO. It's great to have all of you with us. We have a few thousand developers with us here today at Shoreline."
        let zhOnEnglishGibberish = "Hi everyone. good morning welcome togleio. It's great to have alvew wth us.eave avew0 develprs with u her today a surine Miliomoreroingeroulyondehe worldhanks"

        let enScore = SpeechTranscriptScorer.scoreQuality(text: englishGood, avgConfidence: 0.929, localeIdentifier: "en-US")
        let zhWrongScore = SpeechTranscriptScorer.scoreQuality(text: zhOnEnglishGibberish, avgConfidence: 0.628, localeIdentifier: "zh-TW")

        XCTAssertGreaterThan(enScore, 0.85)
        XCTAssertLessThan(zhWrongScore, 0.45)
        XCTAssertTrue(SpeechTranscriptScorer.shouldLiveHotSwap(text: zhOnEnglishGibberish, avgConfidence: 0.628, currentLocale: "zh-TW"))
        XCTAssertFalse(SpeechTranscriptScorer.shouldLiveHotSwap(text: englishGood, avgConfidence: 0.929, currentLocale: "en-US"))
        XCTAssertEqual(SpeechTranscriptScorer.alternateLiveLocale(from: "zh-TW", preferredLocales: ["zh-TW", "en-US"]), "en-US")

        let zhGood = "大家好，歡迎來到今天的新產品發表會。我們即將展示全新一代的人工智慧語音助理。"
        let enOnZhLoop = ", Huang yin, lai, dao, jing, jing, jing, jing, jing, jing, jing, jing, jing, jing"
        let zhScore = SpeechTranscriptScorer.scoreQuality(text: zhGood, avgConfidence: 0.98, localeIdentifier: "zh-TW")
        let enWrongScore = SpeechTranscriptScorer.scoreQuality(text: enOnZhLoop, avgConfidence: 0.074, localeIdentifier: "en-US")

        XCTAssertGreaterThan(zhScore, 0.90)
        XCTAssertLessThan(enWrongScore, 0.35)
        XCTAssertFalse(SpeechTranscriptScorer.shouldLiveHotSwap(text: zhGood, avgConfidence: 0.98, currentLocale: "zh-TW"))
        XCTAssertTrue(SpeechTranscriptScorer.shouldLiveHotSwap(text: enOnZhLoop, avgConfidence: 0.074, currentLocale: "en-US"))
    }

    func testSpeechTranscriptNormalizationAndAccuracyMetrics() {
        let rawCJK = "大家好 ，歡迎來到今天的新產品發表會 。 我們支援語音辨識 ！"
        XCTAssertEqual(
            SpeechTranscriptScorer.normalizeText(rawCJK, localeIdentifier: "zh-TW"),
            "大家好，歡迎來到今天的新產品發表會。 我們支援語音辨識！"
        )

        let ref = "Hi, everyone. Good morning. Welcome to Google I/O. It's great to have all of you with us."
        let hyp = "Hi, everyone. Good morning, welcome to Google IO. It's great to have all of you with us."
        XCTAssertEqual(SpeechTranscriptScorer.wordErrorRate(reference: ref, hypothesis: hyp), 0.0, accuracy: 0.001)

        let refZh = "大家好，歡迎來到今天的新產品發表會。"
        let hypZh = "大家好，歡迎來到今天的新產品發錶會。"
        XCTAssertLessThan(SpeechTranscriptScorer.charErrorRate(reference: refZh, hypothesis: hypZh), 0.10)
    }

    func testReplayKitBigEndianStereoPCMConversionAndIncrementalRescanMerge() throws {
        // Encode 4 stereo frames in Big-Endian Int16 (exact ReplayKit .audioApp wire format)
        // Frame 0: L=+16384 (+0.5), R=+16384 (+0.5) -> Mono=+0.5
        // Frame 1: L=-16384 (-0.5), R=+16384 (+0.5) -> Mono=0.0
        // Frame 2: L=-32768 (-1.0), R=-32768 (-1.0) -> Mono=-1.0
        let pairs: [(Int16, Int16)] = [(16384, 16384), (-16384, 16384), (-32768, -32768)]
        var beBytes = Data()
        for (l, r) in pairs {
            var lBE = l.bigEndian
            var rBE = r.bigEndian
            beBytes.append(Data(bytes: &lBE, count: 2))
            beBytes.append(Data(bytes: &rBE, count: 2))
        }
        let mono = ReplayKitPCMConverter.decodeInt16InterleavedToMonoFloat(
            bytes: beBytes,
            channels: 2,
            isBigEndian: true
        )
        XCTAssertEqual(mono.count, 3)
        XCTAssertEqual(mono[0], 0.5, accuracy: 0.001)
        XCTAssertEqual(mono[1], 0.0, accuracy: 0.001)
        XCTAssertEqual(mono[2], -1.0, accuracy: 0.001)

        // Verify seek-first incremental range merging & clear-and-rescan
        let segA = TranscriptSegment(startTime: 40, endTime: 55, text: "Middle seek scan", confidence: 0.95)
        let segB = TranscriptSegment(startTime: 10, endTime: 25, text: "Earlier scan", confidence: 0.95)
        let merged = TranscriptRangeMerger.merge(existing: [segA], incoming: [segB], replaceStart: 10, replaceEnd: 25)
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].startTime, 10)
        XCTAssertEqual(merged[1].startTime, 40)
        XCTAssertEqual(TranscriptRangeMerger.coverageFraction(segments: merged, duration: 100), 0.30, accuracy: 0.01)

        // Verify official YouTube presets contain ZERO legacy fake copy and match real CC
        for preset in YouTubeInputImporter.presets {
            XCTAssertFalse(preset.sampleTranscript.contains("lock sensitive interview recordings"))
            XCTAssertFalse(preset.sampleTranscript.contains("scrub across a long keynote"))
            XCTAssertFalse(preset.sampleTranscript.contains("今天用這段 YouTube 測試輸入"))
        }
        let tedPreset = YouTubeInputImporter.presets.first(where: { $0.id == "yt-ted-talk" })!
        let tedSegs = YouTubeInputImporter.parseTimedTranscript(tedPreset.sampleTranscript)
        let anecdote = tedSegs.first(where: { $0.text.contains("personal anecdote") })
        XCTAssertNotNil(anecdote)
        XCTAssertEqual(anecdote?.startTime ?? 0, 83.26, accuracy: 1.5)

        // Verify extended speech language catalog & custom BCP-47 normalizer
        XCTAssertGreaterThanOrEqual(SpeechLanguageOption.allOptions.count, 15)
        XCTAssertEqual(SpeechLanguageOption.normalizedCustomLocale("es_mx"), "es-MX")
        XCTAssertEqual(SpeechLanguageOption.normalizedCustomLocale("FR-fr"), "fr-FR")
        XCTAssertEqual(SpeechLanguageOption.normalizedCustomLocale("zh-hant-tw"), "zh-Hant-TW")
        XCTAssertNil(SpeechLanguageOption.normalizedCustomLocale("12345"))

        // Verify TranscriptSegment backward-compatible decoding (without localeIdentifier) & round-trip with localeIdentifier
        let legacyJSON = """
        {"id":"11111111-1111-1111-1111-111111111111","startTime":1.5,"endTime":4.2,"text":"Legacy segment","confidence":0.94,"kind":"speech","isBookmarked":false,"speakerId":"A","speakerLabel":"Speaker A"}
        """.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(TranscriptSegment.self, from: legacyJSON)
        XCTAssertNil(decodedLegacy.localeIdentifier)
        XCTAssertEqual(decodedLegacy.text, "Legacy segment")

        let localizedSeg = TranscriptSegment(
            startTime: 5.0,
            endTime: 9.0,
            text: "こんにちは、テストです。",
            confidence: 0.96,
            speakerId: "B",
            speakerLabel: "Speaker B",
            localeIdentifier: "ja-JP"
        )
        let roundTrip = try JSONDecoder().decode(TranscriptSegment.self, from: JSONEncoder().encode(localizedSeg))
        XCTAssertEqual(roundTrip.localeIdentifier, "ja-JP")
        XCTAssertEqual(roundTrip.speakerId, "B")
    }

    func testSpeakerAvatarSyncAndTimelineZoomMath() throws {
        // 1. Backward-compatible SpeakerProfile decoding without avatar fields
        let legacySpeakerJSON = """
        {"id":"A","displayName":"Speaker A","voiceEstimate":"male","averagePitchHz":124,"speakingSeconds":12,"segmentCount":3}
        """.data(using: .utf8)!
        let decodedSpk = try JSONDecoder().decode(SpeakerProfile.self, from: legacySpeakerJSON)
        XCTAssertNil(decodedSpk.avatarSymbol)
        XCTAssertNil(decodedSpk.avatarImageFileName)

        // 2. Cross-recording VoicePersonRegistry propagates custom name & avatar to linked sessions
        let spkA = SpeakerProfile(
            id: "A",
            personId: "person-1",
            displayName: "Speaker A",
            voiceEstimate: .female,
            averagePitchHz: 218,
            speakingSeconds: 18,
            segmentCount: 4
        )
        let session = RecordingSession(
            id: "s-avatar-test",
            title: "Design Sync",
            duration: 60,
            speakers: [spkA],
            activitySamples: [],
            transcript: [TranscriptSegment(startTime: 1, endTime: 5, text: "Hello team", speakerId: "A", speakerLabel: "Speaker A")]
        )
        let customPerson = VoicePerson(
            id: "person-1",
            code: "P1",
            name: "Claire",
            voiceEstimate: .female,
            meanPitchHz: 218,
            avatarSymbol: "👩🏻",
            avatarImageFileName: "avatar-claire.jpg"
        )
        let reconciled = VoicePersonRegistry.reconcile(sessions: [session], existingPeople: [customPerson])
        XCTAssertEqual(reconciled.sessions[0].speakers[0].displayName, "Claire")
        XCTAssertEqual(reconciled.sessions[0].speakers[0].avatarSymbol, "👩🏻")
        XCTAssertEqual(reconciled.sessions[0].speakers[0].avatarImageFileName, "avatar-claire.jpg")
        XCTAssertEqual(reconciled.sessions[0].transcript[0].speakerLabel, "Claire")

        // 3. TimelineZoomMath clamping, anchor preservation & dynamic tick spacing
        XCTAssertEqual(TimelineZoomMath.clampScale(0.2), 1.0)
        XCTAssertEqual(TimelineZoomMath.clampScale(50.0), 12.0)

        let duration = 120.0
        let anchorTime = 60.0
        let leading = TimelineZoomMath.anchoredLeadingFraction(
            duration: duration,
            newScale: 4.0,
            anchorTime: anchorTime,
            anchorViewportFraction: 0.5
        )
        let win = TimelineZoomMath.visibleWindow(duration: duration, scale: 4.0, leadingFraction: leading)
        XCTAssertEqual(win.lowerBound, 45.0, accuracy: 0.01)
        XCTAssertEqual(win.upperBound, 75.0, accuracy: 0.01)

        let fullTicks = TimelineZoomMath.tickTimestamps(duration: duration, visibleStart: 0, visibleEnd: 120)
        let zoomedTicks = TimelineZoomMath.tickTimestamps(duration: duration, visibleStart: 45, visibleEnd: 55)
        XCTAssertGreaterThan(fullTicks.last! - fullTicks.first!, zoomedTicks.last! - zoomedTicks.first!)
        XCTAssertTrue(zoomedTicks.allSatisfy { $0 >= 45 && $0 <= 55 })
    }

    func testSpeakerHabitualLanguageBlendingAndRetroactiveCorrectionCandidates() {
        let ken = VoicePerson(
            id: "person-ken",
            code: "P1",
            name: "Ken",
            voiceEstimate: .male,
            meanPitchHz: 126,
            preferredLocales: ["ja-JP", "zh-TW"],
            languageUsageCounts: ["ja-JP": 12, "zh-TW": 4]
        )

        // Live voiceprint matches Ken by pitch & register
        let matched = VoicePersonRegistry.matchKnownPerson(pitchHz: 129, voiceEstimate: .male, in: [ken])
        XCTAssertEqual(matched?.id, "person-ken")

        // Case 1: Fresh conversation (no established context) -> Ken's habitual #1 (ja-JP) leads!
        let coldRanked = SpeakerLanguageContextEngine.rankedLocales(
            person: ken,
            recentSegments: [],
            fallbackPriorities: ["en-US", "zh-TW"]
        )
        XCTAssertEqual(coldRanked.first, "ja-JP")

        // Case 2: Ongoing English meeting (3 confirmed en-US turns) -> live meeting context lifts en-US to #1,
        // while keeping Ken's habitual ja-JP right behind at #2 for instant code-switching!
        let englishMeeting: [TranscriptSegment] = [
            TranscriptSegment(startTime: 0, endTime: 4, text: "Welcome everyone to the architecture review meeting today.", confidence: 0.94, speakerId: "B", speakerLabel: "Host", localeIdentifier: "en-US"),
            TranscriptSegment(startTime: 4.5, endTime: 8.5, text: "Let's walk through the audio latency benchmarks first.", confidence: 0.95, speakerId: "B", speakerLabel: "Host", localeIdentifier: "en-US"),
            TranscriptSegment(startTime: 9.0, endTime: 13.0, text: "We reduced the time to first word down to one second.", confidence: 0.93, speakerId: "B", speakerLabel: "Host", localeIdentifier: "en-US")
        ]
        let blendedRanked = SpeakerLanguageContextEngine.rankedLocales(
            person: ken,
            recentSegments: englishMeeting,
            fallbackPriorities: ["zh-TW", "en-US"]
        )
        XCTAssertEqual(blendedRanked[0], "en-US")
        XCTAssertEqual(blendedRanked[1], "ja-JP")

        // Case 3: Earlier segment #0 was mis-transcribed in zh-TW (garbled English) before context settled on en-US
        let mixedHistory: [TranscriptSegment] = [
            TranscriptSegment(startTime: 0.5, endTime: 4.5, text: "Hi everyone good morning welcome togleio alveolar developers", confidence: 0.54, speakerId: "A", speakerLabel: "Speaker A", localeIdentifier: "zh-TW"),
            TranscriptSegment(startTime: 5.0, endTime: 9.5, text: "It is great to have all of you with us here today at Shoreline.", confidence: 0.94, speakerId: "A", speakerLabel: "Speaker A", localeIdentifier: "en-US"),
            TranscriptSegment(startTime: 10.0, endTime: 14.5, text: "We have a few thousand developers joining the keynote stream.", confidence: 0.95, speakerId: "A", speakerLabel: "Speaker A", localeIdentifier: "en-US")
        ]
        let candidates = SpeakerLanguageContextEngine.retroactiveCorrectionCandidates(
            segments: mixedHistory,
            sessionLocale: "en-US",
            speakerHabitualLocales: [:],
            fallbackPriorities: ["zh-TW", "en-US"]
        )
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates[0].segment.id, mixedHistory[0].id)
        XCTAssertEqual(candidates[0].candidateLocales.first, "en-US")

        // Compact duration & relative+exact date formatting
        XCTAssertEqual(TimecodeFormatter.formatCompactDuration(0), "0s")
        XCTAssertEqual(TimecodeFormatter.formatCompactDuration(10.2), "10s")
        XCTAssertEqual(TimecodeFormatter.formatCompactDuration(60), "1m")
        XCTAssertEqual(TimecodeFormatter.formatCompactDuration(165), "2m 45s")
        XCTAssertEqual(TimecodeFormatter.formatCompactDuration(3660), "1h 01m")

        let now = Date(timeIntervalSince1970: 1_798_524_000)
        let fiveMinAgo = now.addingTimeInterval(-300)
        let enLabel = TimecodeFormatter.formatRelativeAndExactDate(fiveMinAgo, relativeTo: now, locale: Locale(identifier: "en_US"))
        let zhLabel = TimecodeFormatter.formatRelativeAndExactDate(fiveMinAgo, relativeTo: now, locale: Locale(identifier: "zh_Hant_TW"))
        XCTAssertTrue(enLabel.contains("·"))
        XCTAssertTrue(enLabel.contains("5"))
        XCTAssertTrue(zhLabel.contains("·"))
        XCTAssertTrue(zhLabel.contains("5"))

        // Verify original speaker restore metadata on TranscriptSegment
        var seg = TranscriptSegment(startTime: 0, endTime: 3, text: "Test", speakerId: "A", speakerLabel: "Speaker A")
        XCTAssertFalse(seg.canRestoreOriginalSpeaker)
        seg.originalSpeakerId = "A"
        seg.originalSpeakerLabel = "Speaker A"
        seg.speakerId = "B"
        seg.speakerLabel = "Speaker B"
        XCTAssertTrue(seg.canRestoreOriginalSpeaker)

        // Verify PlaybackSkipPlanner: .off vs .skipSilence (keeps movement) vs .speechOnly (skips movement & quiet)
        var samples: [ActivitySample] = []
        for i in 0..<60 {
            let t = Double(i) * 0.5 // 0...30s
            let kind: ActivityKind
            if t >= 2.0 && t <= 5.0 { kind = .speech }
            else if t >= 10.0 && t <= 13.0 { kind = .ambientMotion }
            else if t >= 20.0 && t <= 24.0 { kind = .speech }
            else { kind = .quiet }
            samples.append(ActivitySample(id: i, time: t, rmsDb: kind == .quiet ? -56 : -22, peakDb: -18, level: kind == .quiet ? 0.05 : 0.7, kind: kind))
        }
        let skipSession = RecordingSession(
            id: "s-skip-test",
            title: "Skip Test",
            duration: 30.0,
            activitySamples: samples,
            transcript: [
                TranscriptSegment(startTime: 2.0, endTime: 5.0, text: "First spoken part", kind: .speech),
                TranscriptSegment(startTime: 20.0, endTime: 24.0, text: "Second spoken part", kind: .speech)
            ]
        )
        // Normal mode never jumps
        XCTAssertNil(PlaybackSkipPlanner.nextJumpTarget(currentTime: 6.5, session: skipSession, mode: .off))
        // Inside speech never jumps
        XCTAssertNil(PlaybackSkipPlanner.nextJumpTarget(currentTime: 3.0, session: skipSession, mode: .speechOnly))
        // Skip Silence at 6.5s jumps to ambient movement at ~10.0s
        let silenceJump = PlaybackSkipPlanner.nextJumpTarget(currentTime: 6.5, session: skipSession, mode: .skipSilence)
        XCTAssertNotNil(silenceJump)
        XCTAssertEqual(silenceJump ?? 0, 9.85, accuracy: 0.35)
        // Speech Only at 6.5s skips right past BOTH quiet AND ambient movement straight to second speech at ~20.0s!
        let speechJump = PlaybackSkipPlanner.nextJumpTarget(currentTime: 6.5, session: skipSession, mode: .speechOnly)
        XCTAssertNotNil(speechJump)
        XCTAssertEqual(speechJump ?? 0, 19.85, accuracy: 0.35)
        // Trailing silence after last speech (at 26.0s) jumps cleanly to end (30.0s)
        XCTAssertEqual(PlaybackSkipPlanner.nextJumpTarget(currentTime: 26.0, session: skipSession, mode: .speechOnly), 30.0)

        // Verify real-time RecordingCompressionPreset storage & compression ratios across all 4 presets
        XCTAssertLessThan(RecordingCompressionPreset.ultraCompact.estimatedMegabytesPerHour, 15.0)
        XCTAssertGreaterThan(RecordingCompressionPreset.ultraCompact.compressionRatioVsRawPCM, 40.0)
        XCTAssertLessThan(RecordingCompressionPreset.voiceEfficient.estimatedMegabytesPerHour, 25.0)
        XCTAssertGreaterThan(RecordingCompressionPreset.voiceEfficient.compressionRatioVsRawPCM, 25.0)
        XCTAssertLessThan(RecordingCompressionPreset.balanced.estimatedMegabytesPerHour, 50.0)
        XCTAssertEqual(RecordingCompressionPreset.studioLossless.codecBadge, "ALAC")
        for lang in ReVoxL10n.allLanguages {
            for preset in RecordingCompressionPreset.allCases {
                XCTAssertFalse(ReVoxL10n.compressionTitle(preset, language: lang).isEmpty)
            }
        }
    }
}
