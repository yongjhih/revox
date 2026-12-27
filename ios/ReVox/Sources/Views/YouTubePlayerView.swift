import SwiftUI
import WebKit

/// Inline official YouTube embed player (`youtube-nocookie.com`) synchronized with ReVox's Activity Timeline.
public struct YouTubePlayerView: UIViewRepresentable {
    let videoId: String
    let seekTrigger: Int
    let seekSeconds: Double
    let isPlaying: Bool

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.scrollView.isScrollEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        context.coordinator.loadedVideoId = videoId
        loadVideo(in: webView, videoId: videoId, start: seekSeconds)
        return webView
    }

    public func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.loadedVideoId != videoId {
            context.coordinator.loadedVideoId = videoId
            context.coordinator.lastSeekTrigger = seekTrigger
            loadVideo(in: webView, videoId: videoId, start: seekSeconds)
            return
        }

        if context.coordinator.lastSeekTrigger != seekTrigger {
            context.coordinator.lastSeekTrigger = seekTrigger
            let sec = max(0, seekSeconds)
            let js = "if (window.ytPlayer && window.ytPlayer.seekTo) { window.ytPlayer.seekTo(\(sec), true); }"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        if context.coordinator.lastIsPlaying != isPlaying {
            context.coordinator.lastIsPlaying = isPlaying
            let cmd = isPlaying ? "playVideo" : "pauseVideo"
            let js = "if (window.ytPlayer && window.ytPlayer.\(cmd)) { window.ytPlayer.\(cmd)(); }"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func loadVideo(in webView: WKWebView, videoId: String, start: Double) {
        let startInt = Int(max(0, start))
        let html = """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
        <style>html,body,#player{margin:0;padding:0;width:100%;height:100%;background:#000;overflow:hidden;}</style>
        </head>
        <body>
        <div id="player"></div>
        <script src="https://www.youtube.com/iframe_api"></script>
        <script>
          function onYouTubeIframeAPIReady() {
            window.ytPlayer = new YT.Player('player', {
              width: '100%',
              height: '100%',
              videoId: '\(videoId)',
              host: 'https://www.youtube-nocookie.com',
              playerVars: { playsinline: 1, rel: 0, start: \(startInt) }
            });
          }
        </script>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: URL(string: "https://yongjhih.github.io"))
    }

    public final class Coordinator {
        var loadedVideoId: String = ""
        var lastSeekTrigger: Int = 0
        var lastIsPlaying: Bool = false
    }
}

public struct YouTubeImportSheetView: View {
    @Environment(\.dismiss) private var dismiss

    let onImport: (RecordingSession, Double) -> Void

    @State private var urlInput: String = YouTubeInputImporter.presets[0].url
    @State private var titleOverride: String = ""
    @State private var transcriptText: String = YouTubeInputImporter.presets[0].sampleTranscript
    @State private var lockWithPasskey: Bool = false
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    public var body: some View {
        NavigationStack {
            Form {
                Section("Quick Test Presets") {
                    ForEach(YouTubeInputImporter.presets) { preset in
                        Button {
                            urlInput = preset.url
                            titleOverride = preset.title
                            transcriptText = preset.sampleTranscript
                            errorMessage = nil
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.label)
                                    .font(.subheadline.weight(.medium))
                                Text(preset.url)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                Section("YouTube URL") {
                    TextField("https://www.youtube.com/watch?v=...", text: $urlInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    TextField("Custom Title (optional)", text: $titleOverride)

                    Toggle("Require Passkey to Listen", isOn: $lockWithPasskey)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section("Timed Transcript / SRT / VTT (Optional)") {
                    TextEditor(text: $transcriptText)
                        .frame(minHeight: 140)
                        .font(.caption.monospaced())
                }
            }
            .navigationTitle("YouTube Test Input")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isLoading ? "Loading..." : "Import") {
                        Task { await performImport() }
                    }
                    .disabled(isLoading)
                }
            }
        }
    }

    private func performImport() async {
        errorMessage = nil
        guard let parsed = YouTubeInputImporter.parseURL(urlInput) else {
            errorMessage = "Enter a valid YouTube URL (watch, youtu.be, shorts, live) or 11-character video ID."
            return
        }

        isLoading = true
        let meta = await YouTubeInputImporter.fetchOEmbed(canonicalUrl: parsed.canonicalUrl)
        isLoading = false

        let preset = YouTubeInputImporter.presets.first(where: { $0.url == urlInput.trimmingCharacters(in: .whitespacesAndNewlines) })
        let title = titleOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (meta?.title ?? preset?.title ?? "YouTube Test (\(parsed.videoId))")
            : titleOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        let channel = meta?.authorName ?? preset?.channel ?? "YouTube"

        let session = YouTubeInputImporter.buildSession(
            parsed: parsed,
            title: title,
            channelName: channel,
            durationSeconds: preset?.duration,
            transcriptText: transcriptText,
            isPasskeyProtected: lockWithPasskey
        )
        onImport(session, parsed.startSeconds)
        dismiss()
    }
}
