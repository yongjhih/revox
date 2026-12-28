import Foundation
import MediaPlayer
import UserNotifications

/// Provides interactive iOS Notification Controls (`Pause/Resume`, `Bookmark`, `Stop & Save`)
/// when the user switches to Safari / Messages while recording, plus Lock Screen & Control Center
/// transport commands via `MPRemoteCommandCenter` / `MPNowPlayingInfoCenter`.
@MainActor
public final class BackgroundNotificationController: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    public static let categoryIdentifier = "REVOX_RECORDING_CONTROLS"
    public static let notificationIdentifier = "revox.active.recording"

    public static let actionTogglePause = "REVOX_TOGGLE_PAUSE"
    public static let actionBookmark = "REVOX_ADD_BOOKMARK"
    public static let actionStopSave = "REVOX_STOP_SAVE"

    @Published public var isNotificationControlEnabled: Bool = true
    @Published public private(set) var isAuthorized: Bool = false

    public var onTogglePause: (() -> Void)?
    public var onBookmark: (() -> Void)?
    public var onStopAndSave: (() -> Void)?
    public var onRemotePlayToggle: (() -> Void)?
    public var onRemoteSkipForward: (() -> Void)?
    public var onRemoteSkipBackward: (() -> Void)?

    public override init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerNotificationCategories()
        configureRemoteCommandCenter()
    }

    public func requestPermissionIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .badge]) { granted, _ in
                    Task { @MainActor [weak self] in
                        self?.isAuthorized = granted
                    }
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.isAuthorized = settings.authorizationStatus == .authorized
                }
            }
        }
    }

    private func registerNotificationCategories() {
        let pauseResume = UNNotificationAction(
            identifier: Self.actionTogglePause,
            title: "Pause / Resume",
            options: []
        )
        let bookmark = UNNotificationAction(
            identifier: Self.actionBookmark,
            title: "Bookmark Moment",
            options: []
        )
        let stopSave = UNNotificationAction(
            identifier: Self.actionStopSave,
            title: "Stop & Save",
            options: [.destructive]
        )

        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [pauseResume, bookmark, stopSave],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// Posts or updates the discreet actionable recording notification when entering background.
    public func postActiveRecordingNotification(
        elapsed: Double,
        isPaused: Bool,
        bookmarkCount: Int
    ) {
        guard isNotificationControlEnabled else { return }
        requestPermissionIfNeeded()

        let content = UNMutableNotificationContent()
        content.title = isPaused ? "ReVox · Paused" : "ReVox · Recording in Background"
        content.subtitle = "Elapsed \(TimecodeFormatter.format(elapsed)) · \(bookmarkCount) marks"
        content.body = "Long-press or pull down for Pause, Bookmark, or Stop & Save without leaving your app."
        content.categoryIdentifier = Self.categoryIdentifier
        content.interruptionLevel = .passive

        let request = UNNotificationRequest(
            identifier: Self.notificationIdentifier,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    public func clearActiveRecordingNotification() {
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [Self.notificationIdentifier])
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationIdentifier])
    }

    // MARK: - Control Center & Lock Screen Transport (MPRemoteCommandCenter)

    public func updateNowPlaying(
        title: String,
        subtitle: String,
        elapsed: Double,
        duration: Double,
        isPlaying: Bool
    ) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: subtitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    public func clearNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func configureRemoteCommandCenter() {
        let cmd = MPRemoteCommandCenter.shared()
        cmd.togglePlayPauseCommand.isEnabled = true
        cmd.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemotePlayToggle?() }
            return .success
        }

        cmd.playCommand.isEnabled = true
        cmd.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemotePlayToggle?() }
            return .success
        }

        cmd.pauseCommand.isEnabled = true
        cmd.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemotePlayToggle?() }
            return .success
        }

        cmd.skipForwardCommand.isEnabled = true
        cmd.skipForwardCommand.preferredIntervals = [15]
        cmd.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemoteSkipForward?() }
            return .success
        }

        cmd.skipBackwardCommand.isEnabled = true
        cmd.skipBackwardCommand.preferredIntervals = [15]
        cmd.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemoteSkipBackward?() }
            return .success
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionId = response.actionIdentifier
        Task { @MainActor [weak self] in
            switch actionId {
            case Self.actionTogglePause:
                self?.onTogglePause?()
            case Self.actionBookmark:
                self?.onBookmark?()
            case Self.actionStopSave:
                self?.onStopAndSave?()
            default:
                break
            }
            completionHandler()
        }
    }
}
