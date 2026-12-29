import SwiftUI
import UniformTypeIdentifiers

public struct CallRecordingSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @ObservedObject var callMonitor: CallMonitorService
    @ObservedObject var recorder: AudioRecorderEngine
    let localeIdentifier: String
    let onImportedSession: (RecordingSession) -> Void
    let onStartSpeakerphoneCallCapture: (String, Bool) -> Void

    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue
    @State private var showFileImporter: Bool = false
    @State private var customCallTitle: String = ""
    @State private var lockWithPasskey: Bool = true
    @State private var isAnalyzing: Bool = false
    @State private var errorMessage: String?

    private var uiLanguage: AppUILanguage { AppUILanguage(rawValue: uiLanguageRaw) ?? .auto }
    private func L(_ key: String) -> String { ReVoxL10n.text(key, language: uiLanguage) }

    public var body: some View {
        NavigationStack {
            Form {
                Section(L("call.status")) {
                    LabeledContent(L("call.phone_state")) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(callMonitor.isOnActiveCall ? Color.green : Color.secondary)
                                .frame(width: 8, height: 8)
                            Text(callMonitor.callStatusLabel)
                        }
                    }
                    Text(L("call.sandbox_note"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section(L("call.opt1")) {
                    TextField(L("call.call_title_hint"), text: $customCallTitle)
                    Toggle(L("call.protect_passkey"), isOn: $lockWithPasskey)

                    Button {
                        showFileImporter = true
                    } label: {
                        HStack {
                            Label(
                                isAnalyzing ? L("call.analyzing") : L("call.import_btn"),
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

                Section(L("call.opt2")) {
                    Text(L("call.opt2_desc"))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button {
                        let title = customCallTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "\(L("call.title")) \(Date().formatted(date: .abbreviated, time: .shortened))"
                            : customCallTitle
                        onStartSpeakerphoneCallCapture(title, lockWithPasskey)
                        dismiss()
                    } label: {
                        Label(L("call.start_speakerphone"), systemImage: "phone.badge.waveform.fill")
                            .foregroundStyle(Color(red: 0.84, green: 0.23, blue: 0.18))
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .navigationTitle(L("call.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("common.close")) { dismiss() }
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
