import AppKit
import SwiftUI

struct BlockImprovisationBody: View {
    let block: PlannedBlock
    let elapsedSec: TimeInterval
    @ObservedObject var vm: SessionViewModel

    @State private var feelOverride: TrackFeel?

    var body: some View {
        guard case .improvisation(_, let label, let defaultFeel) = block.target
        else { return AnyView(EmptyView()) }

        let activeFeel = feelOverride ?? defaultFeel
        let tracks = vm.availableBackingTracks(forFeel: activeFeel)

        return AnyView(
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).font(.title2.bold())
                    Text("Pick a backing track to jam over.")
                        .foregroundStyle(.secondary).font(.subheadline)
                }

                HStack(spacing: 12) {
                    Picker("Feel", selection: Binding(
                        get: { activeFeel },
                        set: { feelOverride = $0 }
                    )) {
                        Text("All feels").tag(TrackFeel?.none)
                        ForEach(TrackFeel.allCases, id: \.self) { feel in
                            Text(feel.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                                .tag(Optional(feel))
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 200)
                    Spacer()
                    statTile("Target", "\(block.targetMinutes) min")
                    statTile("Elapsed", formatElapsed(elapsedSec))
                }

                if vm.backingTracks.isEmpty {
                    emptyState
                } else if tracks.isEmpty {
                    Text("No tracks match the chosen feel — clear the filter to pick freely.")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    List(tracks, id: \.filePath) { track in
                        trackRow(track)
                    }
                    .frame(minHeight: 220)
                }

                if let track = vm.nowJammingTrack {
                    HStack(spacing: 12) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.title2).foregroundStyle(.green)
                        Text("Jamming over: \(track.title)").font(.body.weight(.medium))
                        Spacer()
                        Button("Stop") { vm.stopJam() }
                            .buttonStyle(.bordered)
                    }
                    .padding(10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        )
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No backing tracks loaded.")
            Text("Drop .mp3 / .m4a / .wav files into the BackingTracks folder, then rate this block to move on (or end the session and reload).")
                .foregroundStyle(.secondary)
                .font(.caption)
            Button("Open BackingTracks folder") {
                let folder = BackingTracksManifest.defaultFolder()
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(folder)
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 8)
    }

    private func trackRow(_ track: BackingTrack) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.body.weight(.medium))
                HStack(spacing: 12) {
                    Text(track.feel.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                    Text("Key: \(track.key)")
                    if track.tempo > 0 { Text("\(track.tempo) bpm") }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            let isPlaying = vm.nowJammingTrack?.filePath == track.filePath
            Button(isPlaying ? "Playing" : "Jam") {
                if !isPlaying { vm.startJam(with: track) }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(isPlaying)
        }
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
