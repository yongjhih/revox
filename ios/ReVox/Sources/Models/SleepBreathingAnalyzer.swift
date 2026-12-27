import Foundation

public enum SnoreIntensity: String, Codable, CaseIterable, Sendable {
    case mild
    case moderate
    case loud

    public var label: String {
        switch self {
        case .mild: return "Mild"
        case .moderate: return "Moderate"
        case .loud: return "Loud"
        }
    }
}

public struct SnoreEvent: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let startTime: Double
    public let endTime: Double
    public let peakDb: Double
    public let lowBandRatio: Double
    public let intensity: SnoreIntensity

    public var duration: Double { max(0, endTime - startTime) }

    public init(
        id: String = UUID().uuidString,
        startTime: Double,
        endTime: Double,
        peakDb: Double,
        lowBandRatio: Double,
        intensity: SnoreIntensity
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.peakDb = peakDb
        self.lowBandRatio = lowBandRatio
        self.intensity = intensity
    }
}

public enum BreathingPauseSeverity: String, Codable, CaseIterable, Sendable {
    case notice
    case elevated

    public var label: String {
        switch self {
        case .notice: return "Pause ≥10s"
        case .elevated: return "Pause + Recovery Gasp"
        }
    }
}

/// Acoustic indicator of a prolonged breathing pause (>= 10s quiet gap flanked by snoring / recovery gasp).
/// Wellness acoustic heuristic only — not a medical sleep apnea diagnosis.
public struct BreathingPauseEvent: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let startTime: Double
    public let endTime: Double
    public let durationSeconds: Double
    public let followedByRecoveryGasp: Bool
    public let recoveryPeakDb: Double?
    public let severity: BreathingPauseSeverity

    public init(
        id: String = UUID().uuidString,
        startTime: Double,
        endTime: Double,
        durationSeconds: Double,
        followedByRecoveryGasp: Bool,
        recoveryPeakDb: Double? = nil,
        severity: BreathingPauseSeverity
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.durationSeconds = durationSeconds
        self.followedByRecoveryGasp = followedByRecoveryGasp
        self.recoveryPeakDb = recoveryPeakDb
        self.severity = severity
    }
}

public struct SleepBreathingSummary: Codable, Hashable, Sendable {
    public let snoreEvents: [SnoreEvent]
    public let breathingPauses: [BreathingPauseEvent]
    public let totalSnoreSeconds: Double
    public let longestPauseSeconds: Double
    public let pausesPerHour: Double

    public var snoreCount: Int { snoreEvents.count }
    public var pauseCount: Int { breathingPauses.count }
    public var hasFindings: Bool { !snoreEvents.isEmpty || !breathingPauses.isEmpty }

    public init(
        snoreEvents: [SnoreEvent],
        breathingPauses: [BreathingPauseEvent],
        totalSnoreSeconds: Double,
        longestPauseSeconds: Double,
        pausesPerHour: Double
    ) {
        self.snoreEvents = snoreEvents
        self.breathingPauses = breathingPauses
        self.totalSnoreSeconds = totalSnoreSeconds
        self.longestPauseSeconds = longestPauseSeconds
        self.pausesPerHour = pausesPerHour
    }
}

/// Real-time & offline acoustic Snoring and Breathing-Pause (>=10s apnea-indicator) analyzer.
///
/// Detection physics:
/// - Snoring concentrates energy in the low palatal flutter band (40–450 Hz, `lowBandRatio >= 0.48`),
///   with low ZCR (`<= 0.14`) and characteristic breath durations (`0.45s – 4.0s`).
/// - Possible breathing pauses (AASM >=10s acoustic heuristic) are prolonged quiet intervals (`10s – 90s`)
///   following active snoring, flagged as `.elevated` when terminated by a sharp recovery gasp / loud snort.
public final class SleepBreathingAnalyzer {
    public struct SnoreFrame: Sendable {
        public let time: Double
        public let duration: Double
        public let rmsDb: Double
        public let peakDb: Double
        public let lowBandRatio: Double
        public let zcr: Double
        public let isSnoreCandidate: Bool
    }

    private var frames: [SnoreFrame] = []
    private var noiseFloorDb: Double = -54.0

    public init() {}

    public func reset() {
        frames.removeAll(keepingCapacity: true)
        noiseFloorDb = -54.0
    }

    @discardableResult
    public func observe(samples: [Float], sampleRate: Double, timestamp: Double) -> SnoreFrame {
        guard !samples.isEmpty, sampleRate >= 8000 else {
            let empty = SnoreFrame(time: timestamp, duration: 0.2, rmsDb: -60, peakDb: -60, lowBandRatio: 0, zcr: 0, isSnoreCandidate: false)
            frames.append(empty)
            return empty
        }

        let n = samples.count
        let dur = Double(n) / sampleRate
        var mean = 0.0
        for s in samples { mean += Double(s) }
        mean /= Double(n)

        var sumSq = 0.0
        var peak = 0.0
        var zc = 0
        var prev = Double(samples[0]) - mean
        for i in 0..<n {
            let x = Double(samples[i]) - mean
            let a = abs(x)
            if a > peak { peak = a }
            sumSq += x * x
            if (x >= 0 && prev < 0) || (x < 0 && prev >= 0) { zc += 1 }
            prev = x
        }

        let rms = sqrt(sumSq / Double(n))
        let rmsDb = max(-60.0, 20.0 * log10(max(rms, 1e-6)))
        let peakDb = max(-60.0, 20.0 * log10(max(peak, 1e-6)))
        let zcr = Double(zc) / Double(n)
        let lowBandRatio = Self.computeLowBandRatio(samples: samples, mean: mean, totalEnergy: sumSq, sampleRate: sampleRate)

        if frames.isEmpty {
            noiseFloorDb = min(-36.0, max(-58.0, rmsDb))
        } else if rmsDb < noiseFloorDb {
            noiseFloorDb = noiseFloorDb * 0.78 + rmsDb * 0.22
        } else if rmsDb < noiseFloorDb + 3.5 {
            noiseFloorDb = min(-35.0, noiseFloorDb * 0.97 + rmsDb * 0.03)
        }

        let snr = rmsDb - noiseFloorDb
        // Snoring signature: strong low-frequency palatal flutter (<450 Hz), low ZCR, above quiet floor
        let isSnore = snr >= 7.0
            && rmsDb > -44.0
            && lowBandRatio >= 0.48
            && zcr <= 0.14

        let frame = SnoreFrame(
            time: timestamp,
            duration: dur,
            rmsDb: (rmsDb * 10).rounded() / 10,
            peakDb: (peakDb * 10).rounded() / 10,
            lowBandRatio: lowBandRatio,
            zcr: zcr,
            isSnoreCandidate: isSnore
        )
        frames.append(frame)
        return frame
    }

    public func buildSummary(totalDuration: Double) -> SleepBreathingSummary {
        // 1. Group contiguous snore candidate frames (bridging tiny <= 0.45s gaps) into SnoreEvents
        var snores: [SnoreEvent] = []
        var activeStart: Double? = nil
        var activeEnd: Double = 0
        var activePeakDb: Double = -60
        var lowBandSum: Double = 0
        var activeCount = 0

        func flushSnore() {
            guard let start = activeStart else { return }
            let dur = activeEnd - start
            if dur >= 0.45 && dur <= 5.0 {
                let intensity: SnoreIntensity
                if activePeakDb >= -14.0 {
                    intensity = .loud
                } else if activePeakDb >= -24.0 {
                    intensity = .moderate
                } else {
                    intensity = .mild
                }
                snores.append(SnoreEvent(
                    id: "snore-\(snores.count)",
                    startTime: (start * 10).rounded() / 10,
                    endTime: (activeEnd * 10).rounded() / 10,
                    peakDb: (activePeakDb * 10).rounded() / 10,
                    lowBandRatio: ((lowBandSum / Double(max(1, activeCount))) * 100).rounded() / 100,
                    intensity: intensity
                ))
            }
            activeStart = nil
            activePeakDb = -60
            lowBandSum = 0
            activeCount = 0
        }

        for f in frames {
            if f.isSnoreCandidate {
                if let _ = activeStart {
                    if f.time - activeEnd <= 0.45 {
                        activeEnd = f.time + f.duration
                        activePeakDb = max(activePeakDb, f.peakDb)
                        lowBandSum += f.lowBandRatio
                        activeCount += 1
                    } else {
                        flushSnore()
                        activeStart = f.time
                        activeEnd = f.time + f.duration
                        activePeakDb = f.peakDb
                        lowBandSum = f.lowBandRatio
                        activeCount = 1
                    }
                } else {
                    activeStart = f.time
                    activeEnd = f.time + f.duration
                    activePeakDb = f.peakDb
                    lowBandSum = f.lowBandRatio
                    activeCount = 1
                }
            } else if activeStart != nil, f.time - activeEnd > 0.45 {
                flushSnore()
            }
        }
        flushSnore()

        // 2. Detect possible breathing pauses (>= 10.0s quiet gap following snoring, <= 90s)
        var pauses: [BreathingPauseEvent] = []
        if snores.count >= 2 {
            for i in 0..<(snores.count - 1) {
                let prevSnore = snores[i]
                let nextSnore = snores[i + 1]
                let gapStart = prevSnore.endTime
                let gapEnd = nextSnore.startTime
                let gapDuration = gapEnd - gapStart

                guard gapDuration >= 10.0 && gapDuration <= 90.0 else { continue }

                // Verify the gap is genuinely quiet (not active conversation!)
                let gapFrames = frames.filter { $0.time >= gapStart + 0.4 && $0.time <= gapEnd - 0.4 }
                let quietFrames = gapFrames.filter { $0.rmsDb < noiseFloorDb + 6.5 }
                let quietRatio = gapFrames.isEmpty ? 1.0 : Double(quietFrames.count) / Double(gapFrames.count)
                guard quietRatio >= 0.80 else { continue }

                // Check for loud recovery gasp / snort right at pause termination (within 2.5s)
                let recoveryWindow = frames.filter { $0.time >= gapEnd - 0.3 && $0.time <= gapEnd + 2.5 }
                let recoveryPeak = recoveryWindow.map(\.peakDb).max() ?? nextSnore.peakDb
                let hasRecoveryGasp = recoveryPeak >= -16.0 || (recoveryPeak - noiseFloorDb >= 28.0) || nextSnore.intensity == .loud

                pauses.append(BreathingPauseEvent(
                    id: "pause-\(pauses.count)",
                    startTime: (gapStart * 10).rounded() / 10,
                    endTime: (gapEnd * 10).rounded() / 10,
                    durationSeconds: (gapDuration * 10).rounded() / 10,
                    followedByRecoveryGasp: hasRecoveryGasp,
                    recoveryPeakDb: (recoveryPeak * 10).rounded() / 10,
                    severity: hasRecoveryGasp ? .elevated : .notice
                ))
            }
        }

        let totalSnoreSec = snores.reduce(0.0) { $0 + $1.duration }
        let longestPause = pauses.map(\.durationSeconds).max() ?? 0
        let hours = max(totalDuration / 3600.0, 1.0 / 60.0)
        let perHour = totalDuration >= 60.0 ? ((Double(pauses.count) / hours) * 10).rounded() / 10 : Double(pauses.count)

        return SleepBreathingSummary(
            snoreEvents: snores,
            breathingPauses: pauses,
            totalSnoreSeconds: (totalSnoreSec * 10).rounded() / 10,
            longestPauseSeconds: (longestPause * 10).rounded() / 10,
            pausesPerHour: perHour
        )
    }

    /// Convenience offline PCM analyzer (200ms frame step).
    public static func analyzePCM(samples: [Float], sampleRate: Double) -> SleepBreathingSummary {
        let analyzer = SleepBreathingAnalyzer()
        let step = max(160, Int(sampleRate * 0.2))
        var idx = 0
        while idx < samples.count {
            let end = min(samples.count, idx + step)
            let slice = Array(samples[idx..<end])
            analyzer.observe(samples: slice, sampleRate: sampleRate, timestamp: Double(idx) / sampleRate)
            idx += step
        }
        return analyzer.buildSummary(totalDuration: Double(samples.count) / max(1, sampleRate))
    }

    /// Fallback timeline-based on-demand scan for sessions without a local PCM file on disk
    /// (e.g. remote metadata or sample sessions).
    public static func analyzeActivityTimeline(
        samples: [ActivitySample],
        duration: Double
    ) -> SleepBreathingSummary {
        guard !samples.isEmpty else {
            return SleepBreathingSummary(
                snoreEvents: [],
                breathingPauses: [],
                totalSnoreSeconds: 0,
                longestPauseSeconds: 0,
                pausesPerHour: 0
            )
        }

        let step = samples.count > 1 ? max(0.2, samples[1].time - samples[0].time) : 0.5
        var snores: [SnoreEvent] = []
        var activeStart: Double? = nil
        var activeEnd: Double = 0
        var activePeakDb: Double = -60

        func flush() {
            guard let start = activeStart else { return }
            let dur = activeEnd - start
            if dur >= 0.45 && dur <= 5.5 {
                let intensity: SnoreIntensity = activePeakDb >= -14 ? .loud : (activePeakDb >= -24 ? .moderate : .mild)
                snores.append(SnoreEvent(
                    id: "snore-tl-\(snores.count)",
                    startTime: (start * 10).rounded() / 10,
                    endTime: (activeEnd * 10).rounded() / 10,
                    peakDb: (activePeakDb * 10).rounded() / 10,
                    lowBandRatio: 0.65,
                    intensity: intensity
                ))
            }
            activeStart = nil
            activePeakDb = -60
        }

        for s in samples {
            // Non-speech rhythmic acoustic bursts (ambientMotion) are treated as snore candidates in timeline fallback
            if s.kind == .ambientMotion && s.rmsDb > -42.0 {
                if activeStart == nil {
                    activeStart = s.time
                    activeEnd = s.time + step
                    activePeakDb = s.peakDb
                } else if s.time - activeEnd <= 0.6 {
                    activeEnd = s.time + step
                    activePeakDb = max(activePeakDb, s.peakDb)
                } else {
                    flush()
                    activeStart = s.time
                    activeEnd = s.time + step
                    activePeakDb = s.peakDb
                }
            } else if activeStart != nil && s.time - activeEnd > 0.6 {
                flush()
            }
        }
        flush()

        var pauses: [BreathingPauseEvent] = []
        if snores.count >= 2 {
            for i in 0..<(snores.count - 1) {
                let gapStart = snores[i].endTime
                let gapEnd = snores[i + 1].startTime
                let gapDur = gapEnd - gapStart
                guard gapDur >= 10.0 && gapDur <= 90.0 else { continue }
                let inGap = samples.filter { $0.time >= gapStart + 0.4 && $0.time <= gapEnd - 0.4 }
                let quietCount = inGap.filter { $0.kind == .quiet }.count
                let quietRatio = inGap.isEmpty ? 1.0 : Double(quietCount) / Double(inGap.count)
                guard quietRatio >= 0.80 else { continue }
                let nextPeak = snores[i + 1].peakDb
                let hasGasp = nextPeak >= -16.0 || snores[i + 1].intensity == .loud
                pauses.append(BreathingPauseEvent(
                    id: "pause-tl-\(pauses.count)",
                    startTime: (gapStart * 10).rounded() / 10,
                    endTime: (gapEnd * 10).rounded() / 10,
                    durationSeconds: (gapDur * 10).rounded() / 10,
                    followedByRecoveryGasp: hasGasp,
                    recoveryPeakDb: nextPeak,
                    severity: hasGasp ? .elevated : .notice
                ))
            }
        }

        let totalSnore = snores.reduce(0.0) { $0 + $1.duration }
        let longestPause = pauses.map(\.durationSeconds).max() ?? 0
        let hours = max(duration / 3600.0, 1.0 / 60.0)
        let perHour = duration >= 60.0 ? ((Double(pauses.count) / hours) * 10).rounded() / 10 : Double(pauses.count)

        return SleepBreathingSummary(
            snoreEvents: snores,
            breathingPauses: pauses,
            totalSnoreSeconds: (totalSnore * 10).rounded() / 10,
            longestPauseSeconds: (longestPause * 10).rounded() / 10,
            pausesPerHour: perHour
        )
    }

    /// 2nd-order Butterworth low-pass filter at 450 Hz to isolate palatal snoring flutter energy.
    public static func computeLowBandRatio(
        samples: [Float],
        mean: Double,
        totalEnergy: Double,
        sampleRate: Double
    ) -> Double {
        guard totalEnergy > 1e-10 else { return 0 }
        let fc = min(450.0, sampleRate * 0.2)
        let w0 = 2.0 * .pi * fc / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / sqrt(2.0)
        let a0 = 1.0 + alpha
        let b0 = ((1.0 - cosW0) / 2.0) / a0
        let b1 = (1.0 - cosW0) / a0
        let b2 = ((1.0 - cosW0) / 2.0) / a0
        let a1 = (-2.0 * cosW0) / a0
        let a2 = (1.0 - alpha) / a0

        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        var lowEnergy = 0.0
        for s in samples {
            let x0 = Double(s) - mean
            let y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            lowEnergy += y0 * y0
            x2 = x1; x1 = x0
            y2 = y1; y1 = y0
        }
        return min(1.0, max(0.0, lowEnergy / totalEnergy))
    }
}
