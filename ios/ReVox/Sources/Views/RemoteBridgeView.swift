import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Consolidated Settings, Audio/AirPods, PiP, Language, LAN Remote & MCP Pages view
/// so the main Recordings screen stays completely uncluttered like Apple Voice Memos / Google Recorder.
public struct RemoteBridgeView: View {
    @ObservedObject var server: LANRemoteServer
    @ObservedObject var recorder: AudioRecorderEngine
    @ObservedObject var locationService: LocationCaptureService
    @ObservedObject var pipController: RecordingPiPController
    @ObservedObject var bgNotifications: BackgroundNotificationController
    @Binding var stealthFaceMode: StealthFaceMode
    @Binding var uiLanguageRaw: String
    @Binding var speechLocaleRaw: String

    private let context = CIContext()
    private let qrFilter = CIFilter.qrCodeGenerator()

    private var uiLanguage: AppUILanguage {
        AppUILanguage(rawValue: uiLanguageRaw) ?? .auto
    }

    private func L(_ key: String) -> String {
        ReVoxL10n.text(key, language: uiLanguage)
    }

    public var body: some View {
        Form {
            Section(L("record.audio_mode")) {
                Picker(L("settings.capture_mode"), selection: $recorder.captureMode) {
                    ForEach(AudioCaptureMode.allCases, id: \.self) { mode in
                        Text(ReVoxL10n.audioModeLabel(mode, language: uiLanguage)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(recorder.isRecording)

                LabeledContent(L("settings.active_input")) {
                    Text(recorder.activeInputRouteName)
                        .foregroundStyle(.secondary)
                }

                Button {
                    recorder.openSystemMicrophoneModePicker()
                } label: {
                    LabeledContent(L("settings.airpods_mic")) {
                        Label(recorder.systemMicrophoneModeLabel, systemImage: "airpodspro")
                            .font(.subheadline.weight(.medium))
                    }
                }

                Toggle(L("record.tag_location"), isOn: $locationService.isGeotaggingEnabled)
            }

            Section {
                Picker(L("settings.compression_preset"), selection: $recorder.compressionPreset) {
                    ForEach(RecordingCompressionPreset.allCases) { preset in
                        Text(ReVoxL10n.compressionTitle(preset, language: uiLanguage)).tag(preset)
                    }
                }
                .disabled(recorder.isRecording)

                LabeledContent(L("settings.compression_est")) {
                    let preset = recorder.compressionPreset
                    Text("\(preset.codecBadge) · ~\(String(format: "%.1f", preset.estimatedMegabytesPerHour)) MB/hr (~\(Int(preset.compressionRatioVsRawPCM.rounded()))×)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(L("settings.compression_section"))
            } footer: {
                Text(L("settings.compression_footer"))
            }

            Section(L("settings.lang_speech")) {
                Picker(L("record.ui_lang"), selection: $uiLanguageRaw) {
                    ForEach(AppUILanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang.rawValue)
                    }
                }

                Picker(L("record.speech_lang"), selection: $speechLocaleRaw) {
                    ForEach(SpeechLocaleChoice.allCases) { loc in
                        Text(loc.displayName).tag(loc.rawValue)
                    }
                }
            }

            Section(L("pip.title")) {
                Picker(L("settings.dark_face"), selection: $stealthFaceMode) {
                    ForEach(StealthFaceMode.allCases) { mode in
                        Text(mode == .pureBlack ? L("stealth.pure_black") : L("stealth.dim_clock")).tag(mode)
                    }
                }

                if pipController.isSupported {
                    Toggle(L("pip.auto"), isOn: $pipController.isAutoPiPEnabled)
                }

                Toggle(L("pip.notif"), isOn: $bgNotifications.isNotificationControlEnabled)
                    .onChange(of: bgNotifications.isNotificationControlEnabled) { _, enabled in
                        if enabled { bgNotifications.requestPermissionIfNeeded() }
                    }
            }

            Section(L("settings.lan_bridge")) {
                Toggle(L("settings.enable_lan"), isOn: Binding(
                    get: { server.isRunning },
                    set: { enabled in
                        if enabled {
                            server.start(port: server.port)
                        } else {
                            server.stop()
                        }
                    }
                ))

                LabeledContent(L("settings.endpoint")) {
                    Text(server.endpointURLString)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                }

                LabeledContent(L("settings.live_remotes")) {
                    Text("\(server.connectedWebSocketCount) \(L("settings.connected"))")
                        .monospacedDigit()
                        .foregroundStyle(server.connectedWebSocketCount > 0 ? .green : .secondary)
                }

                LabeledContent(L("settings.status")) {
                    Text(server.lastEvent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }

                Button {
                    UIPasteboard.general.string = server.endpointURLString
                } label: {
                    Label(L("settings.copy_lan"), systemImage: "doc.on.doc")
                }
            }

            if server.isRunning, let qr = makeQRImage(from: server.endpointURLString) {
                Section(L("settings.scan_qr")) {
                    HStack {
                        Spacer()
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 152, height: 152)
                            .padding(10)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Spacer()
                    }
                }
            }

            Section(L("settings.pairing_security")) {
                Toggle(L("settings.passkey_approval"), isOn: $server.requirePasskeyApproval)
                Text(L("settings.passkey_approval_desc"))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if server.pairedRemoteCount > 0 {
                    LabeledContent(L("settings.authorized_remotes")) {
                        Text("\(server.pairedRemoteCount)")
                            .monospacedDigit()
                            .foregroundStyle(.green)
                    }
                    Button(L("settings.revoke_remotes"), role: .destructive) {
                        server.revokePairedRemotes()
                    }
                }

                Toggle(L("settings.pin_fallback"), isOn: $server.requirePin)
                if server.requirePin {
                    LabeledContent(L("settings.optional_pin")) {
                        Text(server.pairingPin)
                            .font(.headline.monospacedDigit())
                    }
                    Button(L("settings.rotate_pin")) {
                        server.pairingPin = String(format: "%04d", Int.random(in: 1000...9999))
                    }
                }
            }

            Section(L("settings.mcp_integration")) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("settings.mcp_desc"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("npx ai-proxy add https://yongjhih.github.io/revox/mcp.html --name revox")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .navigationTitle(L("tab.settings"))
    }

    private func makeQRImage(from text: String) -> UIImage? {
        qrFilter.message = Data(text.utf8)
        guard let outputImage = qrFilter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
