import SwiftUI
import WebKit

/// Inline official YouTube embed player (`youtube-nocookie.com`) with bi-directional
/// timeline sync and explicit one-way play/pause/seek triggers (zero JS<->Swift feedback loops).
public struct YouTubePlayerView: UIViewRepresentable {
    let videoId: String
    let seekTrigger: Int
    let seekSeconds: Double
    let playTrigger: Int
    let pauseTrigger: Int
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
        context.coordinator.lastSeekTrigger = seekTrigger
        context.coordinator.lastPlayTrigger = playTrigger
        context.coordinator.lastPauseTrigger = pauseTrigger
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
            context.coordinator.lastPlayTrigger = playTrigger
            context.coordinator.lastPauseTrigger = pauseTrigger
            loadVideo(in: webView, videoId: videoId, start: seekSeconds)
            return
        }

        if context.coordinator.lastSeekTrigger != seekTrigger {
            context.coordinator.lastSeekTrigger = seekTrigger
            let sec = max(0, seekSeconds)
            let js = "window.revoxSeek && window.revoxSeek(\(sec));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        if context.coordinator.lastPlayTrigger != playTrigger {
            context.coordinator.lastPlayTrigger = playTrigger
            webView.evaluateJavaScript("window.revoxPlay && window.revoxPlay();", completionHandler: nil)
        }

        if context.coordinator.lastPauseTrigger != pauseTrigger {
            context.coordinator.lastPauseTrigger = pauseTrigger
            webView.evaluateJavaScript("window.revoxPause && window.revoxPause();", completionHandler: nil)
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
          var playerReady = false;
          var pendingPlay = false;
          var pendingSeek = null;

          window.revoxPlay = function() {
            if (playerReady && window.ytPlayer) {
              try { window.ytPlayer.unMute(); window.ytPlayer.setVolume(100); } catch(e) {}
              window.ytPlayer.playVideo();
            } else {
              pendingPlay = true;
            }
          };

          window.revoxPause = function() {
            pendingPlay = false;
            if (playerReady && window.ytPlayer && window.ytPlayer.pauseVideo) {
              window.ytPlayer.pauseVideo();
            }
          };

          window.revoxSeek = function(sec) {
            if (playerReady && window.ytPlayer && window.ytPlayer.seekTo) {
              window.ytPlayer.seekTo(sec, true);
            } else {
              pendingSeek = sec;
            }
          };

          function postSync(force) {
            if (!playerReady || !window.ytPlayer || !window.ytPlayer.getCurrentTime) return;
            var st = window.ytPlayer.getPlayerState ? window.ytPlayer.getPlayerState() : -1;
            var active = (st === 1 || st === 3); // 1 = playing, 3 = buffering
            if (!force && !active) return;
            var t = window.ytPlayer.getCurrentTime();
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.ytSync) {
              window.webkit.messageHandlers.ytSync.postMessage({ time: t, playing: active });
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
                  playerReady = true;
                  if (pendingSeek !== null) {
                    window.ytPlayer.seekTo(pendingSeek, true);
                    pendingSeek = null;
                  }
                  if (pendingPlay) {
                    pendingPlay = false;
                    try { window.ytPlayer.unMute(); window.ytPlayer.setVolume(100); } catch(e) {}
                    window.ytPlayer.playVideo();
                  }
                  if (syncTimer) clearInterval(syncTimer);
                  syncTimer = setInterval(function() { postSync(false); }, 200);
                },
                onStateChange: function() { postSync(true); }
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
        var lastPlayTrigger: Int = 0
        var lastPauseTrigger: Int = 0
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
            Task { @MainActor in
                self.onTimeUpdate?(time, playing)
            }
        }
    }
}

public struct YouTubeImportSheetView: View {
    @Environment(\.dismiss) private var dismiss

    let onImport: (RecordingSession, Double) -> Void

    @AppStorage("revox.uiLanguage") private var uiLanguageRaw: String = AppUILanguage.auto.rawValue
    @State private var urlInput: String = YouTubeInputImporter.presets[0].url
    @State private var titleOverride: String = YouTubeInputImporter.presets[0].title
    @State private var useLiveReVoxTranscription: Bool = false
    @State private var transcriptText: String = YouTubeInputImporter.presets[0].sampleTranscript
    @State private var lockWithPasskey: Bool = false
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    private var uiLanguage: AppUILanguage { AppUILanguage(rawValue: uiLanguageRaw) ?? .auto }
    private func L(_ key: String) -> String { ReVoxL10n.text(key, language: uiLanguage) }

    public var body: some View {
        NavigationStack {
            Form {
                Section(L("yt.presets")) {
                    ForEach(YouTubeInputImporter.presets) { preset in
                        Button {
                            urlInput = preset.url
                            titleOverride = preset.title
                            useLiveReVoxTranscription = false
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

                Section(L("yt.url_section")) {
                    TextField("https://www.youtube.com/watch?v=...", text: $urlInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .onChange(of: urlInput) { _, newVal in
                            let trimmed = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !YouTubeInputImporter.presets.contains(where: { $0.url == trimmed }) {
                                useLiveReVoxTranscription = true
                                transcriptText = ""
                            }
                        }

                    TextField(L("yt.custom_title"), text: $titleOverride)

                    Toggle(L("yt.scan_on_play"), isOn: $useLiveReVoxTranscription)
                        .onChange(of: useLiveReVoxTranscription) { _, liveMode in
                            if liveMode {
                                transcriptText = ""
                            } else if let preset = YouTubeInputImporter.presets.first(where: { $0.url == urlInput.trimmingCharacters(in: .whitespacesAndNewlines) }) {
                                transcriptText = preset.sampleTranscript
                            }
                        }

                    Toggle(L("detail.require_passkey"), isOn: $lockWithPasskey)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                if !useLiveReVoxTranscription {
                    Section(L("yt.ref_captions")) {
                        TextEditor(text: $transcriptText)
                            .frame(minHeight: 140)
                            .font(.caption.monospaced())
                    }
                }
            }
            .navigationTitle(L("yt.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isLoading ? "..." : L("common.import")) {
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
