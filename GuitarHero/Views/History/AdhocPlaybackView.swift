import AVFoundation
import SwiftUI

struct AdhocPlaybackView: View {
    let recording: AdhocRecording
    let onClose: () -> Void

    @State private var player: AVPlayer?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title2.bold())
                    Text("\(formatDate(recording.date)) · \(formatTime(recording.durationSec))")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                }
                Spacer()
                Button("Close", action: onClose)
            }
            .padding(20)
            Divider()
            AVPlayerHost(url: recording.url, player: $player)
                .frame(minHeight: 100, maxHeight: 140)
                .padding(16)
        }
        .frame(minWidth: 560, minHeight: 240)
    }

    private var title: String {
        switch recording.kind {
        case .jam:    return "Jam — \(recording.url.lastPathComponent)"
        case .phrase: return "Phrase practice — \(recording.url.lastPathComponent)"
        }
    }

    private func formatDate(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: d)
    }
    private func formatTime(_ s: Double) -> String {
        let t = Int(s.rounded())
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}
