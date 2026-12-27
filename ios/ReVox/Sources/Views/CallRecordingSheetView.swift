import SwiftUI
import UniformTypeIdentifiers

public struct CallRecordingSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @ObservedObject var callMonitor: CallMonitorService
    @ObservedObject var recorder: AudioRecorderEngine
    let localeIdentifier: String
    let onImportedSession: (RecordingSession) -> Void
    let onStartSpeakerphoneCallCapture: (String, Bool) -> Void

    @State private var showFileImporter: Bool = false
    @State private var customCallTitle: String = ""
    @State private var lockWithPasskey: Bool = true
    @State private var isAnalyzing: Bool = false
    @State private var errorMessage: String?

    public var body: some View {
        NavigationStack {
            Form {
                Section("Live Call Status (CallKit)") {
                    LabeledContent("Phone State") {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(callMonitor.isOnActiveCall ? Color.green : Color.secondary)
                                .frame(width: 8, height: 8)
                            Text(callMonitor.callStatusLabel)
                        }
                    }
                    Text("iOS sandbox restricts third-party apps from tapping cellular voice streams directly. Use iOS 18+ built-in Call Recording and import the audio here for full timeline, speaker A/B diarization, and Passkey protection—or capture speakerphone / desktop VoIP calls directly.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Option 1 — Import iOS Call Recording (.m4a / .wav / .mp3)") {
                    TextField("Call Title (optional, e.g. Client Call)", text: $customCallTitle)
                    Toggle("Protect Call with Passkey", isOn: $lockWithPasskey)

                    Button {
                        showFileImporter = true
                    } label: {
                        HStack {
                            Label(
                                isAnalyzing ? "Analyzing Call Audio & Voices..." : "Import Call Audio from Files / Notes / Voice Memos",
                                systemImage: "phone.arrow.down.left.fill"
                            )
                            Spacer()
                            if isAnalyzing {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isAnalyzing)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section("Option 2 — Speakerphone / VoIP Desk Call Capture") {
                    Text("Place your call on speakerphone (or on your Mac/iPad) and start discreet dark-screen capture. ReVox automatically separates Caller & Callee voices into Speaker A / B.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button {
                        let title = customCallTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "Phone Call \(Date().formatted(date: .abbreviated, time: .shortened))"
                            : customCallTitle
                        onStartSpeakerphoneCallCapture(title, lockWithPasskey)
                        dismiss()
                    } label: {
                        Label("Start Speakerphone Call Capture (Dark Screen)", systemImage: "phone.badge.waveform.fill")
                            .foregroundStyle(Color(red: 0.84, green: 0.23, blue: 0.18))
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .navigationTitle("Phone Call Recording")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio, .mpeg4Audio, .wav, .mp3],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    Task {
                        isAnalyzing = true
                        errorMessage = nil
                        do {
                            let session = try await CallAudioAnalyzer.importCallAudioFile(
                                from: url,
                                destinationDir: recorder.audioDirectoryURL(),
                                title: customCallTitle,
                                localeIdentifier: localeIdentifier,
                                lockWithPasskey: lockWithPasskey
                            )
                            onImportedSession(session)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                        isAnalyzing = false
                    }
                case .failure(let err):
                    errorMessage = err.localizedDescription
                }
            }
        }
    }
}
