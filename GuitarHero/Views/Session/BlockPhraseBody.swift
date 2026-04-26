import SwiftUI

struct BlockPhraseBody: View {
    let block: PlannedBlock
    let elapsedSec: TimeInterval

    @StateObject private var player = YouTubePlayerController()
    @State private var loopEnabled: Bool = true
    @State private var playbackRate: Double = 1.0
    @State private var loopPollTask: Task<Void, Never>?

    var body: some View {
        guard case .phrase(_, _, let songTitle, let videoId, let startSec, let endSec, let description) = block.target
        else { return AnyView(EmptyView()) }

        return AnyView(
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(songTitle).font(.title2.bold())
                    Text("Phrase: \(format(startSec))–\(format(endSec))")
                        .foregroundStyle(.secondary).font(.subheadline)
                    if let description, !description.isEmpty {
                        Text(description).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let videoId {
                    YouTubeWebView(controller: player, videoId: videoId)
                        .frame(minHeight: 240)
                    HStack(spacing: 16) {
                        Toggle("Loop", isOn: $loopEnabled).toggleStyle(.switch)
                        Spacer()
                        Picker("Speed", selection: $playbackRate) {
                            ForEach(YouTubePlayerController.supportedPlaybackRates, id: \.self) { r in
                                Text(rateLabel(r)).tag(r)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: 140)
                    }
                } else {
                    Text("No video for this song — practice with the phrase boundaries in mind.")
                        .foregroundStyle(.secondary)
                        .padding(20)
                }
                HStack(spacing: 24) {
                    statTile("Target", "\(block.targetMinutes) min")
                    statTile("Elapsed", formatElapsed(elapsedSec))
                }
            }
            .onChange(of: player.isReady, initial: false) { _, ready in
                if ready {
                    Task {
                        await player.seek(to: startSec)
                        await player.setPlaybackRate(playbackRate)
                    }
                }
            }
            .onChange(of: playbackRate, initial: false) { _, r in
                Task { await player.setPlaybackRate(r) }
            }
            .onChange(of: loopEnabled, initial: true) { _, enabled in
                loopPollTask?.cancel()
                if enabled {
                    loopPollTask = Task { await runLoopPoll(start: startSec, end: endSec) }
                }
            }
            .onDisappear { loopPollTask?.cancel() }
        )
    }

    private func runLoopPoll(start: Double, end: Double) async {
        while !Task.isCancelled && loopEnabled {
            try? await Task.sleep(for: .milliseconds(250))
            let now = await player.currentTime()
            if now >= end - 0.05 {
                await player.seek(to: start)
            }
        }
    }

    private func rateLabel(_ rate: Double) -> String {
        rate == 1.0 ? "1× (normal)" : String(format: "%.2g×", rate)
    }
    private func format(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
    private func formatElapsed(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
    private func statTile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.title3.monospacedDigit())
        }
    }
}
