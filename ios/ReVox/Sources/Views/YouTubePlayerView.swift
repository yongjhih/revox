import SwiftUI
import WebKit

/// Inline official YouTube embed player (`youtube-nocookie.com`) with bi-directional
/// timeline sync: scrubbing ReVox seeks YouTube, and playing YouTube advances ReVox's
/// Activity Timeline & CC Subtitle Stage in real time.
public struct YouTubePlayerView: UIViewRepresentable {
    let videoId: String
    let seekTrigger: Int
    let seekSeconds: Double
    let isPlaying: Bool
    var onTimeUpdate: ((Double, Bool) -> Void)? = nil

    public func makeCoordinator() -> Coordinator {
        Coordinator(onTimeUpdate: onTimeUpdate)
    }

    public func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(context.coordinator, name: "ytSync")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.scrollView.isScrollEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        context.coordinator.loadedVideoId = videoId
        loadVideo(in: webView, videoId: videoId, start: seekSeconds)
        return webView
    }

    public static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "ytSync")
    }

    public func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onTimeUpdate = onTimeUpdate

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
            // Avoid bouncing state back to JS if JS itself initiated the play/pause state change
            if context.coordinator.lastReportedPlaying != isPlaying {
                let cmd = isPlaying ? "playVideo" : "pauseVideo"
                let js = "if (window.ytPlayer && window.ytPlayer.\(cmd)) { window.ytPlayer.\(cmd)(); }"
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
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
          var syncTimer = null;
          function postSync() {
            if (!window.ytPlayer || !window.ytPlayer.getCurrentTime) return;
            var t = window.ytPlayer.getCurrentTime();
            var st = window.ytPlayer.getPlayerState ? window.ytPlayer.getPlayerState() : -1;
            var playing = (st === 1);
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.ytSync) {
              window.webkit.messageHandlers.ytSync.postMessage({ time: t, playing: playing });
            }
          }
          function onYouTubeIframeAPIReady() {
            window.ytPlayer = new YT.Player('player', {
              width: '100%',
              height: '100%',
              videoId: '\(videoId)',
              host: 'https://www.youtube-nocookie.com',
              playerVars: { playsinline: 1, rel: 0, cc_load_policy: 1, start: \(startInt) },
              events: {
                onReady: function() {
                  if (syncTimer) clearInterval(syncTimer);
                  syncTimer = setInterval(postSync, 200);
                },
                onStateChange: function() { postSync(); }
              }
            });
          }
        </script>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: URL(string: "https://yongjhih.github.io"))
    }

    public final class Coordinator: NSObject, WKScriptMessageHandler {
        var loadedVideoId: String = ""
        var lastSeekTrigger: Int = 0
        var lastIsPlaying: Bool = false
        var lastReportedPlaying: Bool = false
        var onTimeUpdate: ((Double, Bool) -> Void)?

        init(onTimeUpdate: ((Double, Bool) -> Void)?) {
            self.onTimeUpdate = onTimeUpdate
        }

        public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "ytSync",
                  let dict = message.body as? [String: Any],
                  let time = dict["time"] as? Double,
                  time.isFinite else { return }
            let playing = (dict["playing"] as? Bool) ?? false
            lastReportedPlaying = playing
            Task { @MainActor in
                self.onTimeUpdate?(time, playing)
            }
        }
    }
}

public struct YouTubeImportSheetView: View {
    @Environment(\.dismiss) private var dismiss

    let onImport: (RecordingSession, Double) -> Void

    @State private var urlInput: String = YouTubeInputImporter.presets[0].url
    @State private var titleOverride: String = ""
    @State private var useLiveReVoxTranscription: Bool = true
    @State private var transcriptText: String = ""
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
                            transcriptText = useLiveReVoxTranscription ? "" : preset.sampleTranscript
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

                    Toggle("Live Transcribe with ReVox Mic (Recommended)", isOn: $useLiveReVoxTranscription)
                        .onChange(of: useLiveReVoxTranscription) { _, liveMode in
                            if liveMode {
                                transcriptText = ""
                            } else if let preset = YouTubeInputImporter.presets.first(where: { $0.url == urlInput.trimmingCharacters(in: .whitespacesAndNewlines) }) {
                                transcriptText = preset.sampleTranscript
                            }
                        }

                    Toggle("Require Passkey to Listen", isOn: $lockWithPasskey)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                if !useLiveReVoxTranscription {
                    Section("Official Reference SRT / VTT Captions (Optional)") {
                        TextEditor(text: $transcriptText)
                            .frame(minHeight: 140)
                            .font(.caption.monospaced())
                    }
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
            transcriptText: useLiveReVoxTranscription ? "" : transcriptText,
            isPasskeyProtected: lockWithPasskey
        )
        onImport(session, parsed.startSeconds)
        dismiss()
    }
}
