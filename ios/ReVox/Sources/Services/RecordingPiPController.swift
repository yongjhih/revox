import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import SwiftUI
import UIKit

/// Backing UIView whose layer IS an `AVSampleBufferDisplayLayer`, ensuring iOS PiP
/// always has a live inline layer attached to the window hierarchy.
public final class PiPSampleBufferHostView: UIView {
    public override class var layerClass: AnyClass {
        AVSampleBufferDisplayLayer.self
    }

    public var displayLayer: AVSampleBufferDisplayLayer {
        layer as! AVSampleBufferDisplayLayer
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        displayLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// SwiftUI bridge hosting the `AVSampleBufferDisplayLayer` inline on the Record screen.
public struct PiPHostLayerView: UIViewRepresentable {
    let controller: RecordingPiPController

    public func makeUIView(context: Context) -> PiPSampleBufferHostView {
        let view = PiPSampleBufferHostView()
        controller.attachHostView(view)
        return view
    }

    public func updateUIView(_ uiView: PiPSampleBufferHostView, context: Context) {
        controller.attachHostView(uiView)
    }
}

/// Renders a sleek, low-power floating Picture-in-Picture (PiP) mini-monitor for ReVox
/// using Apple's official `AVPictureInPictureController` + `AVSampleBufferDisplayLayer`.
///
/// While recording, swiping home to browse Safari or reply to messages automatically floats
/// this mini HUD showing live elapsed time, acoustic waveform bars, and live CC captions,
/// with direct Play/Pause recording control right on the PiP window.
@MainActor
public final class RecordingPiPController: NSObject, ObservableObject {
    @Published public var isAutoPiPEnabled: Bool = true {
        didSet { updateAutoPiPFlag() }
    }
    @Published public var discreetMode: Bool = false
    @Published public private(set) var isPiPActive: Bool = false
    @Published public private(set) var isSupported: Bool = AVPictureInPictureController.isPictureInPictureSupported()
    @Published public private(set) var lastStatus: String = "PiP Ready"

    public var onTogglePauseFromPiP: ((Bool) -> Void)?

    private weak var hostView: PiPSampleBufferHostView?
    private var pipController: AVPictureInPictureController?
    private var isRecordingState: Bool = false
    private var isPausedState: Bool = false
    private var lastRenderedAt: Date = .distantPast

    private let frameSize = CGSize(width: 420, height: 140)

    public override init() {
        super.init()
    }

    public func attachHostView(_ view: PiPSampleBufferHostView) {
        guard hostView !== view else { return }
        hostView = view

        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isSupported = false
            lastStatus = "PiP unavailable on this device"
            return
        }

        let contentSource = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: view.displayLayer,
            playbackDelegate: self
        )
        let controller = AVPictureInPictureController(contentSource: contentSource)
        controller.delegate = self
        controller.requiresLinearPlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = isAutoPiPEnabled && isRecordingState
        self.pipController = controller
        self.isSupported = true

        // Prime layer with an initial idle frame so PiP can activate immediately when recording begins
        renderFrame(
            elapsed: 0,
            isRecording: isRecordingState,
            isPaused: isPausedState,
            activity: .quiet,
            recentSamples: [],
            liveCaption: "",
            speakerCount: 0,
            force: true
        )
    }

    public func updateRecordingState(
        isRecording: Bool,
        isPaused: Bool,
        elapsed: Double,
        activity: ActivityKind,
        recentSamples: [ActivitySample],
        liveCaption: String,
        speakerCount: Int
    ) {
        let stateChanged = (isRecording != isRecordingState) || (isPaused != isPausedState)
        isRecordingState = isRecording
        isPausedState = isPaused
        updateAutoPiPFlag()

        if stateChanged {
            pipController?.invalidatePlaybackState()
        }

        if !isRecording && isPiPActive {
            stopPiP()
        }

        // Render at ~2 FPS while recording or immediately on state change to keep CPU/battery tiny
        renderFrame(
            elapsed: elapsed,
            isRecording: isRecording,
            isPaused: isPaused,
            activity: activity,
            recentSamples: recentSamples,
            liveCaption: liveCaption,
            speakerCount: speakerCount,
            force: stateChanged
        )
    }

    public func startPiP() {
        guard let pipController, isSupported else {
            lastStatus = "PiP not supported"
            return
        }
        guard isRecordingState else {
            lastStatus = "Start recording first to float PiP"
            return
        }
        if !pipController.isPictureInPictureActive {
            pipController.startPictureInPicture()
        }
    }

    public func stopPiP() {
        if pipController?.isPictureInPictureActive == true {
            pipController?.stopPictureInPicture()
        }
    }

    public func togglePiP() {
        if isPiPActive {
            stopPiP()
        } else {
            startPiP()
        }
    }

    private func updateAutoPiPFlag() {
        pipController?.canStartPictureInPictureAutomaticallyFromInline = isAutoPiPEnabled && isRecordingState
    }

    // MARK: - Low-Power HUD Frame Rendering

    private func renderFrame(
        elapsed: Double,
        isRecording: Bool,
        isPaused: Bool,
        activity: ActivityKind,
        recentSamples: [ActivitySample],
        liveCaption: String,
        speakerCount: Int,
        force: Bool
    ) {
        guard let displayLayer = hostView?.displayLayer else { return }
        let now = Date()
        if !force && now.timeIntervalSince(lastRenderedAt) < 0.45 {
            return
        }
        lastRenderedAt = now

        if displayLayer.status == .failed {
            displayLayer.flush()
        }

        guard let pixelBuffer = Self.makeHUDPixelBuffer(
            size: frameSize,
            elapsed: elapsed,
            isRecording: isRecording,
            isPaused: isPaused,
            activity: activity,
            recentSamples: Array(recentSamples.suffix(28)),
            liveCaption: discreetMode ? "" : liveCaption,
            speakerCount: speakerCount,
            discreet: discreetMode
        ),
        let sampleBuffer = Self.makeSampleBuffer(from: pixelBuffer) else {
            return
        }

        displayLayer.enqueue(sampleBuffer)
    }

    private static func makeHUDPixelBuffer(
        size: CGSize,
        elapsed: Double,
        isRecording: Bool,
        isPaused: Bool,
        activity: ActivityKind,
        recentSamples: [ActivitySample],
        liveCaption: String,
        speakerCount: Int,
        discreet: Bool
    ) -> CVPixelBuffer? {
        let width = Int(size.width)
        let height = Int(size.height)
        var pb: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ]
        guard CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pb
        ) == kCVReturnSuccess, let pixelBuffer = pb else {
            return nil
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer),
              let ctx = CGContext(
                data: base,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
              ) else {
            return nil
        }

        // Flip to UIKit top-left coordinates for crisp text drawing
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)

        // Obsidian OLED dark background (#0D1016)
        UIColor(red: 0.05, green: 0.06, blue: 0.09, alpha: 1.0).setFill()
        UIRectFill(CGRect(origin: .zero, size: size))

        // Top row: status dot + title + elapsed timecode
        let dotColor: UIColor = isRecording
            ? (isPaused ? UIColor(red: 0.78, green: 0.48, blue: 0.10, alpha: 1) : UIColor(red: 0.84, green: 0.23, blue: 0.18, alpha: 1))
            : UIColor.systemGray
        dotColor.setFill()
        UIBezierPath(ovalIn: CGRect(x: 16, y: 17, width: 10, height: 10)).fill()

        let statusTitle: String
        if discreet {
            statusTitle = isRecording ? (isPaused ? "PAUSED" : "ACTIVE") : "READY"
        } else {
            statusTitle = isRecording ? (isPaused ? "ReVox · PAUSED" : "ReVox · REC") : "ReVox · READY"
        }
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: UIColor(white: 0.92, alpha: 1)
        ]
        (statusTitle as NSString).draw(at: CGPoint(x: 34, y: 13), withAttributes: titleAttrs)

        let timerText = TimecodeFormatter.format(elapsed)
        let timerAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 16, weight: .bold),
            .foregroundColor: UIColor.white
        ]
        let timerSize = (timerText as NSString).size(withAttributes: timerAttrs)
        (timerText as NSString).draw(
            at: CGPoint(x: size.width - timerSize.width - 16, y: 12),
            withAttributes: timerAttrs
        )

        // Middle row: mini acoustic waveform bars (vermilion = speech, amber = movement, slate = quiet)
        let barArea = CGRect(x: 16, y: 42, width: size.width - 32, height: 34)
        let barCount = 28
        let gap: CGFloat = 4
        let barWidth = (barArea.width - gap * CGFloat(barCount - 1)) / CGFloat(barCount)

        for i in 0..<barCount {
            let sample: ActivitySample? = i < recentSamples.count ? recentSamples[i] : nil
            let lvl = CGFloat(sample?.level ?? 0.08)
            let h = max(4, barArea.height * min(1.0, lvl))
            let x = barArea.minX + CGFloat(i) * (barWidth + gap)
            let y = barArea.midY - h / 2.0

            let barColor: UIColor
            switch sample?.kind {
            case .speech:
                barColor = UIColor(red: 0.84, green: 0.23, blue: 0.18, alpha: 1)
            case .ambientMotion:
                barColor = UIColor(red: 0.78, green: 0.48, blue: 0.10, alpha: 1)
            default:
                barColor = UIColor(white: 0.30, alpha: 0.75)
            }
            barColor.setFill()
            UIBezierPath(roundedRect: CGRect(x: x, y: y, width: barWidth, height: h), cornerRadius: 2).fill()
        }

        // Bottom row: live CC caption or subtle discreet activity indicator
        let captionText: String
        if discreet {
            captionText = "\(activity.label) · \(speakerCount > 0 ? "\(speakerCount) speakers" : "Background capture")"
        } else {
            let trimmed = liveCaption.trimmingCharacters(in: .whitespacesAndNewlines)
            captionText = trimmed.isEmpty
                ? "\(activity.label) · Tap PiP pause or use Notification to bookmark"
                : String(trimmed.suffix(76))
        }

        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingHead
        let captionAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: UIColor(white: 0.78, alpha: 1),
            .paragraphStyle: para
        ]
        (captionText as NSString).draw(
            in: CGRect(x: 16, y: 88, width: size.width - 32, height: 38),
            withAttributes: captionAttrs
        )

        return pixelBuffer
    }

    private static func makeSampleBuffer(from pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
        var formatDesc: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDesc
        ) == noErr, let desc = formatDesc else {
            return nil
        }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 2),
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid
        )
        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: desc,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        ) == noErr, let buffer = sampleBuffer else {
            return nil
        }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        return buffer
    }
}

// MARK: - AVPictureInPictureControllerDelegate & PlaybackDelegate

extension RecordingPiPController: AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated public func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = true
            self.lastStatus = "Floating PiP Active"
        }
    }

    nonisolated public func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = false
            self.lastStatus = "PiP Closed"
        }
    }

    nonisolated public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in
            self.isPiPActive = false
            self.lastStatus = "PiP unavailable: \(error.localizedDescription)"
        }
    }

    nonisolated public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {
        Task { @MainActor in
            self.onTogglePauseFromPiP?(playing)
            pictureInPictureController.invalidatePlaybackState()
        }
    }

    nonisolated public func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    nonisolated public func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        MainActor.assumeIsolated {
            !self.isRecordingState || self.isPausedState
        }
    }

    nonisolated public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {}

    nonisolated public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}
