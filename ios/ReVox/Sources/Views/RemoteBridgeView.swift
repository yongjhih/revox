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
                Picker("Capture Mode", selection: $recorder.captureMode) {
                    ForEach(AudioCaptureMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(recorder.isRecording)

                LabeledContent("Active Input") {
                    Text(recorder.activeInputRouteName)
                        .foregroundStyle(.secondary)
                }

                Button {
                    recorder.openSystemMicrophoneModePicker()
                } label: {
                    LabeledContent("AirPods / System Mic Mode") {
                        Label(recorder.systemMicrophoneModeLabel, systemImage: "airpodspro")
                            .font(.subheadline.weight(.medium))
                    }
                }

                Toggle(L("record.tag_location"), isOn: $locationService.isGeotaggingEnabled)
            }

            Section("Language & Speech") {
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
                Picker("Dark-Screen Face", selection: $stealthFaceMode) {
                    ForEach(StealthFaceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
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

            Section("LAN Remote & Webapp Bridge") {
                Toggle("Enable LAN Server (_revox._tcp)", isOn: Binding(
                    get: { server.isRunning },
                    set: { enabled in
                        if enabled {
                            server.start(port: server.port)
                        } else {
                            server.stop()
                        }
                    }
                ))

                LabeledContent("Endpoint URL") {
                    Text(server.endpointURLString)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                }

                LabeledContent("Live Remotes") {
                    Text("\(server.connectedWebSocketCount) connected")
                        .monospacedDigit()
                        .foregroundStyle(server.connectedWebSocketCount > 0 ? .green : .secondary)
                }

                LabeledContent("Status") {
                    Text(server.lastEvent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }

                Button {
                    UIPasteboard.general.string = server.endpointURLString
                } label: {
                    Label("Copy LAN URL for Webapp Remote", systemImage: "doc.on.doc")
                }
            }

            if server.isRunning, let qr = makeQRImage(from: server.endpointURLString) {
                Section("Scan from Desktop Webapp") {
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

            Section("Pairing Security") {
                Toggle("Require Passkey Approval (No PIN Needed)", isOn: $server.requirePasskeyApproval)
                Text("When a Webapp Remote connects, approve it with Face ID / Touch ID / Passkey instead of typing a PIN.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if server.pairedRemoteCount > 0 {
                    LabeledContent("Authorized Remotes") {
                        Text("\(server.pairedRemoteCount) active")
                            .monospacedDigit()
                            .foregroundStyle(.green)
                    }
                    Button("Revoke Paired Remotes", role: .destructive) {
                        server.revokePairedRemotes()
                    }
                }

                Toggle("Allow Optional 4-Digit PIN Fallback", isOn: $server.requirePin)
                if server.requirePin {
                    LabeledContent("Optional PIN") {
                        Text(server.pairingPin)
                            .font(.headline.monospacedDigit())
                    }
                    Button("Rotate Optional PIN") {
                        server.pairingPin = String(format: "%04d", Int.random(in: 1000...9999))
                    }
                }
            }

            Section("MCP Pages Integration") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Control ReVox from Claude Code or Antigravity via MCP Pages:")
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
