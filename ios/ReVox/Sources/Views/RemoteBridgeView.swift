import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

public struct RemoteBridgeView: View {
    @ObservedObject var server: LANRemoteServer
    @Binding var stealthFaceMode: StealthFaceMode
    @Binding var localeIdentifier: String

    private let context = CIContext()
    private let qrFilter = CIFilter.qrCodeGenerator()

    public var body: some View {
        Form {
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
                Toggle("Require 4-Digit PIN (X-ReVox-Token)", isOn: $server.requirePin)
                if server.requirePin {
                    LabeledContent("Current PIN") {
                        Text(server.pairingPin)
                            .font(.headline.monospacedDigit())
                    }
                    Button("Rotate Pairing PIN") {
                        server.pairingPin = String(format: "%04d", Int.random(in: 1000...9999))
                    }
                }
            }

            Section("Stealth & On-Device Transcription") {
                Picker("Dark-Screen Face", selection: $stealthFaceMode) {
                    ForEach(StealthFaceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }

                Picker("Speech Language", selection: $localeIdentifier) {
                    Text("繁體中文 (zh-TW)").tag("zh-TW")
                    Text("English (en-US)").tag("en-US")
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
        .navigationTitle("Remote & MCP")
    }

    private func makeQRImage(from text: String) -> UIImage? {
        qrFilter.message = Data(text.utf8)
        guard let outputImage = qrFilter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
