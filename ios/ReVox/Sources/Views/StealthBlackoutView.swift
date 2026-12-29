import Combine
import SwiftUI
import UIKit

public enum StealthFaceMode: String, CaseIterable, Identifiable {
    case pureBlack = "Pure Black"
    case standbyClock = "Dim Clock"

    public var id: String { rawValue }
}

public struct StealthBlackoutView: View {
    let elapsed: Double
    let isRecording: Bool
    let isPaused: Bool
    let currentActivity: ActivityKind
    let bookmarkCount: Int
    @Binding var faceMode: StealthFaceMode

    let onDoubleTapBookmark: () -> Void
    let onUnlock: () -> Void

    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue
    @State private var holdProgress: CGFloat = 0

    private var uiLanguage: AppUILanguage { AppUILanguage(rawValue: uiLanguageRaw) ?? .auto }
    private func L(_ key: String) -> String { ReVoxL10n.text(key, language: uiLanguage) }
    @State private var isHoldingUnlock: Bool = false
    @State private var holdTimer: Timer?
    @State private var lastBookmarkFlash: Bool = false
    @State private var now = Date()

    private let clockTimer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    public var body: some View {
        ZStack {
            // Pure OLED true-black background so the screen emits almost zero light
            Color.black
                .ignoresSafeArea()
                .onTapGesture(count: 2) {
                    let haptic = UIImpactFeedbackGenerator(style: .light)
                    haptic.impactOccurred()
                    onDoubleTapBookmark()
                    withAnimation(.easeOut(duration: 0.2)) {
                        lastBookmarkFlash = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                        withAnimation(.easeOut(duration: 0.3)) {
                            lastBookmarkFlash = false
                        }
                    }
                }

            VStack(spacing: 28) {
                Spacer()

                if faceMode == .standbyClock {
                    VStack(spacing: 8) {
                        Text(now, style: .time)
                            .font(.system(size: 56, weight: .ultraLight, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.16))
                        Text(now.formatted(.dateTime.weekday(.wide).month().day()))
                            .font(.footnote)
                            .foregroundStyle(Color.white.opacity(0.12))
                    }
                    .accessibilityHidden(true)
                }

                // Ultra-unobtrusive 1-dot indicator that never draws attention across a table
                HStack(spacing: 8) {
                    Circle()
                        .fill(indicatorColor)
                        .frame(width: 7, height: 7)
                    if isHoldingUnlock || lastBookmarkFlash {
                        Text(lastBookmarkFlash ? "\(L("stealth.marked")) · \(bookmarkCount)" : TimecodeFormatter.format(elapsed))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.32))
                    }
                }

                Spacer()

                // Deliberate 1.5s press-and-hold unlock prevents accidental stops in pocket or on table
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.10), lineWidth: 2)
                            .frame(width: 60, height: 60)

                        Circle()
                            .trim(from: 0, to: holdProgress)
                            .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 60, height: 60)

                        Image(systemName: "lock.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.white.opacity(isHoldingUnlock ? 0.55 : 0.16))
                    }
                    .contentShape(Circle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in
                                if !isHoldingUnlock {
                                    startHoldToUnlock()
                                }
                            }
                            .onEnded { _ in
                                cancelHoldToUnlock()
                            }
                    )
                    .accessibilityLabel(L("stealth.keep_holding"))

                    Text(isHoldingUnlock ? L("stealth.keep_holding") : L("stealth.hold_hint"))
                        .font(.caption2)
                        .foregroundStyle(Color.white.opacity(0.16))
                }
                .padding(.bottom, 36)
            }
            .padding()
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onReceive(clockTimer) { date in
            now = date
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            cancelHoldToUnlock()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var indicatorColor: Color {
        if !isRecording { return Color.white.opacity(0.08) }
        if isPaused { return Color.orange.opacity(0.18) }
        switch currentActivity {
        case .speech: return Color(red: 0.84, green: 0.23, blue: 0.18).opacity(0.32)
        case .ambientMotion: return Color(red: 0.78, green: 0.48, blue: 0.10).opacity(0.24)
        case .quiet: return Color.white.opacity(0.10)
        }
    }

    private func startHoldToUnlock() {
        isHoldingUnlock = true
        holdProgress = 0
        holdTimer?.invalidate()
        let start = Date()
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { _ in
            Task { @MainActor in
                let dt = Date().timeIntervalSince(start)
                let progress = min(1.0, CGFloat(dt / 1.4))
                self.holdProgress = progress
                if progress >= 1.0 {
                    let haptic = UINotificationFeedbackGenerator()
                    haptic.notificationOccurred(.success)
                    self.cancelHoldToUnlock()
                    self.onUnlock()
                }
            }
        }
    }

    private func cancelHoldToUnlock() {
        isHoldingUnlock = false
        holdTimer?.invalidate()
        holdTimer = nil
        withAnimation(.easeOut(duration: 0.18)) {
            holdProgress = 0
        }
    }
}
