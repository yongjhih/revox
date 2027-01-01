import Foundation
import XCTest
@testable import ReVoxCore

final class AcousticAndVTTTests: XCTestCase {
    func testAcousticClassifierSeparatesQuietSpeechAndPercussiveMovement() {
        let sr = 16000.0
        let frameLen = Int(sr * 0.2)
        let classifier = AcousticActivityClassifier()

        // 1. Quiet floor (~ -58 dBFS)
        let quiet = (0..<frameLen).map { i in Float(sin(Double(i) * 0.3) * 0.001) }
        XCTAssertEqual(classifier.classify(samples: quiet, sampleRate: sr).kind, .quiet)

        // 2. Voiced human speech (190 Hz + 2nd & 3rd vocal harmonics -> strong voicing + voice-band energy)
        let voiced: [Float] = (0..<frameLen).map { i in
            let t = Double(i) / sr
            let h1 = 0.28 * sin(2.0 * Double.pi * 190.0 * t)
            let h2 = 0.16 * sin(2.0 * Double.pi * 570.0 * t)
            let h3 = 0.10 * sin(2.0 * Double.pi * 1140.0 * t)
            return Float(h1 + h2 + h3)
        }
        let speechDec = classifier.classify(samples: voiced, sampleRate: sr)
        XCTAssertEqual(speechDec.kind, .speech)
        XCTAssertGreaterThan(speechDec.voicing, 0.7)
        XCTAssertNotNil(speechDec.pitchHz)

        // Let speech hangover expire over 4 quiet frames (0.8s)
        for _ in 0..<4 {
            _ = classifier.classify(samples: quiet, sampleRate: sr)
        }
        XCTAssertEqual(classifier.classify(samples: quiet, sampleRate: sr).kind, .quiet)

        // 3. Sharp percussive knock (high crest factor, non-harmonic noise burst) -> Movement, NOT speech
        var rng: UInt64 = 99
        var knock = [Float](repeating: 0, count: frameLen)
        for i in 0..<Int(0.025 * sr) {
            rng = rng &* 6364136223846793005 &+ 1
            let n = Float(Double((rng >> 33) & 0x7fffffff) / Double(0x7fffffff) * 2.0 - 1.0)
            let env = Float(exp(-Double(i) / (0.006 * sr)))
            knock[i] = n * 0.6 * env
        }
        let motionDec = classifier.classify(samples: knock, sampleRate: sr)
        XCTAssertEqual(motionDec.kind, .ambientMotion)
    }

    func testParsesRealGoogleKeynoteVTTWithEntitiesAndMidCueSpeakerChanges() {
        let vtt = """
        WEBVTT
        Kind: captions
        Language: en

        00:00:00.000 --> 00:00:01.520
        [Cheers and Applause].
        &gt;&gt;WOMAN: Google’s ambitions in&nbsp;

        00:00:01.520 --> 00:00:03.880
        artificial intelligence.
        &gt;&gt;MAN: Google launches Gemini,&nbsp;

        00:01:47.480 --> 00:01:56.098
        &gt;&gt;SUNDAR PICHAI:&nbsp;&nbsp;Hi, everyone.
        Good morning.&nbsp;
        """

        let segs = YouTubeInputImporter.parseTimedTranscript(vtt)
        XCTAssertTrue(segs.contains(where: { $0.kind == .ambientMotion && $0.text.contains("Cheers and Applause") }))
        XCTAssertTrue(segs.contains(where: { $0.speakerLabel == "Woman" && $0.voiceEstimate == .female }))
        XCTAssertTrue(segs.contains(where: { $0.speakerLabel == "Man" && $0.voiceEstimate == .male && $0.text.contains("Gemini") }))
        XCTAssertTrue(segs.contains(where: { $0.speakerLabel == "Sundar Pichai" && $0.text.contains("Hi, everyone.") }))
        XCTAssertFalse(segs.contains(where: { $0.text.contains("&gt;") || $0.text.contains("&nbsp;") }))
    }
}
