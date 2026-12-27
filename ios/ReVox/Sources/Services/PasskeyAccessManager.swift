import Foundation
import LocalAuthentication

@MainActor
public final class PasskeyAccessManager: ObservableObject {
    /// Session IDs temporarily unlocked in memory after Face ID / Touch ID / Passcode authorization.
    @Published public private(set) var unlockedSessionIds: Set<String> = []
    @Published public private(set) var lastAuthError: String?

    public init() {}

    public func isLocked(_ session: RecordingSession) -> Bool {
        session.isPasskeyProtected && !unlockedSessionIds.contains(session.id)
    }

    public func lockAll() {
        unlockedSessionIds.removeAll()
    }

    public func lock(sessionId: String) {
        unlockedSessionIds.remove(sessionId)
    }

    public func markUnlocked(sessionId: String) {
        unlockedSessionIds.insert(sessionId)
    }

    public var biometryDisplayName: String {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return "Passcode / Passkey"
        }
        switch context.biometryType {
        case .faceID: return "Face ID Passkey"
        case .touchID: return "Touch ID Passkey"
        case .opticID: return "Optic ID Passkey"
        default: return "Passkey"
        }
    }

    /// Authorizes listening/viewing a protected recording via Face ID / Touch ID / Device Passkey.
    public func authorize(reason: String, sessionId: String? = nil) async -> Bool {
        lastAuthError = nil
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"

        var policyError: NSError?
        let policy: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &policyError)
            ? .deviceOwnerAuthentication
            : .deviceOwnerAuthenticationWithBiometrics

        if !context.canEvaluatePolicy(policy, error: &policyError) {
            #if targetEnvironment(simulator)
            // Simulator without enrolled passcode allows interactive unlock preview
            if let sid = sessionId {
                unlockedSessionIds.insert(sid)
            }
            return true
            #else
            lastAuthError = policyError?.localizedDescription ?? "Passkey authentication unavailable on this device."
            return false
            #endif
        }

        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(policy, localizedReason: reason) { success, error in
                Task { @MainActor in
                    if success {
                        if let sid = sessionId {
                            self.unlockedSessionIds.insert(sid)
                        }
                        continuation.resume(returning: true)
                    } else {
                        self.lastAuthError = error?.localizedDescription ?? "Authorization cancelled."
                        continuation.resume(returning: false)
                    }
                }
            }
        }
    }
}
