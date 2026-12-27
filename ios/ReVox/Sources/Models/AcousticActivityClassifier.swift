import Foundation

/// Real-world Voice Activity & Ambient Movement Detector (VAD) shared by live capture,
/// offline file analysis, and automated real-audio self-tests.
///
/// Combines four acoustic cues instead of naive single-buffer SNR:
/// 1. Slow-tracking adaptive noise floor (never creeps up during continuous speech)
/// 2. Voice-band energy ratio (300–3400 Hz via 2nd-order Biquad bandpass)
/// 3. Harmonic periodicity / voicing strength (normalized autocorrelation peak in 75–380 Hz)
/// 4. Temporal hangover (600ms speech hold so inter-syllable pauses don't flicker to quiet/motion)
public final class AcousticActivityClassifier {
    public struct FrameDecision: Sendable {
        public let rmsDb: Double
        public let peakDb: Double
        public let level: Double
        public let zcr: Double
        public let voiceBandRatio: Double
        public let voicing: Double
        public let pitchHz: Double?
        public let kind: ActivityKind
    }

    private var noiseFloorDb: Double = -52.0
    private var speechHangoverRemaining: Double = 0.0
    private var motionHangoverRemaining: Double = 0.0
    private var observedFrames: Int = 0

    public init(initialNoiseFloorDb: Double = -52.0) {
        self.noiseFloorDb = initialNoiseFloorDb
    }

    public func reset(initialNoiseFloorDb: Double = -52.0) {
        self.noiseFloorDb = initialNoiseFloorDb
        self.speechHangoverRemaining = 0.0
        self.motionHangoverRemaining = 0.0
        self.observedFrames = 0
    }

    /// Classifies a contiguous mono PCM frame (ideally 100–250ms so zero audio is dropped).
    public func classify(samples: [Float], sampleRate: Double) -> FrameDecision {
        guard !samples.isEmpty, sampleRate >= 8000 else {
            return FrameDecision(
                rmsDb: -60, peakDb: -60, level: 0.04, zcr: 0,
                voiceBandRatio: 0, voicing: 0, pitchHz: nil, kind: .quiet
            )
        }

        let n = samples.count
        let frameDuration = Double(n) / sampleRate

        // 1. Remove DC offset and compute full-band RMS, Peak, ZCR
        var mean: Double = 0
        for s in samples { mean += Double(s) }
        mean /= Double(n)

        var sumSq: Double = 0
        var peak: Double = 0
        var zeroCrossings = 0
        var prev = Double(samples[0]) - mean

        for i in 0..<n {
            let x = Double(samples[i]) - mean
            let a = abs(x)
            if a > peak { peak = a }
            sumSq += x * x
            if (x >= 0 && prev < 0) || (x < 0 && prev >= 0) {
                zeroCrossings += 1
            }
            prev = x
        }

        let rms = sqrt(sumSq / Double(n))
        let rmsDb = max(-60.0, 20.0 * log10(max(rms, 1e-6)))
        let peakDb = max(-60.0, 20.0 * log10(max(peak, 1e-6)))
        let crestFactor = peakDb - rmsDb
        let zcr = Double(zeroCrossings) / Double(n)

        // 2. Voice-band (300–3400 Hz) energy ratio using a lightweight 2nd-order Biquad bandpass
        let voiceBandRatio = Self.computeVoiceBandRatio(samples: samples, mean: mean, totalEnergy: sumSq, sampleRate: sampleRate)

        // 3. Harmonic voicing score + F0 pitch over a >=40ms analysis window (downsampled to <=16kHz for speed & accuracy)
        let voicingResult = rmsDb > -46.0
            ? Self.computeVoicingAndPitch(samples: samples, sampleRate: sampleRate)
            : (voicing: 0.0, pitchHz: Optional<Double>.none)

        // 4. Adaptive noise floor: drops quickly on quiet frames, rises very slowly ONLY when clearly non-speech
        observedFrames += 1
        if observedFrames == 1 {
            noiseFloorDb = min(-34.0, max(-58.0, rmsDb))
        } else if rmsDb < noiseFloorDb {
            noiseFloorDb = noiseFloorDb * 0.72 + rmsDb * 0.28
        } else if rmsDb < noiseFloorDb + 4.5 && voicingResult.voicing < 0.35 {
            noiseFloorDb = min(-32.0, noiseFloorDb * 0.97 + rmsDb * 0.03)
        }

        let snr = rmsDb - noiseFloorDb
        let normalizedLevel = min(max((rmsDb + 60.0) / 52.0, 0.04), 1.0)

        // 5. Speech vs Ambient Movement vs Quiet decision with hangover smoothing
        // Note: Mandarin & female voices frequently reach 460 Hz on rising tones and contain unvoiced
        // sibilants (sh/x/s/q) with higher ZCR (up to 0.42) and moderate crest factor (< 12.5 dB).
        // Sharp percussive movements (knocks/claps/doors) have high crest factor (>= 12.0 dB) and low voicing (< 0.34).
        let strongHarmonicSpeech = snr >= 8.0
            && rmsDb > -44.0
            && (voicingResult.voicing >= 0.62 || (voicingResult.voicing >= 0.36 && voiceBandRatio >= 0.25))
            && zcr >= 0.008 && zcr <= 0.38
            && crestFactor < 14.0

        let unvoicedFricativeSpeech = snr >= 10.5
            && rmsDb > -40.0
            && voiceBandRatio >= 0.45
            && zcr >= 0.020 && zcr <= 0.42
            && crestFactor < 9.5

        let isTransientOrAmbient = (crestFactor >= 14.0 && snr >= 6.0 && rmsDb > -43.0)
            || (crestFactor >= 10.5 && snr >= 6.0 && rmsDb > -43.0 && voicingResult.voicing < 0.38)
            || (snr >= 8.5 && rmsDb > -41.0 && voicingResult.voicing < 0.30 && voiceBandRatio < 0.42)

        let kind: ActivityKind
        if strongHarmonicSpeech || unvoicedFricativeSpeech {
            kind = .speech
            speechHangoverRemaining = 0.65
            motionHangoverRemaining = 0
        } else if speechHangoverRemaining > 0 && rmsDb > noiseFloorDb + 3.0 && rmsDb > -48.0 {
            // Keep continuous speech smooth across brief inter-word / inter-syllable dips
            kind = .speech
            speechHangoverRemaining = max(0, speechHangoverRemaining - frameDuration)
        } else {
            speechHangoverRemaining = max(0, speechHangoverRemaining - frameDuration)
            if isTransientOrAmbient {
                kind = .ambientMotion
                motionHangoverRemaining = 0.22
            } else if motionHangoverRemaining > 0 && snr >= 4.5 && rmsDb > -45.0 {
                kind = .ambientMotion
                motionHangoverRemaining = max(0, motionHangoverRemaining - frameDuration)
            } else {
                motionHangoverRemaining = 0
                kind = .quiet
            }
        }

        return FrameDecision(
            rmsDb: (rmsDb * 10).rounded() / 10,
            peakDb: (peakDb * 10).rounded() / 10,
            level: (normalizedLevel * 1000).rounded() / 1000,
            zcr: zcr,
            voiceBandRatio: voiceBandRatio,
            voicing: voicingResult.voicing,
            pitchHz: kind == .speech ? voicingResult.pitchHz : nil,
            kind: kind
        )
    }

    /// Computes fraction of frame energy within human speech band (center ~1150 Hz, Q=0.65 -> ~300–3400 Hz).
    public static func computeVoiceBandRatio(
        samples: [Float],
        mean: Double,
        totalEnergy: Double,
        sampleRate: Double
    ) -> Double {
        guard totalEnergy > 1e-10 else { return 0 }
        let fc = min(850.0, sampleRate * 0.25)
        let q = 0.48
        let w0 = 2.0 * .pi * fc / sampleRate
        let alpha = sin(w0) / (2.0 * q)
        let cosW0 = cos(w0)
        let a0 = 1.0 + alpha
        let b0 = alpha / a0
        let b1 = 0.0
        let b2 = -alpha / a0
        let a1 = (-2.0 * cosW0) / a0
        let a2 = (1.0 - alpha) / a0

        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        var bandEnergy = 0.0
        for s in samples {
            let x0 = Double(s) - mean
            let y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            bandEnergy += y0 * y0
            x2 = x1; x1 = x0
            y2 = y1; y1 = y0
        }
        return min(1.0, max(0.0, bandEnergy / totalEnergy))
    }

    /// Computes normalized autocorrelation voicing peak [0, 1] and fundamental pitch Hz in 75–380 Hz.
    public static func computeVoicingAndPitch(
        samples: [Float],
        sampleRate: Double
    ) -> (voicing: Double, pitchHz: Double?) {
        // Decimate to ~8–16 kHz so 48 kHz live captures analyze a full >=45ms window fast
        let stride = max(1, Int((sampleRate / 16000.0).rounded()))
        let effRate = sampleRate / Double(stride)
        let maxPoints = min(1024, samples.count / stride)
        guard maxPoints >= 200 else { return (0, nil) }

        // Center analysis window around the peak-energy sample so transient knocks or short syllables
        // at the edge of a 200ms buffer are analyzed accurately, and remove LOCAL mean to prevent DC false voicing.
        var peakIdx = samples.count / 2
        var maxAbs: Float = 0
        for i in 0..<samples.count {
            let a = abs(samples[i])
            if a > maxAbs {
                maxAbs = a
                peakIdx = i
            }
        }
        let span = maxPoints * stride
        let startSample = min(max(0, peakIdx - span / 2), max(0, samples.count - span))
        var x = [Double](repeating: 0, count: maxPoints)
        var localMean = 0.0
        for i in 0..<maxPoints {
            let v = Double(samples[startSample + i * stride])
            x[i] = v
            localMean += v
        }
        localMean /= Double(maxPoints)
        var energy = 0.0
        for i in 0..<maxPoints {
            x[i] -= localMean
            energy += x[i] * x[i]
        }
        guard energy > 1e-6 else { return (0, nil) }

        let minLag = max(8, Int(effRate / 480.0))
        let maxLag = min(maxPoints / 2, Int(effRate / 75.0))
        guard maxLag > minLag else { return (0, nil) }

        var bestLag = 0
        var bestCorr = 0.0

        for lag in minLag...maxLag {
            let limit = maxPoints - lag
            var dot = 0.0
            var e1 = 0.0
            var e2 = 0.0
            for i in 0..<limit {
                let a = x[i]
                let b = x[i + lag]
                dot += a * b
                e1 += a * a
                e2 += b * b
            }
            let denom = sqrt(e1 * e2)
            if denom > 1e-9 {
                let corr = dot / denom
                if corr > bestCorr {
                    bestCorr = corr
                    bestLag = lag
                }
            }
        }

        let pitch: Double? = (bestLag > 0 && bestCorr >= 0.35) ? (effRate / Double(bestLag)) : nil
        return (min(1.0, max(0.0, bestCorr)), pitch)
    }
}
