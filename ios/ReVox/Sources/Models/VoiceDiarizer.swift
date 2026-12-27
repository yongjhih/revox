import Foundation

/// Offline, on-device acoustic speaker diarizer (Speaker A, B, C...) with vocal pitch (F0)
/// estimation for male/female/neutral vocal register grouping and participant counting.
public final class VoiceDiarizer {
    public struct AcousticObservation: Sendable {
        public let pitchHz: Double
        public let brightness: Double   // zero-crossing / spectral brightness proxy (0...1)
        public let duration: Double

        public init(pitchHz: Double, brightness: Double, duration: Double) {
            self.pitchHz = pitchHz
            self.brightness = brightness
            self.duration = duration
        }
    }

    public struct ClusterState: Sendable {
        public let id: String
        public var meanPitchHz: Double
        public var meanBrightness: Double
        public var totalDuration: Double
        public var observationCount: Int
    }

    private var clusters: [ClusterState] = []
    private let maxSpeakers: Int

    public init(maxSpeakers: Int = 12) {
        self.maxSpeakers = max(1, min(maxSpeakers, 26))
    }

    public func reset() {
        clusters.removeAll()
    }

    /// Estimate fundamental frequency (F0 in Hz) from mono PCM float samples via normalized autocorrelation.
    /// Returns nil when signal is unvoiced or below vocal pitch range (75 Hz – 340 Hz).
    public static func estimatePitchHz(samples: [Float], sampleRate: Double) -> Double? {
        guard samples.count >= 512, sampleRate >= 8000 else { return nil }
        let n = min(samples.count, 2048)

        // Remove DC offset and measure energy
        var mean: Double = 0
        for i in 0..<n { mean += Double(samples[i]) }
        mean /= Double(n)

        var centered = [Double](repeating: 0, count: n)
        var energy: Double = 0
        for i in 0..<n {
            let v = Double(samples[i]) - mean
            centered[i] = v
            energy += v * v
        }
        guard energy > 1e-5 else { return nil }

        let minLag = max(8, Int(sampleRate / 340.0))
        let maxLag = min(n / 2, Int(sampleRate / 75.0))
        guard minLag < maxLag else { return nil }

        var bestLag = -1
        var bestCorr: Double = 0

        for lag in minLag...maxLag {
            var num: Double = 0
            var denomA: Double = 0
            var denomB: Double = 0
            let limit = n - lag
            for i in 0..<limit {
                let a = centered[i]
                let b = centered[i + lag]
                num += a * b
                denomA += a * a
                denomB += b * b
            }
            let denom = sqrt(denomA * denomB)
            guard denom > 1e-9 else { continue }
            let corr = num / denom
            if corr > bestCorr {
                bestCorr = corr
                bestLag = lag
            }
        }

        // Require clear periodicity so ambient knocks/rustling aren't misclassified as voiced pitch
        guard bestLag > 0, bestCorr >= 0.45 else { return nil }
        let freq = sampleRate / Double(bestLag)
        return (freq >= 75.0 && freq <= 340.0) ? freq : nil
    }

    /// Acoustic vocal register estimate from fundamental frequency (F0).
    /// Clearly represents acoustic pitch-band classification (male <165Hz, female >185Hz, overlap neutral).
    public static func classifyVoiceEstimate(pitchHz: Double) -> VoiceGenderEstimate {
        guard pitchHz >= 75.0 && pitchHz <= 340.0 else { return .neutral }
        if pitchHz < 165.0 {
            return .male
        } else if pitchHz > 185.0 {
            return .female
        } else {
            return .neutral
        }
    }

    /// Assign an incoming speech observation to an existing speaker cluster (A, B, C...) or create a new one.
    @discardableResult
    public func observe(_ obs: AcousticObservation) -> SpeakerProfile {
        let clampedPitch = min(max(obs.pitchHz, 80.0), 330.0)
        let clampedBrightness = min(max(obs.brightness, 0.0), 1.0)
        let duration = max(0.1, obs.duration)

        var bestIndex: Int?
        var bestDistance = Double.greatestFiniteMagnitude

        for (index, cluster) in clusters.enumerated() {
            // Semitone distance in pitch space + weighted spectral brightness difference
            let semitoneDiff = abs(12.0 * log2(clampedPitch / max(cluster.meanPitchHz, 1.0)))
            let brightnessDiff = abs(clampedBrightness - cluster.meanBrightness) * 10.0
            let distance = semitoneDiff + brightnessDiff * 0.45
            if distance < bestDistance {
                bestDistance = distance
                bestIndex = index
            }
        }

        // ~2.8 semitones threshold separates distinct voices cleanly without over-splitting one speaker
        if let idx = bestIndex, bestDistance <= 2.8 || clusters.count >= maxSpeakers {
            var c = clusters[idx]
            let count = Double(c.observationCount)
            c.meanPitchHz = (c.meanPitchHz * count + clampedPitch) / (count + 1.0)
            c.meanBrightness = (c.meanBrightness * count + clampedBrightness) / (count + 1.0)
            c.totalDuration += duration
            c.observationCount += 1
            clusters[idx] = c
            return Self.toProfile(c)
        } else {
            let letter = Self.speakerLetter(for: clusters.count)
            let created = ClusterState(
                id: letter,
                meanPitchHz: clampedPitch,
                meanBrightness: clampedBrightness,
                totalDuration: duration,
                observationCount: 1
            )
            clusters.append(created)
            return Self.toProfile(created)
        }
    }

    public func currentSpeakers() -> [SpeakerProfile] {
        clusters.map(Self.toProfile)
    }

    private static func toProfile(_ cluster: ClusterState) -> SpeakerProfile {
        SpeakerProfile(
            id: cluster.id,
            displayName: "Speaker \(cluster.id)",
            voiceEstimate: classifyVoiceEstimate(pitchHz: cluster.meanPitchHz),
            averagePitchHz: (cluster.meanPitchHz * 10).rounded() / 10,
            speakingSeconds: (cluster.totalDuration * 10).rounded() / 10,
            segmentCount: cluster.observationCount
        )
    }

    public static func speakerLetter(for index: Int) -> String {
        let clamped = max(0, min(index, 25))
        let scalar = UnicodeScalar(65 + clamped)!
        return String(scalar)
    }
}
