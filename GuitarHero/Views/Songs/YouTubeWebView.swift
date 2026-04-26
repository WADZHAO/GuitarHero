import Combine
import Foundation
import SwiftUI
import WebKit
import os.log

/// Drives a `WKWebView` that hosts a YouTube IFrame Player. SwiftUI views observe
/// this controller for ready/state/error and call `play`/`pause`/`getCurrentTime`/`seek`.
@MainActor
final class YouTubePlayerController: NSObject, ObservableObject {

    enum PlayerState: Int, Sendable {
        case unknown   = -2
        case unstarted = -1
        case ended     = 0
        case playing   = 1
        case paused    = 2
        case buffering = 3
        case cued      = 5
    }

    /// Errors per the YouTube IFrame API: 101 / 150 mean embedding is disabled by the uploader.
    enum PlayerError: Int, Sendable {
        case invalidParam      = 2
        case htmlPlayer        = 5
        case videoNotFound     = 100
        case embeddingDisabled = 101
        case embeddingDisabledAlt = 150
    }

    @Published private(set) var state: PlayerState = .unknown
    @Published private(set) var error: PlayerError?
    @Published private(set) var isReady: Bool = false
    @Published private(set) var videoId: String?

    /// Speeds the YouTube IFrame API reliably supports across videos.
    /// 1.75× / 2× exist but aren't consistently honoured; not useful for practice anyway.
    static let supportedPlaybackRates: [Double] = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5]

    fileprivate weak var webView: WKWebView?
    private static let logger = Logger(subsystem: "com.yiming.GuitarHero", category: "youtube")

    func load(videoId id: String) {
        self.videoId = id
        self.isReady = false
        self.state = .unknown
        self.error = nil
        guard let webView else { return }
        let html = Self.html(forVideoID: id)
        webView.loadHTMLString(html, baseURL: URL(string: "https://www.youtube-nocookie.com"))
    }

    func play() async {
        _ = try? await webView?.evaluateJavaScript("playVideo();")
    }

    func pause() async {
        _ = try? await webView?.evaluateJavaScript("pauseVideo();")
    }

    func currentTime() async -> Double {
        guard let result = try? await webView?.evaluateJavaScript("getCurrentTime();") else { return 0 }
        if let n = result as? Double { return n }
        if let n = result as? Int { return Double(n) }
        if let n = result as? NSNumber { return n.doubleValue }
        return 0
    }

    func seek(to seconds: Double) async {
        _ = try? await webView?.evaluateJavaScript("seekTo(\(seconds));")
    }

    func setPlaybackRate(_ rate: Double) async {
        _ = try? await webView?.evaluateJavaScript("setPlaybackRate(\(rate));")
    }

    fileprivate func handle(message: [String: Any]) {
        guard let type = message["type"] as? String else { return }
        switch type {
        case "ready":
            isReady = true
        case "state":
            if let raw = message["state"] as? Int {
                state = PlayerState(rawValue: raw) ?? .unknown
            }
        case "error":
            if let raw = message["code"] as? Int {
                error = PlayerError(rawValue: raw)
                Self.logger.error("YouTube IFrame error: \(raw)")
            }
        default:
            break
        }
    }

    private static func html(forVideoID id: String) -> String {
        // The IFrame Player API requires the page to be served from a host the API
        // recognises. youtube-nocookie.com's `host` parameter on YT.Player makes the
        // embed work without third-party cookies and without ads on most videos.
        """
        <!DOCTYPE html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1, user-scalable=no">
        <style>
          html, body { margin: 0; padding: 0; height: 100%; background: #000; }
          #player { width: 100%; height: 100%; }
        </style>
        </head>
        <body>
          <div id="player"></div>
          <script>
            var player;
            var tag = document.createElement('script');
            tag.src = "https://www.youtube.com/iframe_api";
            document.head.appendChild(tag);

            function onYouTubeIframeAPIReady() {
              player = new YT.Player('player', {
                width: '100%',
                height: '100%',
                videoId: '\(id)',
                host: 'https://www.youtube-nocookie.com',
                playerVars: { 'playsinline': 1, 'rel': 0, 'modestbranding': 1 },
                events: {
                  'onReady': function() {
                    window.webkit.messageHandlers.player.postMessage({type: 'ready'});
                  },
                  'onStateChange': function(e) {
                    window.webkit.messageHandlers.player.postMessage({type: 'state', state: e.data});
                  },
                  'onError': function(e) {
                    window.webkit.messageHandlers.player.postMessage({type: 'error', code: e.data});
                  }
                }
              });
            }

            function getCurrentTime()  { return player ? player.getCurrentTime() : 0; }
            function playVideo()       { if (player) player.playVideo(); }
            function pauseVideo()      { if (player) player.pauseVideo(); }
            function seekTo(t)         { if (player) player.seekTo(t, true); }
            function setPlaybackRate(r){ if (player) player.setPlaybackRate(r); }
          </script>
        </body>
        </html>
        """
    }
}

/// SwiftUI view that hosts a `WKWebView` driven by a `YouTubePlayerController`.
struct YouTubeWebView: NSViewRepresentable {
    @ObservedObject var controller: YouTubePlayerController
    let videoId: String

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        let userContent = WKUserContentController()
        userContent.add(context.coordinator, name: "player")
        config.userContentController = userContent

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        controller.webView = webView
        controller.load(videoId: videoId)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if controller.videoId != videoId {
            controller.load(videoId: videoId)
        }
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        let controller: YouTubePlayerController
        init(controller: YouTubePlayerController) {
            self.controller = controller
        }
        func userContentController(
            _ ucc: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard let dict = message.body as? [String: Any] else { return }
            Task { @MainActor in
                self.controller.handle(message: dict)
            }
        }
    }
}
