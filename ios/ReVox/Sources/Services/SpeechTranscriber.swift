import AVFoundation
import Foundation
import Speech

@MainActor
public final class SpeechTranscriber: ObservableObject {
    @Published public private(set) var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = SFSpeechRecognizer.authorizationStatus()
    @Published public private(set) var supportsOnDevice: Bool = false
    @Published public private(set) var livePartialText: String = ""
    @Published public private(set) var localeIdentifier: String = "zh-TW"

    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var lastCommittedLength: Int = 0
    private var segmentStartTime: Double = 0

    public var onSegmentCommitted: ((TranscriptSegment) -> Void)?

    public init(localeIdentifier: String = "zh-TW") {
        self.localeIdentifier = localeIdentifier
        configureRecognizer(localeIdentifier: localeIdentifier)
    }

    public func configureRecognizer(localeIdentifier: String) {
        self.localeIdentifier = localeIdentifier
        let rec = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
        self.recognizer = rec
        self.supportsOnDevice = rec?.supportsOnDeviceRecognition ?? false
    }

    public func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                Task { @MainActor in
                    self.authorizationStatus = status
                    continuation.resume(returning: status == .authorized)
                }
            }
        }
    }

    public func start(startTime: Double = 0) {
        stop()
        guard authorizationStatus == .authorized, let recognizer, recognizer.isAvailable else {
            return
        }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }

        self.request = req
        self.lastCommittedLength = 0
        self.segmentStartTime = startTime
        self.livePartialText = ""

        self.task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let result {
                    let full = result.bestTranscription.formattedString
                    self.livePartialText = full

                    let segments = result.bestTranscription.segments
                    let endTs = segments.last.map { $0.timestamp + $0.duration } ?? (self.segmentStartTime + 2.0)

                    if result.isFinal || (full.count - self.lastCommittedLength >= 48) {
                        let startIdx = full.index(full.startIndex, offsetBy: min(self.lastCommittedLength, full.count))
                        let chunk = String(full[startIdx...]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !chunk.isEmpty {
                            let conf = Double(segments.last?.confidence ?? 0.9)
                            let seg = TranscriptSegment(
                                startTime: self.segmentStartTime,
                                endTime: max(self.segmentStartTime + 1.0, endTs),
                                text: chunk,
                                confidence: conf > 0 ? conf : 0.9,
                                speakerLabel: "On-Device Speech",
                                kind: .speech
                            )
                            self.onSegmentCommitted?(seg)
                            self.lastCommittedLength = full.count
                            self.segmentStartTime = seg.endTime
                        }
                    }
                }
                if error != nil {
                    self.stop()
                }
            }
        }
    }

    nonisolated public func append(buffer: AVAudioPCMBuffer) {
        Task { @MainActor in
            self.request?.append(buffer)
        }
    }

    public func stop() {
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
    }
}
