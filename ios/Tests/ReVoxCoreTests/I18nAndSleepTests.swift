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

        // All 5 UI languages have localized labels
        for lang: AppUILanguage in [.en, .zhTW, .zhCN, .ja, .ko] {
            XCTAssertFalse(ReVoxL10n.text("record.start", language: lang).isEmpty)
            XCTAssertFalse(ReVoxL10n.text("sleep.title", language: lang).isEmpty)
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
}
