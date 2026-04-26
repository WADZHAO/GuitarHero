import AVFoundation
import AVKit
import SwiftUI

/// SwiftUI wrapper around `AVPlayerView` (AppKit). Exposes the underlying
/// `AVPlayer` to the parent so the parent can call `seek(...)` on marker taps.
struct AVPlayerHost: NSViewRepresentable {
    let url: URL
    @Binding var player: AVPlayer?

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = false
        let p = AVPlayer(url: url)
        view.player = p
        DispatchQueue.main.async { player = p }
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player?.currentItem?.asset == nil {
            view.player = AVPlayer(url: url)
            DispatchQueue.main.async { player = view.player }
        }
    }
}
